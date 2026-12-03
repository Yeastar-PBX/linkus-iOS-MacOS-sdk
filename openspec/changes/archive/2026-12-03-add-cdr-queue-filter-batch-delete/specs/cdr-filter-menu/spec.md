# cdr-filter-menu — 六选项筛选菜单

## ADDED Requirements

### Requirement: 六选项筛选菜单
通话记录页左上角按钮点击后 SHALL 弹出 ActionSheet 筛选菜单，提供六个选项（名称对齐 Linkus 口径）：所有 / 个人全部 / 个人未接 / 队列全部 / 队列未接 / 队列来电，外加"取消"。按钮标题 SHALL 回显当前生效的筛选项。

#### Scenario: 个人全部过滤
- **WHEN** 用户在菜单中选择"所有"或"个人全部"
- **THEN** 列表显示全部通话记录（现有 SDK historys 本地过滤，selectIndex=0），按钮标题回显对应选项名

#### Scenario: 个人未接过滤
- **WHEN** 用户在菜单中选择"个人未接"
- **THEN** 列表仅显示未接记录（selectIndex=1），按钮标题回显"个人未接"

#### Scenario: 队列口径占位
- **WHEN** 用户在菜单中选择"队列全部"/"队列未接"/"队列来电"任一项
- **THEN** toast 提示队列通话记录依赖 SDK v7，当前筛选保持不变（列表与按钮标题不切换）

#### Scenario: 数据刷新沿用当前筛选
- **WHEN** SDK 回调 historyReload（新记录到达等）
- **THEN** 按当前 selectIndex 重新过滤展示（行为与改造前一致）
