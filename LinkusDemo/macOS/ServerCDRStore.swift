//
//  ServerCDRStore.swift
//  LinkusDemo (macOS)
//
//  服务端话单（CDR 新链路）数据层：六口径筛选 / All 双通道并发合并 / 分页 / 删除 / 未读角标。
//  行为对齐 iOS CalllogsViewController.m（各方法注释标注行号锚点）。
//

import Foundation
import Combine

/// 筛选口径（对齐 iOS DemoCallLogType，CalllogsViewController.m:22-29）
enum CDRFilter: Int, CaseIterable, Identifiable {
    case all = 0            // 所有（个人+队列双通道并发合并）
    case personAll = 1      // 个人全部
    case personMiss = 2     // 个人未接
    case queueAll = 3       // 队列全部
    case queueMiss = 4      // 队列未接
    case queueIncoming = 5  // 队列来电

    var id: Int { rawValue }

    /// 中文标题（对齐 CalllogsViewController.m:738-747）
    var title: String {
        switch self {
        case .all:           return "所有"
        case .personAll:     return "个人全部"
        case .personMiss:    return "个人未接"
        case .queueAll:      return "队列全部"
        case .queueMiss:     return "队列未接"
        case .queueIncoming: return "队列来电"
        }
    }

    /// 队列口径（>= queueAll）：清空按钮隐藏判断（对齐 CalllogsViewController.m:755）
    var isQueue: Bool { rawValue >= CDRFilter.queueAll.rawValue }

    /// (searchType, status) 直传映射（对齐 CalllogsViewController.m:397-407）
    var serverParams: (String, Int) {
        switch self {
        case .all:           return (YLSServerCDRSearchTypePersonal, YLSServerCDRStatus.all.rawValue)
        case .personAll:     return (YLSServerCDRSearchTypePersonal, YLSServerCDRStatus.all.rawValue)
        case .personMiss:    return (YLSServerCDRSearchTypePersonal, YLSServerCDRStatus.miss.rawValue)
        case .queueAll:      return (YLSServerCDRSearchTypeQueue, YLSServerCDRStatus.all.rawValue)
        case .queueMiss:     return (YLSServerCDRSearchTypeQueue, YLSServerCDRStatus.miss.rawValue)
        case .queueIncoming: return (YLSServerCDRSearchTypeQueue, YLSServerCDRStatus.incoming.rawValue)
        }
    }
}

final class ServerCDRStore: NSObject, ObservableObject, YLSServerHistoryManagerDelegate {

    enum FooterState { case idle, loading, noMore }

    static let shared = ServerCDRStore()
    private override init() {
        super.init()
        // 诊断：multicast 按 respondsToSelector 派发，不响应即静默跳过——先证明五个方法都暴露了
        cdrLog("init responds add=\(self.responds(to: Selector(("serverHistoryAdd")))) "
             + "delete=\(self.responds(to: Selector(("serverHistoryDelete:newList:")))) "
             + "deleteAll=\(self.responds(to: Selector(("serverHistoryDeleteAll")))) "
             + "missCount=\(self.responds(to: Selector(("serverHistoryMissCallCount:")))) "
             + "queueMissCount=\(self.responds(to: Selector(("serverHistoryQueueMissCallCount:"))))")
        YLSServerHistoryManager.shared().add(self)
        // 播种初始未读数（合计口径 personal + queue）：登录 1002 的回调可能早于本单例
        // 创建（MenuView 登录成功后才构造）而错过；SDK 属性已修复可靠（头文件契约：主队列读取）。
        // init 时 isViewVisible=false → 走 updateMissCount 纯赋值（合计公式单一来源，防播种漂移）
        let manager = YLSServerHistoryManager.shared()
        cdrLog("播种未读 seed=\(manager.personalMissCallCount + manager.queueMissCallCount)（personal=\(manager.personalMissCallCount) queue=\(manager.queueMissCallCount)；若为 0 且登录前确有未接 → 1002 尚未处理完）")
        updateMissCount()
    }

    /// 平铺列表，不做连续通话合并（iOS 新链路下合并永不生效，保持一致）
    @Published var records: [YLSServerHistory] = []
    /// 未读数：初始值播种自 SDK 属性（SDK 已修复笔误），后续由回调维护
    @Published var missCount = 0
    /// 在线通话记录页当前是否展示（ServerCDRView onAppear/onDisappear 维护）：在场即已读的判定
    var isViewVisible = false
    @Published var filter: CDRFilter = .all
    @Published var footerState: FooterState = .idle
    /// demo 级错误提示（对齐 iOS toast）
    @Published var alertMessage: String?

    private var currentPage = 0
    private var hasMore = true
    private var loading = false
    private var needsReload = false
    private var loadedRecordKeys = Set<String>()
    private let pageSize = 15

    private var manager: YLSServerHistoryManager { YLSServerHistoryManager.shared() }

    /// 诊断日志统一前缀：Console 按「CDRMAC」一个关键字过滤即可拿到本模块全部日志
    private func cdrLog(_ text: String) { NSLog("[CDRMAC] %@", text) }

    var serverCDREnabled: Bool { manager.serverCDREnabled }
    var hasQueueCallLog: Bool { manager.hasQueueCallLog }

    // MARK: - 加载

    /// 刷新第一页；进行中再触发则置 needsReload，完成后补拉（对齐 :323-350 并发防护）
    func reload() {
        guard serverCDREnabled else { return }
        guard !loading else { needsReload = true; return }
        cdrLog("reload 口径=\(filter.title)（进页/切口径/推送事件触发）")
        needsReload = false
        loadFirstPage()
    }

    private func loadFirstPage() {
        loading = true
        footerState = .loading
        let page = 1
        fetchPage(page) { [weak self] lists, hasMore, result in
            guard let self = self else { return }
            self.loading = false
            self.cdrLog("首页完成 条数=\(lists?.count ?? -1) hasMore=\(hasMore) result=\(result)")
            if result == 0, let lists = lists {
                // page==1 刷新语义：整表替换（对齐 SDK 头文件 YLSServerHistoryManager.h:86）
                self.records = lists
                self.loadedRecordKeys = Set(lists.map { self.recordKey($0) })
                self.hasMore = hasMore
                self.currentPage = page
            } else {
                // 失败保留原列表 + 提示（对齐 :332-337）
                self.alertMessage = "获取通话记录失败"
            }
            self.refreshFooterState()
            if self.needsReload {
                self.needsReload = false
                self.reload()
            }
        }
    }

    /// 翻页（对齐 :410-442）：门控 !hasMore || loading；失败不推进页码并复位 footer
    func loadNextPage() {
        guard serverCDREnabled, !loading, hasMore, !records.isEmpty else { return }
        loading = true
        footerState = .loading
        let page = currentPage + 1
        fetchPage(page) { [weak self] lists, hasMore, result in
            guard let self = self else { return }
            self.loading = false
            guard result == 0, let lists = lists else {
                self.alertMessage = "获取通话记录失败"
                self.refreshFooterState()
                return
            }
            let added = self.appendRecords(lists)
            // 整页重复熔断（对齐 :425-427）
            self.hasMore = hasMore && added > 0
            self.currentPage = page
            self.refreshFooterState()
        }
    }

    /// 单口径直传；All 口径双通道并发（对齐 :351-362 / :365-394 分发）
    /// result 为 C int，桥接为 Int32：0 成功 / >0 服务端 errcode / -1 通道或解析失败
    private func fetchPage(_ page: Int, completion: @escaping ([YLSServerHistory]?, Bool, Int32) -> Void) {
        if filter == .all {
            fetchMergedPage(page, completion: completion)
        } else {
            let (searchType, status) = filter.serverParams
            manager.fetchHistoryPage(page, pageSize: pageSize, searchType: searchType, status: status) { lists, hasMore, result in
                completion(lists, hasMore, result)
            }
        }
    }

    /// All 口径：个人恒发 + 有权限才发队列，任一通道成功即成功；
    /// 页内 timestamp 降序；hasMore = 任一通道满页（对齐 :365-394）
    private func fetchMergedPage(_ page: Int, completion: @escaping ([YLSServerHistory]?, Bool, Int32) -> Void) {
        var personList: [YLSServerHistory]?
        var queueList: [YLSServerHistory]?
        var personFull = false
        var queueFull = false
        var firstError: Int32 = 0
        let group = DispatchGroup()

        group.enter()
        manager.fetchHistoryPage(page, pageSize: pageSize, searchType: YLSServerCDRSearchTypePersonal, status: YLSServerCDRStatus.all.rawValue) { [weak self] lists, _, result in
            if result == 0, let l = lists {
                personList = l
                personFull = l.count >= (self?.pageSize ?? 15)
            } else {
                firstError = result
            }
            group.leave()
        }
        if manager.hasQueueCallLog {
            group.enter()
            manager.fetchHistoryPage(page, pageSize: pageSize, searchType: YLSServerCDRSearchTypeQueue, status: YLSServerCDRStatus.all.rawValue) { [weak self] lists, _, result in
                if result == 0, let l = lists {
                    queueList = l
                    queueFull = l.count >= (self?.pageSize ?? 15)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            guard personList != nil || queueList != nil else {
                completion(nil, false, firstError)
                return
            }
            var merged = [YLSServerHistory]()
            if let p = personList { merged += p }
            if let q = queueList { merged += q }
            merged.sort { $0.timestamp > $1.timestamp }
            completion(merged, personFull || queueFull, 0)
        }
    }

    /// 追加 + 双轨键去重 + 全列表 timestamp 降序全局重排（对齐 :514-530 / :580-591）
    @discardableResult
    private func appendRecords(_ lists: [YLSServerHistory]) -> Int {
        var added = 0
        for record in lists {
            let key = recordKey(record)
            guard !loadedRecordKeys.contains(key) else { continue }
            loadedRecordKeys.insert(key)
            records.append(record)
            added += 1
        }
        records.sort { $0.timestamp > $1.timestamp }
        return added
    }

    /// 双轨唯一键：新轨 "new-<cdrNewId>" / 旧轨 "old-<cdrId>"（对齐 :573-578）
    private func recordKey(_ record: YLSServerHistory) -> String {
        if record.isNewRecord(), let newId = record.cdrNewId, !newId.isEmpty {
            return "new-\(newId)"
        }
        return "old-\(record.cdrId)"
    }

    // MARK: - 筛选 / 已读 / 删除

    /// 切口径：重置分页状态后重拉（对齐 :750-767）
    func applyFilter(_ newFilter: CDRFilter) {
        guard newFilter != filter else { return }
        filter = newFilter
        currentPage = 0
        hasMore = true
        records = []
        loadedRecordKeys = []
        footerState = .idle
        reload()
    }

    /// 进页标记已读：清 personal 未读 + 顺带清服务端队列未读（对齐 viewWillAppear :96-104）
    func markRead() {
        guard serverCDREnabled else { return }
        cdrLog("markRead 进页清零 checkMissedCalls")
        manager.checkMissedCalls()
    }

    /// 单删：逐条并发 deleteHistory，firstError 汇总（对齐 :674-698）
    func deleteRecords(_ targets: [YLSServerHistory]) {
        guard !targets.isEmpty else { return }
        let group = DispatchGroup()
        var firstError: Int32 = 0
        for record in targets {
            group.enter()
            manager.delete(record) { result in
                if result != 0 && firstError == 0 { firstError = result }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            // SDK 把 60001（他端已删）消化为 0，成功侧一律本地移除
            self?.handleDeleteResult(firstError, deleted: firstError == 0 ? targets : [])
        }
    }

    /// 全删（对齐 :653-670）：SDK 成功后主动 multicast serverHistoryDeleteAll，刷新由回调触发
    func deleteAll() {
        manager.deleteAllHistorys { [weak self] result in
            self?.handleDeleteResult(result, deleted: [])
        }
    }

    /// 结果处理（对齐 :688-698）：0 本地移除（mac 会话收不到 20050 echo，本端反馈不依赖推送）；
    /// 60001 主动刷新；其他提示失败
    private func handleDeleteResult(_ result: Int32, deleted: [YLSServerHistory]) {
        if result == 60001 {
            alertMessage = "记录已被删除，正在刷新"
            reload()
        } else if result != 0 {
            alertMessage = "删除失败"
        } else {
            removeLocalRecords(deleted)
        }
    }

    /// 本端删除成功的本地移除（SDK 侧缓存已同步清理，此处保持 demo 列表一致）
    private func removeLocalRecords(_ deleted: [YLSServerHistory]) {
        guard !deleted.isEmpty else { return }
        let removedKeys = Set(deleted.map { recordKey($0) })
        loadedRecordKeys.subtract(removedKeys)
        records.removeAll { removedKeys.contains(recordKey($0)) }
        cdrLog("本端删除成功，本地移除 \(deleted.count) 条")
    }

    // MARK: - YLSServerHistoryManagerDelegate（全部主队列回调）

    func serverHistoryAdd() {
        cdrLog("eventid:1002|21001 serverHistoryAdd → reload（1002 就绪 / 21001 新 CDR）")
        reload()
    }

    func serverHistoryDelete(_ cdrIDList: [NSNumber]?, newList: [String]?) {
        cdrLog("eventid:20050 serverHistoryDelete → reload（多端删除同步，cdrIDList=\(cdrIDList?.count ?? 0) new=\(newList?.count ?? 0)）")
        reload()
    }

    func serverHistoryDeleteAll() {
        cdrLog("eventid:20161 serverHistoryDeleteAll → reload（全删同步或本端全删成功）")
        reload()
    }

    func serverHistoryMissCallCount(_ count: Int) {
        cdrLog("eventid:1002|20067|20157 serverHistoryMissCallCount count=\(count)（或本端 checkMissedCalls 清零）")
        updateMissCount()
    }

    func serverHistoryQueueMissCallCount(_ count: Int) {
        cdrLog("eventid:1002|20067|20157 serverHistoryQueueMissCallCount count=\(count)（与 personal 回调同源同时触发）")
        updateMissCount()
    }

    /// 未读角标（合计口径 personal + queue，对齐 Web/Linkus 合计角标）：
    /// 两口径回调同源同时触发，读属性重算幂等
    private func updateMissCount() {
        let total = manager.personalMissCallCount + manager.queueMissCallCount
        // 在场即已读（对齐主工程 RootCallsViewController.serverHistoryMissCallCount: / iOS 端同改，
        // 含"本地即时清显示"——iOS 侧同分支置 badgeValue=nil）：
        // 页面正展示时不点亮侧栏红点，立即上报已读；SDK 回调 0 幂等清零，无循环（0 不再触发 mark）
        if total > 0 && isViewVisible {
            cdrLog("在场即已读：missCount 清零 + mark（total=\(total)）")
            missCount = 0
            markRead()
            return
        }
        // 判等再写：两回调每事件各触发一次，@Published 赋值即发 objectWillChange（避免同值双发射）
        if missCount != total {
            missCount = total
        }
    }

    // MARK: - Footer 三态（对齐 :467-509）

    private func refreshFooterState() {
        if loading {
            footerState = .loading
        } else if !hasMore {
            footerState = .noMore
        } else {
            footerState = .idle
        }
    }
}
