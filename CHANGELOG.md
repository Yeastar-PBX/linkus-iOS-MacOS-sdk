# 更新日志

本文件记录 linkus SDK（iOS / macOS）每个版本的变更。历史版本（1.2.1 及之前）未维护变更记录，自 CDR Timeline 版本开始记录。

## [未发布] — CDR Timeline / 在线通话记录

> 版本号待发布时确定（候选 1.3.0）。

### SDK 新增

- 新增在线通话记录管理器 `YLSServerHistoryManager`（要求服务器 `p_api_version ≥ 16`，通过 `serverCDREnabled` 判断可用性）：
  - **分页拉取**：`fetchHistoryPage:pageSize:callLogType:completion:`（page 从 1 起，主线程回调，返回 `YLSServerHistory` 数组与 hasMore）
  - **六口径筛选**：`YLSHistoryCallLogType`——全部 / 个人全部 / 个人未接 / 队列全部 / 队列未接 / 队列来电
  - **删除**：`deleteHistoryIds:completion:`（单条 / 批量，内部处理新轨 cdrNewId 与旧轨 recordId 双轨 ID）、`deleteAllHistorysWithCompletion:`
  - **事件通知**（addDelegate / removeDelegate 多播）：`serverHistoryAdd`、`serverHistoryDelete:newList:`、`serverHistoryDeleteAll`、`serverHistoryMissCallCount:`、`serverHistoryQueueMissCallProcess:`、`historyPermissionChange:viewRange:`
  - **兼容转换**：`YLSServerHistory.compatHistoryWithExtNum:` 可转换为旧 `YLSHistory` 模型，复用既有 UI
  - **权限门控**：`hasQueueCallLog`、`queueViewRange`（1=仅队列来电 / 2=仅队列未接 / 3=全部）

### Demo 更新（iOS / macOS 双端）

- 新增「在线通话记录」页：六口径筛选菜单、分页加载与刷新、新轨/旧轨双通道合并去重、单条删除、批量删除、清空确认
- 未读角标：未接合计口径（个人 + 队列，对齐 Web/Linkus 端），登录在场即视为已读
- CDR 详情页：响铃组信息分行展示（类型 / 名称 / 号码，空值显示 "-"）
- macOS 侧栏新增「在线通话记录」入口（默认选中），原入口改名「本地通话记录」
- Me 页显示当前登录分机号
- 诊断日志：Console 按 `[CDRIOS]` / `[CDRMAC]` 关键字过滤

### 说明

- iOS framework 仅包含真机架构，不支持模拟器运行（与此前版本一致）。

## [1.2.1] — 2024-09-12

- 当前已发布版本（历史变更未记录）。
