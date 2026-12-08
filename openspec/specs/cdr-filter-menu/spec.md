# cdr-filter-menu — 六选项筛选菜单

### Requirement: 六选项筛选菜单
通话记录页左上角按钮点击后 SHALL 弹出 ActionSheet 筛选菜单，提供六个选项（名称对齐 Linkus 口径）：所有 / 个人全部 / 个人未接 / 队列全部 / 队列未接 / 队列来电，外加"取消"。按钮标题 SHALL 回显当前生效的筛选项。

`serverCDREnabled == YES`（新数据路径）时：所有 → `YLSHistoryCallLogTypeAll`（个人+队列混排）、个人全部 → `PersonAll`、个人未接 → `PersonMiss`、队列全部 → `QueueAll`、队列未接 → `QueueMiss`、队列来电 → `QueueIncoming`，均通过 `fetchHistoryPage:pageSize:callLogType:completion:` 拉取真实数据。此路径下"所有"与"个人全部"列表不同（混排 vs 仅个人）。

选项固定展示（demo 简化）：`serverCDREnabled == YES` 时固定六项（无权限的队列项选中后列表为空，由用户自行切换，不做权限裁剪与自动回落）；`== NO` 时固定 个人全部/个人未接 两项（老 PBX 无队列数据源，显示队列项会切出错误状态）。弹层为底部 HWPanModal 列表（行高 56、右侧 Public_Check 勾选当前项）。

`serverCDREnabled == NO`（老 PBX）时行为 SHALL 与旧基线完全一致（本地过滤，队列项 toast 占位）。

#### Scenario: 个人口径过滤（新路径）
- **WHEN** 新路径下用户选择"所有"/"个人全部"/"个人未接"
- **THEN** 按对应 YLSHistoryCallLogType 拉取并展示该口径记录，按钮标题回显选项名（"所有"为混排含队列记录，"个人全部"仅个人记录）

#### Scenario: 队列口径真实筛选
- **WHEN** 新路径且有权限用户选择"队列全部"/"队列未接"/"队列来电"
- **THEN** 拉取对应队列口径记录并展示，按钮标题回显选项名

#### Scenario: 队列选项固定展示
- **WHEN** 新路径下无队列权限的用户选择队列口径
- **THEN** 选项仍显示，选中后列表为空（SDK 对无权限通道返回空），不做自动回落

#### Scenario: 队列权限动态变化
- **WHEN** `historyPermissionChange:viewRange:` 回调收回当前生效口径的权限
- **THEN** 筛选自动回落到"所有"并重拉列表

#### Scenario: 老平台回落
- **WHEN** `serverCDREnabled == NO`
- **THEN** 行为与旧规格基线一致："所有"/"个人全部"本地过滤 selectIndex=0、"个人未接" selectIndex=1、队列三项 toast 占位不切换

#### Scenario: 事件刷新沿用当前筛选
- **WHEN** 新路径收到 serverHistoryAdd / serverHistoryDelete / serverHistoryDeleteAll 回调
- **THEN** 按当前口径重新拉取 page 1 展示（详见 cdr-paging 规格）

### Requirement: 记录名称与队列图标显示
新路径下通话记录行名称 SHALL 参考主工程 Linkus：优先显示服务端联系人名（contact_name），为空回落号码；未接记录名称红色（沿用现有行为）。`pathType == "Queue"` 的行 SHALL 显示 Call_Queue 图标，`pathType == "RingGroup"` 显示 Call_Group 图标（图标资源取自主工程），均覆盖默认的呼出方向图标。老路径行为不变（显示号码、仅呼出显示 Call_Made）。

#### Scenario: 联系人名优先显示
- **WHEN** 新路径下记录的 contact_name 非空
- **THEN** 行名称显示联系人名；contact_name 为空时显示号码

#### Scenario: 队列记录图标
- **WHEN** 新路径下记录 pathType 为 Queue（或 RingGroup）
- **THEN** 行左侧显示 Call_Queue（或 Call_Group）图标，覆盖呼出方向图标；其他记录仅呼出显示 Call_Made

#### Scenario: 老路径显示不变
- **WHEN** serverCDREnabled == NO
- **THEN** 行名称与图标显示与旧基线一致
