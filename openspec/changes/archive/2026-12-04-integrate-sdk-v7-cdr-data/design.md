## Context

通话记录页（`CalllogsViewController`）当前数据路径：`YLSSDK.historyManager.historys` 全量缓存 → `HistoryProvider.matchHistorySegment:` 本地过滤（selectIndex 0=全部/1=未接）→ `MergeHistory` 合并展示。上一期轻量改造已交付六选项菜单 + 清空确认弹窗，但队列三项为占位 toast，且数据仍是本地全量过滤（无刷新、无分页）。

SDK v7 新增独立管理器 `YLSServerHistoryManager`（头文件已核实，本地 framework 已通过 `./sync-sdk.sh` 替换可用）：

- 拉取：`fetchHistoryPage:pageSize:callLogType:completion:`（page 从 1 起，completion 主线程回调，`YLSServerHistory` 数组 + hasMore）
- 口径枚举：`YLSHistoryCallLogType`（All=0 / PersonAll=1 / PersonMiss=2 / QueueAll=3 / QueueMiss=4 / QueueIncoming=5）
- 门控：`serverCDREnabled`（p_api_version ≥ 16）、`hasQueueCallLog`、`queueViewRange`（1=仅队列来电 / 2=仅队列未接 / 3=全部）
- 删除：`deleteHistoryIds:completion:`（双轨 ID：新轨 cdrNewId / 旧轨 recordId 数字串；1 条走 deletepersonal、多条 ≥21 走 batch、多条 <21 逐条——SDK 内部处理）、`deleteAllHistorysWithCompletion:`
- 事件：`serverHistoryAdd` / `serverHistoryDelete:newList:` / `serverHistoryDeleteAll` / `serverHistoryMissCallCount:` / `serverHistoryQueueMissCallProcess:` / `historyPermissionChange:viewRange:`（addDelegate/removeDelegate 多播）
- 兼容：`YLSServerHistory.compatHistoryWithExtNum:` 转旧 `YLSHistory`，可复用现有 cell 与合并展示

约束：xcodeproj 非文件系统同步模式，新文件需手工登记 pbxproj；SDK 无模拟器 slice，验证一律真机构建；umbrella 头未收录新头，必须直接 `#import <linkus_sdk_iOS/YLSServerHistoryManager.h>`。

## Goals / Non-Goals

**Goals:**
- `serverCDREnabled == YES` 时通话记录页全功能走新数据源：六口径真实筛选、下拉刷新、触底分页、新轨删除、队列批量删除页、事件回调联动
- `serverCDREnabled == NO`（老 PBX）时行为与当前基线完全一致（零回归）
- 复用现有 `HistoryTableViewCell` 与 `MergeHistory` 合并展示，UI 结构不重写

**Non-Goals:**
- macOS 端改造（后置独立 change）
- 通话质量（hasCallQuality）、未接处理（processMissCall）——标记已读（checkMissedCallsForType + tab 角标）经验证需要后已纳入本期（tasks 4.6），仅 processMissCall 仍后置
- PBX 端 / SDK 内部实现
- Podfile 升级到新版 pod（SDK 发版后另行提交）

## Decisions

### D1 门控：单运行时开关，编译期硬依赖
- 编译期直接 import 新头（分支跟随未发布 SDK，本地 `./sync-sdk.sh` 联调）。**不用** respondsToSelector 双跑：双跑要求头文件在 1.2.1 中存在，事实不存在，编译都过不了，双跑没有意义。
- 运行时仅 `serverCDREnabled` 一个开关决定数据路径。VC 内两条路径收敛到同一组 UI（菜单/删除入口表现按口径与开关矩阵决定），数据装配处二选一。
- 回落路径 = 现有代码不动：`historyManager.historys` + `matchHistorySegment:`。新路径失败兜底同理（见 D6）。

### D2 分页状态机：VC 持有游标，切口径即重置
- VC 属性：`currentPage`、`hasMore`、`loading`（防重入）、`records`（当前口径已加载的 `YLSServerHistory` 数组）。
- `loadFirstPage`（口径切换/下拉刷新/事件触发）：page=1 全量替换 `records`；`loadNextPage`（触底）：page+1 追加，`loading=YES` 期间触底不重复请求。
- hasMore 完全信 SDK completion 语义：单口径=返回条数 < pageSize；All=任一通道满页。pageSize 固定 20。
- 六口径共用同一游标模型；切换口径（applyFilter）→ 重置 `currentPage=0, hasMore=YES` → `loadFirstPage`。
- 回落路径无分页（老 SDK 全量缓存），下拉刷新表现为重新拉取本地缓存过滤，触底无加载更多。

### D3 队列权限矩阵：置灰 + 点击提示
`hasQueueCallLog == NO` → 三个队列选项全部置灰；`== YES` 时按 `queueViewRange`：

| queueViewRange | 队列全部 | 队列未接 | 队列来电 |
|---|---|---|---|
| 3（全部） | ✓ | ✓ | ✓ |
| 2（仅未接） | 置灰 | ✓ | 置灰 |
| 1（仅来电） | 置灰 | 置灰 | ✓ |

置灰项点击 → toast 提示无权限（不切换筛选）。菜单每次弹出前实时读 `hasQueueCallLog`/`queueViewRange`（权限可能随 `historyPermissionChange` 变化）；若当前生效口径的权限被收回，回调中回落到"所有"。

### D4 模型转换：数据装配处统一转，UI 层零感知
- `fetchHistoryPage` 返回的 `YLSServerHistory` 在 VC 数据装配方法里立即 `compatHistoryWithExtNum:` 转成 `YLSHistory`，`MergeHistory`/cell/侧滑删除继续吃旧模型。
- 同时保留原 `YLSServerHistory`（平行数组或包装），删除时取双轨 ID（`isNewRecord` ? cdrNewId : recordId 数字串）传 `deleteHistoryIds:`。
- 理由：转换在单点发生，UI 层（cell、合并逻辑、section 头）完全不用动，改动面最小。代价：两份数组要保持索引对齐——用轻量包装对象（model + compatModel 成对）而不是平行数组，避免错位。

### D5 删除入口矩阵

| 入口 | 口径 | 行为 |
|---|---|---|
| 侧滑单条 | 任意 | 不弹确认（维持现状），新路径下 `deleteHistoryIds:@[双轨ID]`；成功后本地移除，依赖 `serverHistoryDelete` 回调统一重拉 |
| 右上角删除 | 个人三口径 + 所有 | 弹窗确认（沿用现有文案），确认后 `deleteAllHistorysWithCompletion:`（清个人记录，队列不受影响） |
| 右上角删除 | 队列三口径 | push `QueueBatchController`（复选/全选/禁选 canDel==NO 项、二次确认两态文案、Delete: n 批量 `deleteHistoryIds:`） |

- 批量页数据源：独立 `fetchHistoryPage` 拉当前队列口径（不复用主页 records，避免勾选状态与主页分页互相污染）；页内支持下拉刷新/继续触底加载。
- 60001（已被他人删除）：toast + 重拉当前列表（SDK 侧可能已部分删除，不能只做本地移除）。

### D6 事件回调 → UI 映射
`CalllogsViewController` 实现 `YLSServerHistoryManagerDelegate`（addDelegate 于 viewDidLoad，removeDelegate 于 dealloc）：

| 回调 | 动作 |
|---|---|
| `serverHistoryAdd` | `loadFirstPage`（当前口径） |
| `serverHistoryDelete:newList:` | `loadFirstPage` |
| `serverHistoryDeleteAll` | `loadFirstPage` |
| `serverHistoryMissCallCount:` | 更新未接角标（现有 tab 角标位） |
| `serverHistoryQueueMissCallProcess:` | `loadFirstPage`（当前口径为队列未接时） |
| `historyPermissionChange:viewRange:` | 重读权限矩阵；当前口径被收回则回落"所有" |

竞态控制：回调触发的 `loadFirstPage` 与用户触发的加载共用 `loading` 串行化（回调到来时若正在加载，置脏标记 `needsReload`，加载完成后补一次）。

### D7 新文件与工程登记
- 新增：`QueueBatchController.h/.m`、`QueueBatchCell.h/.m`（从 `.backup/cdr-mock-impl/QueueBatch/` 翻新，接口改为真数据）。
- 手工登记 pbxproj（PBXBuildFile / PBXFileReference / PBXGroup / Sources phase），构建以 `xcodebuild -workspace ... -destination 'generic/platform=iOS'` 真机验证。

## Risks / Trade-offs

- [compatHistory 字段完整性（duration/timeGMT 格式、未接状态映射）与现有 cell 展示不匹配] → 联调首日用真机逐字段核对转换结果；发现缺字段在 VC 装配处补齐，不改 SDK。
- [事件回调与分页请求竞态导致列表闪烁/重复] → loading 串行化 + needsReload 补拉（D6）；completion 主线程回调，UI 更新无锁。
- [deleteHistoryIds 部分成功（批量中混有他人已删）] → 统一按回调重拉处理，不依赖本地逐条移除推演最终态。
- [老 PBX 回落路径被新代码波及] → 回落分支代码保持原样不动；验收用例覆盖 serverCDREnabled=NO 真机场景。
- [同事/CI 在 SDK pod 发版前无法构建本分支] → 预期内，proposal 已注明；本地联调统一走 `./sync-sdk.sh`。
- [queueViewRange 语义与真实 PBX 配置不一致（无环境可验证 1/2 档）] → 矩阵按头文件注释实现；无法验证的档位至少保证置灰逻辑不崩溃，标注待真机环境补充验收。

## Migration Plan

1. 本分支按 tasks 实施，期间用 `./sync-sdk.sh` 保持本地 framework 最新
2. 真机验收：serverCDREnabled=YES（新 PBX）全功能 + =NO（老 PBX）回归
3. SDK 发版 pod（≥ v7 对应版本）后：更新 Podfile → `pod install` → 真机复验 → 合并
4. 回滚：整个 change 限于 Calllogs 模块 + 新增文件，git revert 单提交即可回基线

## Open Questions

- `serverHistoryMissCallCount:` 与 `personalMissCallCount`/`queueMissCallCount` 的更新时机差异（是否有独立推送）——实施中以真机日志观察为准，角标先只挂 personalMissCallCount
- 批量删除页是否需要搜索（设计稿未含）——本期不做，留待反馈
