## Why

轻量交互改造（change `add-cdr-queue-filter-batch-delete`，已归档）只交付了筛选菜单与删除确认的交互壳：队列三项是占位 toast、数据仍走旧 `historyManager.historys` 本地全量过滤、无刷新无分页。现在 SDK v7 的 CDR Timeline 接口已在本地 framework 中可用（`YLSServerHistoryManager` 全套），通话记录页需要切到新数据源，把占位交互变成真实能力。

## What Changes

- **数据源切换（serverCDREnabled 门控）**：`serverCDREnabled == YES` 时通话记录页改走 `YLSServerHistoryManager`（fetchHistoryPage 分页拉取）；`== NO`（老 PBX，p_api_version < 16）完全回落现有 `historyManager` 路径，零回归
- **下拉刷新**：UIRefreshControl 下拉 → 重拉当前口径 page 1
- **触底分页**：列表滚到底部自动加载下一页，hasMore 按 SDK 语义（单口径=返回条数 < pageSize；所有=任一口径满页）；切换筛选重置游标
- **队列三项真数据**：队列全部 / 队列未接 / 队列来电直接映射 `YLSHistoryCallLogType`；权限矩阵 `hasQueueCallLog` × `queueViewRange`（1=仅队列来电 / 2=仅队列未接 / 3=全部），无权限的选项置灰 + 点击提示
- **删除切新轨**：侧滑单条走 `deleteHistoryIds:`（双轨 ID）；清空走 `deleteAllHistorysWithCompletion:`；errcode 60001（已被他人删除）toast + 重拉容错
- **队列批量删除页**：队列口径下右上角删除入口从弹窗改为 push 独立页面（复选/全选/禁选、页内二次确认两态文案、Delete: n），从 `.backup/cdr-mock-impl/QueueBatch/` 翻新接真数据
- **事件回调联动**：`serverHistoryAdd` / `serverHistoryDelete` / `serverHistoryDeleteAll` / `historyPermissionChange:viewRange:` 等回调映射到列表刷新与角标更新
- **模型转换**：`compatHistoryWithExtNum:` 将 `YLSServerHistory` 转旧 `YLSHistory`，复用现有 `HistoryTableViewCell` 与合并展示逻辑
- **SDK 依赖方式**：直接 `#import <linkus_sdk_iOS/YLSServerHistoryManager.h>` 硬依赖（不用 respondsToSelector 双跑）。**本 change 代码依赖未发布的 SDK 版本**：Podfile 仍锁 spec 源 1.2.1，同事 `pod install` 后编译不过属预期；本地联调用 `./sync-sdk.sh` 替换 framework。合并/发版前置条件 = SDK 发布新版 pod（如 1.3.0）并更新 Podfile
- macOS 端同逻辑后置，不阻塞本期

## Capabilities

### New Capabilities
- `cdr-paging`: 通话记录下拉刷新与触底分页（fetchHistoryPage 分页加载、筛选切换重置游标、事件回调刷新联动）
- `cdr-queue-batch-delete`: 队列批量删除页（入口门控、复选/全选/禁选、二次确认两态文案、批量删除与容错）
- `cdr-queue-process`: 队列未接处理（侧滑 Process 三态、processMissCall、20155 联动刷新、状态显示）——接口全景表对齐后纳入

### Modified Capabilities
- `cdr-filter-menu`: 队列三项从"占位 toast"变为真实筛选（YLSHistoryCallLogType 映射 + queueViewRange 权限矩阵置灰）；新增 serverCDREnabled 回落场景（老平台行为与旧规格一致）
- `cdr-delete-flows`: 侧滑与清空从旧 SDK 调用切到新轨 API（deleteHistoryIds / deleteAllHistorysWithCompletion），落地 60001 容错；"已顺延"节全部转入本期

## Impact

- **代码**：`LinkusDemo/iOS/Modules/Calllogs/`（CalllogsViewController 改造 + 新增 QueueBatchController/Cell，需手工登记 pbxproj）；macOS 不动
- **依赖**：依赖未发布的 linkus-sdk v7 framework（本地 `./sync-sdk.sh` 同步）；SDK 发版后需更新 Podfile 并提交
- **规格**：`openspec/specs/cdr-filter-menu`、`cdr-delete-flows` 按 delta 更新；新增 `cdr-paging`、`cdr-queue-batch-delete`
- **风险**：新数据路径与旧合并展示逻辑的兼容（compatHistory 转换字段完整性）；分页与本地缓存过滤的交互；CI 在 SDK pod 发版前无法构建本分支（预期内）
