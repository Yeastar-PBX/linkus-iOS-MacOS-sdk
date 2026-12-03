# LinkusDemo CDR 页面设计：筛选对齐 Linkus + 队列批量删除

> 仓库：linkus-iOS-MacOS-sdk（LinkusDemo，iOS UIKit + macOS SwiftUI 双端）
> 配套：SDK 详设 `linkus-sdk-ios/dev-flow/CDR-Timeline适配/docs/ios-design.md`（v6）、
> 接口清单 `同目录/api-event-integration.md`
> 源码参照：Linkus 主工程（LinkusUDT/Linkus，D5.31-v26.1-recordingTrans），行号均为主工程路径
> 创建：2026-12-02

## 1. 背景与目标

Demo 当前通话记录页只有 All/Missed 两个**本地过滤**入口（`CalllogsViewController.m:229`，
`HistoryProvider.m:20` 对 `historys` 内存缓存过滤），无法覆盖新链路的队列口径与批量删除验收。

目标：

1. 筛选结构对齐 Linkus 通话记录页：**所有 / 个人全部 / 个人未接 / 队列全部 / 队列未接 / 队列来电**，
   可见性按账号权限门控。
2. 队列相关 tab 支持**点击进入独立页面批量删除**（对齐 Linkus `QueueCallLogController`）。
3. 携带事件日志面板，作为测试观测点。

> **版本对齐**：SDK 详设已升 **v7**（2026-12-02，决策 #12 改判）——queue 通道、processmisscall、
> 20155/20157、未读数双口径已官方纳入本期，并新增 `YLSServerHistory` 新模型（对齐主工程
> ServerHistory 字段集）。本文 §3 依赖已按 v7 对齐，其中两项缺口（viewRange 暴露、权限变化回调）
> 需 SDK 侧确认补齐。

## 2. Demo 现状（改造基线）

| 项 | 现状 | 位置 |
|---|---|---|
| 筛选 | 左上角按钮 All ↔ Missed 切换，`selectIndex` 0/1，纯本地过滤 | `CalllogsViewController.m:229-235` |
| 数据源 | `historyManager.historys`（SDK 缓存）→ demo 自合并 `MergeHistory`（同号码+同状态归并） | `HistoryProvider.m:20-68` |
| 删除 | 右上 RemoveAll（清空）；侧滑单条 `historyManagerRemove:` | `CalllogsViewController.m:152-164/224` |
| 回调 | `historyReload:` 全量刷当前 tab；`historyMissCallCount:` 仅 NSLog | `CalllogsViewController.m:172-178` |

macOS 端（SwiftUI）无独立 CDR 列表页，本次 iOS 先行，macOS 同逻辑移植（§5.5）。

## 3. 前置依赖：SDK 能力（按详设 v7 对齐）

**v7 已定**（additive，登记《Linkus SDK接口项》；v7.2 起新接口/属性/delegate 均归**公开类 `YLSServerHistoryManager`**，旧 `YLSHistoryManager` 协议零修改）：

| # | 能力 | v7 接口 | demo 用途 |
|---|---|---|---|
| 1 | 按类型分页查询 | `- historyManagerFetchPage:pageSize:callLogType:completion:`（枚举 `YLSHistoryCallLogType` 六值，对齐主工程 `CallLogType`；SDK 内部映射 `search_type`+`status`；**All=双通道内部归并**，各自独立游标） | 所有 tab 拉取/翻页，demo 不做归并 |
| 2 | 删除（单条/批量） | 按条数路由（v7.2）：count==1 → `deletepersonal` 单数键；count>1 → `batchdeletepersonal` 双列表；<21 批量降级逐条（详设 4.4.5 G4） | 批量页删除执行（demo 传记录数组或逐条，以 SDK 最终签名为准） |
| 3 | 队列处理 | `- historyManagerProcessMissCall:processResult:completion:` | 可选：处理三态入口（§8） |
| 4 | 新模型 | `YLSServerHistory`（对齐主工程 ServerHistory 字段集：`canDel`/`pathType`/`flag`/`cdrNewId`/process 三字段等） | demo 队列相关页面数据源；旧 `YLSHistory` 仅旧接口/兼容层 |
| 5 | 队列权限只读 | `historyManagerHasQueueCallLog`（20157 到达刷新） | tab 集合门控 |

**待 SDK 确认的缺口**（demo 依赖，v7 未覆盖；G3/G5 已于 2026-12-03 确认为本期必做）：

| # | 缺口 | 影响 | 建议 |
|---|---|---|---|
| G1 | `queue_call_log_view_range` 未暴露（v7 只有 `hasQueueCallLog`） | demo 无法按 1/2/3 档生成 tab 集合（§4.1 门控矩阵） | SDK 从 `pseries_get_unread_miss_call` 响应顺带缓存 `queueViewRange` 只读属性 |
| G2 | 权限变化无 delegate 通知（v7 20157 只回调合计未读数） | demo 无法实时重建 tab 集合 | delegate 增 `historyPermissionChange:`（additive） |
| G3 | 未读数 personal/queue **双单口径未暴露**（仅合计回调；SDK 内部已维护两计数） | tab 级数字显示不出来（§4.5.1） | SDK 增只读属性 `personalMissCallCount` / `queueMissCallCount`；demo 收合计回调后读属性刷新 tab 数字，无需新增 delegate 方法 |
| G4 | `batchdeletepersonal` 为 ≥21 接口，v7 未写版本守卫 | 16~20 PBX 批量删除不可用 | 已定方案（详设 4.4.5 v7.4）：count>1 且 <21 **降级为逐条 `deletepersonal` 循环**，不报错；demo 无需按版本区分按钮 |
| G5 | 标记已读只有双口径全清的 `checkMissedCalls` | 进任一未接 tab 会把两个口径一起清零，tab 级数字（§4.5.1）形同虚设 | SDK 增 `- (void)checkMissedCallsForType:(YLSHistoryCallLogType)type;`（内部映射 `mark_type`；底层 API 天然支持，主工程即按口径调 `ServerHistoryManager.m:527-528`）；现有 `checkMissedCalls` 保留双口径语义不变 |
| G6 | 20067 回调若按合计值去重会漏刷新 | person+1 / queue-1 时合计不变，但两个 tab 数字都该刷新 | SDK 实现约束：**任一口径变化都触发 `historyMissCallCount:` 回调**，禁止用合计值判等去重 |

接口/事件全集见 `api-event-integration.md` §1/§3（v7 全量纳入：searchpersonal 双 search_type、
batchdeletepersonal、processmisscall、20155/20157、20067 双口径）。

## 4. 目标功能结构

### 4.1 筛选 tab 与参数映射

`CallLogType` → searchpersonal 参数（对齐主工程 `ServerHistoryManager.m:336-351`）：

| Tab（demo 英文文案） | 枚举 | search_type | status |
|---|---|---|---|
| All 所有 | CallLogTypeAll | personal + queue 双请求归并 | 0 |
| Personal 个人全部 | CallLogTypePersonAll | personal | 0 |
| Missed 个人未接 | CallLogTypePersonMiss | personal | 2 |
| Queue All 队列全部 | CallLogTypeQueueAll | queue | 0 |
| Queue Missed 队列未接 | CallLogTypeQueueMiss | queue | 2 |
| Queue Incoming 队列来电 | CallLogTypeQueueIncoming | queue | 1 |

Tab 可见性门控（对齐主工程 `ServerCalllogsViewController.m:169-193` `groupData`）：

| 条件 | Tab 集合 |
|---|---|
| `hasQueueCallLog == NO` | 仅 Personal All / Missed（现状降级） |
| `hasQueueCallLog && viewRange == 1` | All / Personal All / Personal Missed / Queue Incoming |
| `hasQueueCallLog && viewRange == 2` | All / Personal All / Personal Missed / Queue Missed |
| `hasQueueCallLog && viewRange == 3` | 全部 6 个 |

20157 到达 → 重拉权限 → `historyPermissionChange:` → demo 重建 tab 并回退到 Personal All
（对齐主工程 `showQueuePermissionReload` 行为，`ServerCalllogsViewController.m:432`）。

### 4.2 列表页数据流

- 每个 tab 独立数据：进入/切换 tab → `historyManagerFetchPage:1 pageSize:callLogType:` → loadMore
  递增 page；单通道 `hasMore = lists.count < pageSize` 触底判定。
- **All tab 双通道归并在 SDK 内部**（v7 4.4.3：personal/queue 各拉一页按 timestamp 合并，双通道
  独立游标，`hasMore = 任一通道返回满页`）——demo 直调直显，**不实现归并逻辑**。
- 队列相关 tab 数据源用 `YLSServerHistory`（`canDel`/`pathType` 直接可用）；个人 tab 若沿用
  `MergeHistory` 合并展示，经兼容层 `YLSHistory` 转换。
- MergeHistory 本地合并逻辑保留（展示层行为，与 Linkus"通话记录合并展示"语义一致）。

### 4.3 队列批量删除页（新页面）

入口：当前 tab ∈ {Queue All, Queue Missed, Queue Incoming} 时，列表页头部右侧按钮由
`Clear`（清空，仅 personal）变为 `Delete` → push 独立页面（对齐主工程
`ServerCalllogsViewController.m:204-209`：队列 tab 的头部按钮语义切换 + present 管理页）。

页面行为（对齐 `QueueCallLogController.m`，demo 简化为 push）：

| 项 | 行为 | 主工程锚点 |
|---|---|---|
| 数据 | 进页拉 page1，滚动 loadMore，独立于列表页缓存 | `QueueCallLogController.m:102/126`（独立类方法 `callLogList:page:`，不共享主缓存） |
| 行渲染 | 勾选框 + 姓名 + 队列图标；`canDel == NO` 的行勾选框置灰禁选 | `QueueCallLogCell.m:118-129/220-229` |
| 勾选标识 | 双轨：`flag=="new"` 用 `cdrNewId`（字符串），否则 `id`（数值）——SDK 若不公开这两个字段，则 demo 直接持有 `YLSHistory` 对象数组比对 | `QueueCallLogController.m:221/242` |
| 全选 | 跳过禁选行；已全选则取消全部；按钮文案 Select All ↔ Deselect All | `QueueCallLogController.m:190-205/253` |
| 删除按钮 | 未选禁用；选中显示 `Delete: n` | `QueueCallLogController.m:267-274` |
| 删除确认 | 弹窗文案二选一：选中项含 `canDel`（管理员可删）→ "含管理员可删除记录"提示；否则坐席提示。demo 英文简化，但**必须区分两态**（验收点） | `QueueCallLogController.m:139-159` |
| 删除执行 | 调 SDK `historyManagerRemove:`（v7 4.4.5 批量语义，内部双轨分拣一次调用；G4 版本守卫）→ 成功本地移除选中行 + 重拉 page1；失败 toast，列表不动 | `QueueCallLogController.m:166-183` |
| 退出 | 左上返回列表页 | — |

### 4.4 单条删除与清空（现有入口适配）

- 侧滑单条：统一走 `historyManagerRemove:`（v7 下内部即 `batchdeletepersonal` 双轨分拣），全 tab
  行为一致；队列记录删除失败 `errcode==60001`（已被他人删除）时 toast + 重拉当前页（对齐主工程
  `ServerCalllogsViewController.m:350-353`）。
- 右上 Clear（非队列 tab）：维持 `historyManagerRemoveAll`（服务端 `deleteallpersonal` 仅清 personal，
  不影响队列记录——对齐主工程"清空不含队列"提示语义，demo 加 confirm 文案注明）。

### 4.5 事件与未读数

| 事件 | demo 行为 |
|---|---|
| 21001（新 CDR） | 当前 tab 重拉 page1（队列 tab 同样适用） |
| 20050（他端删除） | 按 SDK 回调刷新当前 tab；批量页同步移除（对齐主工程 `serverHistoryDelete:newList:`） |
| 20161（他端清空） | 当前 tab 清空重拉 |
| 20067（未读数） | `historyMissCallCount:` 触发刷新（G6：任一口径变化都回调）→ 读 G3 属性刷新 tab 数字 + 总角标（合计） |
| 20155（队列处理回写） | SDK 联动更新缓存中记录的 process 三字段（含 sync_cdr_ids）→ demo 收 reload 刷新记录行状态展示（§4.6） |
| 20157（队列权限） | SDK 刷新权限+双未读数 → `historyPermissionChange:`（G2）→ 重建 tab 集合，回退 Personal All |
| 事件日志面板 | 每条事件打印：事件码 + 时间 + payload 摘要 + 触发的请求（测试观测核心） |

### 4.5.1 未读数方案：tab 级数字 + 按口径标已读（2026-12-03 确认）

**数字显示**：「Personal Missed」「Queue Missed」两个 tab 标题后各显示对应单口径数字
（读 SDK G3 属性）；总角标（如有）用合计。数字是服务端权威值，客户端不逐条计算（主工程同机制，
逐条记录无 read 字段）。

**标记已读（按口径，G5）**——交互原则"用户看到该口径的未接列表 = 该口径已读"：

| 时机 | 动作 | 对齐主工程 |
|---|---|---|
| 切到 Personal Missed tab | `checkMissedCallsForType:PersonMiss` → personal 数字归零，**queue 数字不动** | `ServerCalllogsViewController.m:63-66`（口径化） |
| 切到 Queue Missed tab | `checkMissedCallsForType:QueueMiss` → queue 数字归零 | 同上 |
| 正停留在某未接 tab 时 20067 又来新未接 | 自动再标该口径（正看着列表=已看到），避免数字挂着不消 | `RootCallsViewController.m:182-186` |
| App 回前台且停在未接 tab | 同上 | `RootCallsViewController.m:195-204` |

注意：demo 现状 `viewWillAppear` 无条件 `checkMissedCalls`（`CalllogsViewController.m:52-55`）为双
口径全清，**必须改为上表按口径触发**，否则 tab 级数字立即失效。

### 4.6 处理状态更新（processmisscall，2026-12-03 确认纳入）

**业务语义**：队列未接的跟进协作标记（≠已读）——把"未处理/处理中/已处理"写到**单条记录**上，
同时落处理人（`processExt`）与时间（`processTime`）；不影响未读数。仅队列未接记录
（`pathType=="Queue" && status==Missed`）提供入口。

**demo 交互**（最小形态，无详情页）：

1. 队列未接记录行提供入口：**长按弹 ActionSheet 三选一**（Unprocessed / Processing / Processed）。
2. 选中 → 调 SDK `historyManagerProcessMissCall:processResult:completion:`（v7 已定接口，
   双轨 ID 由 SDK 内部分拣）。
3. 成功 → 本地更新该行展示：状态标签 + 处理人 + 处理时间（渲染参照主工程
   `SerHistCenterCell.m:168-177` 三态标签、`QueueDealTableView.m:186-196` 操作人/时间文案）。
4. 他端（Web/其他端）处理同一条 → 20155 推送 → SDK 自动回写缓存（含 sync_cdr_ids 联动）→
   demo 收 reload 刷新，无需自己匹配。

**实现落点**：`CalllogsViewController` 长按手势 + `UIAlertController`（ActionSheet）；记录行 cell
加状态标签渲染（`YLSServerHistory.processResult/processExt/processTime` 直读）。

## 5. 实现说明

### 5.1 文件落点（iOS）

```
LinkusDemo/iOS/Modules/Calllogs/
├── CalllogsViewController.m        # 改造：tab 筛选（替换 All/Missed 切换）、头部按钮语义切换
├── History/HistoryProvider.m       # 改造：matchHistorySegment → 按类型拉取 + All 双路归并
└── QueueBatch/QueueBatchController.*   # 新增：队列批量删除页（.h/.m/cell）
```

### 5.2 状态机要点

- 列表页：`currentCallLogType` + 每 tab 的 `page/hasMore/dataArray`；切 tab 即切数据源，
  不共享缓存（除主缓存 personal 首页仍由 SDK 维护）。
- 批量页：`selectedSet`（按对象或双轨 id）；全选判定 `selected.count + disabled.count == total`。

### 5.3 macOS 端

SwiftUI 同逻辑移植：Picker/Menu 做 tab 筛选，Queue tab 进 sheet 批量删除页；
数据层走同一批 SDK 接口。iOS 验收后跟进，不阻塞本期。

## 6. Linkus 主工程处理逻辑参考（demo 同步依据）

| # | 逻辑 | 主工程实现 | demo 采纳方式 |
|---|---|---|---|
| 1 | tab 集合生成（viewRange 门控） | `ServerCalllogsViewController.m:169-193` | §4.1 门控表照搬 |
| 2 | 双请求归并交叉分页（All tab） | `ServerHistoryManager.m:238-333`（双 jsondata）+ `:409-454`（分桶排序截断） | SDK `FetchPage(All)` 内部实现蓝本（v7 4.4.3），demo 仅调用 |
| 3 | 队列 tab 独立分页查询 | `ServerHistoryManager.m:579-621`（`callLogList:page:` 类方法，status 映射 0/1/2） | SDK `FetchPage(Queue*)` 蓝本 |
| 4 | 批量删除双轨分拣 | `ServerHistoryManager.m:687-726`（NSString→new 列表/NSNumber→old 列表，一次 batchdeletepersonal） | SDK 内部实现；demo 只传对象数组 |
| 5 | 删除确认文案矩阵 | `QueueCallLogController.m:139-159`：任一选中 `canDel`→管理员文案，否则坐席文案 | §4.3 两态 confirm |
| 6 | 无权限行禁选/全选跳过 | `QueueCallLogController.m:220-229/190-205` | §4.3 |
| 7 | 删除成功本地移除+重拉 | `QueueCallLogController.m:170-183`（先按 id 集移除，再 `setupConfigurator` 重拉） | §4.3 删除执行 |
| 8 | 头部按钮语义切换（清空↔删除） | `ServerCalllogsViewController.m:161-167`（队列 tab+p_api_version≥21 → "删除"） | §4.3 入口；批量删除依赖 ≥21 接口，SDK `historyManagerRemoveBatch:` 内部守卫（§3-2），demo 头部按钮按 SDK 暴露的版本能力决定 Delete/Clear 形态 |
| 9 | 20157 权限变化处理 | `ServerHistoryManager.m:114-124`（重拉权限比对，变化→广播重载）+ `ServerCalllogsViewController.m:432`（回退默认 tab） | §4.5 |
| 10 | 20050 双列表回写 | `ServerHistoryManager.m:126-140`（`cdr_id_list`+`new_cdr_id_list`）→ 列表移除 | SDK 回调，demo 刷当前 tab |
| 11 | 20067 未读数拆分 | `ServerHistoryManager.m:142-169`（personal/queue 两口径互推） | §4.5 |
| 12 | 清空不含队列 | `ServerCalllogsViewController.m:211-227`（专用确认文案） | §4.4 confirm 注明 |

## 7. 测试验收流程（demo 覆盖）

前置环境：P 系列 PBX `p_api_version ≥ 16`（建议 ≥21，对齐 Linkus 批量删除版本）；
测试账号 A（坐席，入队，有队列通话记录权限）、账号 B（Web 端同租户）；viewRange 可配置三档。

| # | 流程 | 预期 | 覆盖 |
|---|---|---|---|
| 1 | A 登录 → 检查 tab 集合 | 按 viewRange 档位显示（§4.1 三档矩阵逐一配） | 权限门控 |
| 2 | 关闭 A 队列权限（PBX 侧）→ 20157 | tab 收缩为 Personal 两项，自动回退 Personal All | 20157 |
| 3 | 各 tab 拉取+翻页 | 数据只含对应口径（个人/队列、全部/未接/来电） | searchpersonal 参数 |
| 4 | All tab 混排 | 个人+队列按时间归并，无重复；一路翻尽后另一路续拉 | 双请求归并 |
| 5 | 队列 tab → 头部 Delete → 批量页 | 勾选/全选/禁选行为正确；Delete: n 计数正确 | 批量页交互 |
| 6 | 混合勾选（new+legacy）删除 | 抓包一次 batchdeletepersonal 带双列表；本端移除；Web 端实时消失 | 双轨分拣 + 20050 |
| 7 | 删除确认两态 | 选中含管理员可删行 vs 纯坐席行，文案不同 | canDel 矩阵 |
| 8 | B 在 Web 删队列记录 | A 的批量页/列表实时移除 | 20050 |
| 9 | 未接来电 | `historyMissCallCount:`（合计）更新；Queue Missed 单值角标视 G3 落地情况 | 20067 双口径 |
| 10 | 队列 tab 侧滑单条 | 删除成功，与批量页数据一致 | 单条删除收敛 |
| 11 | 非队列 tab Clear | 仅个人清空，队列 tab 数据不受影响 | deleteallpersonal 语义 |
| 12 | 事件日志面板 | 全程事件码+请求可追溯 | 观测点 |
| 13 | 断网/恢复 | 各 tab 缓存不崩，恢复自愈 | 容错 |
| 14 | tab 级数字 | 产生个人/队列未接后，两个 Missed tab 各显对应数字（互不串扰） | G3 双单口径 |
| 15 | 按口径标已读 | 进 Personal Missed → 仅 personal 归零（queue 数字保留）；进 Queue Missed 反之 | G5 + 20067 |
| 16 | 正停留自动标 | 停在 Missed tab 时新未接到达 → 数字先 +1 又自动归零（不残留） | §4.5.1 触发时机 |
| 17 | 处理三态·本端 | 长按队列未接 → 标 Processing → 行上显示状态+处理人+时间；未读数**不变** | processmisscall |
| 18 | 处理三态·他端 | B 在 Web 处理同一条 → A 的列表实时刷新状态（20155） | 20155 回写 |

（流程 1-4/9/13 与 `api-event-integration.md` §5.1 personal 必测项重叠，验收时合并执行。）

## 8. 范围外 / 可选增强

- CDR 详情页、录音、备注、AI 总结等详情域接口。
- demo 多语言（维持英文）与 UI 自动化 testId（如测试需要可按 Linkus testId 命名补）。
- ~~队列未接"处理"三态~~ → 已于 2026-12-03 纳入本期（§4.6）。
