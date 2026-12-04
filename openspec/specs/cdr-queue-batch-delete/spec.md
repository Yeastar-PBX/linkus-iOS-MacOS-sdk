# cdr-queue-batch-delete — 队列批量删除页


### Requirement: 批量删除页入口
队列批量删除页为独立页面，仅在新路径（`serverCDREnabled == YES`）且当前口径为队列口径时，由右上角删除按钮 push 进入。页面 SHALL 以独立数据源展示当前队列口径的记录（复用 fetchHistoryPage 分页，不与主页列表共享游标与数据）。

#### Scenario: 进入批量删除页
- **WHEN** 新路径下当前口径为队列任一口径，用户点击右上角删除
- **THEN** push 批量删除页，页面加载该口径记录列表

#### Scenario: 批量页独立数据源
- **WHEN** 批量删除页内继续滚动加载或下拉刷新
- **THEN** 使用页面自身的分页游标拉取，不影响主页列表状态

### Requirement: 复选与批量删除
批量删除页 SHALL 提供：每条记录的复选框（`canDel == NO` 的记录禁选并视觉禁用）、全选、底部删除按钮（标题 `Delete: n`，n 为已选数量，n=0 时禁用）。点击删除 SHALL 弹出页内二次确认，确认文案为两态：n=1 单条文案 / n>1 批量数量文案。确认后调用 `deleteHistoryIds:` 批量删除，成功后重拉页内列表并清空选择。

#### Scenario: 勾选与全选
- **WHEN** 用户勾选记录或点击全选
- **THEN** 删除按钮标题更新为 Delete: n；全选仅选中所有 canDel=YES 的记录

#### Scenario: 禁选项
- **WHEN** 某条记录 canDel=NO
- **THEN** 该条复选框禁选并视觉禁用，全选不包含该条

#### Scenario: 空选择禁用删除
- **WHEN** 已选数量为 0
- **THEN** 删除按钮禁用，点击无动作

#### Scenario: 二次确认两态文案
- **WHEN** 已选 1 条点击删除
- **THEN** 确认文案为单条样式；已选多条时为批量数量样式（如"Delete 3 records?"）

#### Scenario: 确认批量删除
- **WHEN** 用户在二次确认中点击确认
- **THEN** 调用 `deleteHistoryIds:` 传入所选记录双轨 ID，成功后重拉页内列表、清空选择；失败按 60001 容错规格处理（见 cdr-delete-flows）
