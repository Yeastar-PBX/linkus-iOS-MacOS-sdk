## 1. 数据路径切换（门控与首屏）

- [x] 1.1 CalllogsViewController 接入 `YLSServerHistoryManager`（import、addDelegate/removeDelegate、viewDidLoad 读取 serverCDREnabled 决定路径），老路径代码保持不动
- [x] 1.2 实现轻量包装（YLSServerHistory + compatHistoryWithExtNum: 转换的 YLSHistory 成对持有），数据装配后喂给现有 MergeHistory 合并展示，真机核对转换字段（duration/timeGMT/未接状态）
- [x] 1.3 实现六口径 → YLSHistoryCallLogType 映射与 loadFirstPage（page 1 拉取 + 全量替换），个人三口径与"所有"在新路径下真实拉取
- [x] 1.4 真机验证：六口径切换列表正确（已验）。老 PBX（serverCDREnabled=NO）回归无环境，标注顺延——SDK pod 发版前后各补一次

## 2. 分页与刷新

- [x] 2.1 实现分页状态机（currentPage/hasMore/loading 属性，loadNextPage 触底追加，加载中防重入）
- [x] 2.2 添加 UIRefreshControl：新路径重拉 page 1，失败保留原列表 + toast；老路径重新过滤本地缓存
- [x] 2.3 实现切换筛选重置游标（applyFilter 联动 loadFirstPage）
- [x] 2.4 真机验证：下拉刷新、连续触底翻页至最后一页停止、快速滚动不重复请求（2026-12-03 真机：个人全部可翻页、所有口径时间单调无跳回、队列无重复、切口径转圈正常）

## 3. 队列口径与权限矩阵

- [x] 3.1 菜单弹出前实时读 hasQueueCallLog/queueViewRange，按矩阵置灰队列选项（置灰点击 toast 不切换）
- [x] 3.2 实现 historyPermissionChange:viewRange: 回调：重读矩阵，当前口径被收回则回落"所有"并重拉
- [x] 3.3 真机验证：队列三口径数据正确；权限置灰已验（2026-12-04，PBX 队列管理改查看成员→菜单重新弹出置灰生效；菜单为弹出前快照，弹窗内不实时刷新属设计行为）。viewRange 1/2 分档与口径回落场景无环境，标注顺延

## 4. 切换新轨删除

- [x] 4.1 侧滑单条：新路径取双轨 ID（isNewRecord ? cdrNewId : recordId 数字串）调 deleteHistoryIds:；老路径不动
- [x] 4.2 清空弹窗：个人口径/所有确认后走 deleteAllHistorysWithCompletion:；老路径不动
- [x] 4.3 实现 60001 容错：toast + 重拉当前列表（单条/清空/批量共用）
- [x] 4.4 实现事件回调刷新联动（serverHistoryAdd/Delete/DeleteAll → 重拉 page 1，loading 串行化 + needsReload 补拉；serverHistoryMissCallCount → 角标）
- [x] 4.6 标记已读接入（原 Non-Goal，验证需要后纳入）：viewWillAppear 按当前口径调 checkMissedCallsForType:（老路径维持 checkMissedCalls）；serverHistoryMissCallCount 回调挂 Calls tab 角标（nav 的 tabBarItem）
- [x] 4.7 队列处理接入（原 Non-Goal，按接口全景表补齐）：队列口径侧滑 Process → 三态选择（unprocessed/processing/processed）→ processMissCall:processResult:；行类型文案显示处理状态；20155 回调在队列未接/队列全部口径重拉
- [x] 4.5 真机验证：侧滑删、清空、他端删除本端自动刷新均通过（2026-12-04，含 20050/20161 双向）。断网删除失败 toast 顺延（低优先）

## 5. 队列批量删除页

- [x] 5.1 从 .backup/cdr-mock-impl/QueueBatch/ 翻新 QueueBatchController/Cell，数据源改 fetchHistoryPage 独立游标，登记 pbxproj
- [x] 5.2 实现复选（canDel=NO 禁选禁显）、全选、Delete: n 按钮与空选禁用
- [x] 5.3 实现页内二次确认两态文案（n=1 单条 / n>1 批量数量），确认后 deleteHistoryIds: 批量删除，成功重拉清空选择
- [x] 5.4 队列口径下右上角删除入口从弹窗改为 push 批量页；批量页支持下拉刷新/触底加载
- [x] 5.5 真机验证：勾选/禁选/单条两态确认/主页联动/60001（安卓先删→demo 再删→toast+重拉移除）均通过（2026-12-04）。全选为纯 UI 不单独验证；n>1 批量文案顺延
- [x] 5.6 列表 cell 显示对齐主工程：联系人名（contact_name）优先于号码、Queue/RingGroup 显示 Call_Queue/Call_Group 图标（资源取自主工程），老路径显示不变

## 6. 收尾

- [x] 6.1 全量回归：由分项真机验证全覆盖（六口径/分页/删除流/事件/标记已读/队列处理/60001），用户确认免单独横扫；老路径回归随顺延项
- [x] 6.2 归档（2026-12-04）
