//
//  ServerCDRView.swift
//  LinkusDemo (macOS)
//
//  服务端话单（CDR 新链路）列表页：六口径筛选 / 分页 / 单删（右键）/ 清空。
//  行为对齐 iOS CalllogsViewController.m；行渲染对齐 HistoryTableViewCell.m。
//  交互取舍：iOS 点行=外呼；macOS 点行=进详情（外呼收敛到详情页 Call Back）。
//

import SwiftUI

struct ServerCDRView: View {
    @ObservedObject var store = ServerCDRStore.shared
    @State private var showClearConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if !store.serverCDREnabled {
                // 旧 PBX（p_api_version < 16）：新链路不可用，不发请求
                Text("当前 PBX 不支持在线通话记录\n（需 p_api_version ≥ 16，请使用左侧\"本地通话记录\"旧链路）")
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                listContent
            }
        }
        .frame(minWidth: 360)
        .alert("提示",
               isPresented: Binding(get: { store.alertMessage != nil },
                                    set: { if !$0 { store.alertMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.alertMessage ?? "")
        }
        .confirmationDialog("清空通话记录",         // 文案对齐 iOS :653-670
                            isPresented: $showClearConfirm,
                            titleVisibility: .visible) {
            Button("清空", role: .destructive) { store.deleteAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空全部个人通话记录，队列通话记录不受影响。")
        }
        .onAppear {
            store.isViewVisible = true             // 在场即已读的判定来源
            store.markRead()                        // 进页清未读，对齐 viewWillAppear :96-104
            if store.records.isEmpty { store.reload() }
        }
        .onDisappear {
            store.isViewVisible = false
        }
    }

    // MARK: - 工具栏：筛选 + 刷新 + 清空

    private var toolbar: some View {
        HStack(spacing: 12) {
            Picker("筛选", selection: Binding(get: { store.filter },
                                            set: { store.applyFilter($0) })) {
                ForEach(CDRFilter.allCases) { filter in
                    Text(filter.title).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 150)
            Spacer()
            Button {
                store.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("刷新")
            // 清空按钮显隐：队列口径隐藏（对齐 CalllogsViewController.m:755）
            if !store.filter.isQueue {
                Button {
                    showClearConfirm = true
                } label: {
                    Label("清空", image: "icon_delete_all")
                }
                .help("清空全部个人通话记录")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 列表

    private var listContent: some View {
        Group {
            if store.records.isEmpty && store.footerState != .loading {
                Text("暂无通话记录")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    // NSObject 身份即 id：重排后同一实例保持同一行
                    ForEach(store.records, id: \.self) { record in
                        NavigationLink {
                            ServerCDRDetailView(record: record)
                        } label: {
                            CDRRowView(record: record)
                        }
                        .contextMenu {
                            // 单删：无确认，对齐 iOS 侧滑直接删（:235-262）
                            Button("删除", role: .destructive) {
                                store.deleteRecords([record])
                            }
                        }
                        .onAppear {
                            // 触底加载，对齐 willDisplayCell :212-216
                            if record === store.records.last {
                                store.loadNextPage()
                            }
                        }
                    }
                    if !footerText.isEmpty {
                        HStack {
                            Spacer()
                            Text(footerText)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .overlay {
            if store.records.isEmpty && store.footerState == .loading {
                ProgressView()
            }
        }
    }

    /// Footer 三态（对齐 :467-509）：加载中… / 没有更多了（空列表为空串）/ 其余为空
    private var footerText: String {
        switch store.footerState {
        case .loading: return "加载中…"
        case .noMore:  return store.records.isEmpty ? "" : "没有更多了"
        case .idle:    return ""
        }
    }
}

// MARK: - 行渲染（对齐 HistoryTableViewCell.m:168-222）

struct CDRRowView: View {
    let record: YLSServerHistory

    /// 未接红字 #F63B3B（对齐 HistoryTableViewCell.m:188）
    private static let missedRed = Color(red: 0xF6 / 255.0, green: 0x3B / 255.0, blue: 0x3B / 255.0)

    private var isMissed: Bool { record.status == .missed }

    /// 名称链：服务端 contact_name 优先，空回落号码（对齐 :171-176）
    private var nameText: String {
        if let name = record.name, !name.isEmpty { return name }
        return record.number ?? ""
    }

    /// 副标题：处理状态映射，非队列传 "Extension"（对齐 :205-213）
    private var subtitleText: String {
        switch record.processResult {
        case "unprocessed": return "未处理"
        case "processing":  return "处理中"
        case "processed":   return "已处理"
        default:            return "Extension"
        }
    }

    /// pathType 图标：Queue→Call_Queue / RingGroup→Call_Group / 呼出→Call_Made / 其余无（对齐 :192-201）
    @ViewBuilder
    private var typeIcon: some View {
        if record.pathType == "Queue" {
            Image("Call_Queue").resizable().frame(width: 16, height: 16)
        } else if record.pathType == "RingGroup" {
            Image("Call_Group").resizable().frame(width: 16, height: 16)
        } else if record.status == .callOut {
            Image("Call_Made").resizable().frame(width: 16, height: 16)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            typeIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(nameText)
                    .fontWeight(.medium)
                    .foregroundColor(isMissed ? Self.missedRed : .primary)
                Text(subtitleText)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Text(NSString.timeCompare(String(record.timestamp)))
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}
