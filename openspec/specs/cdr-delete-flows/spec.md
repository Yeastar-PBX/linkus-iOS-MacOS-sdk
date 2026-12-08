# cdr-delete-flows — 删除流程（新轨）

### Requirement: 清空确认弹窗
右上角删除按钮的行为 SHALL 按当前口径区分：

- **个人口径 / 所有**：点击后先弹确认对话框，文案 MUST 注明仅清空个人通话记录、队列通话记录不受影响。新路径（`serverCDREnabled == YES`）确认后调用 `deleteAllHistorysWithCompletion:`；老路径维持 `historyManagerRemoveAll`。取消则不动作。
- **队列口径**（新路径）：右上角删除按钮 SHALL 隐藏——SDK 已移除批量删除能力，清空仅作用于个人记录，队列口径下语义不成立。

#### Scenario: 确认清空（新路径）
- **WHEN** 新路径下当前口径为个人口径或"所有"，用户点击右上角删除并在弹窗中确认
- **THEN** 调用 `deleteAllHistorysWithCompletion:`，成功后列表按回调重拉

#### Scenario: 取消清空
- **WHEN** 用户在确认弹窗中点击 Cancel
- **THEN** 不执行任何删除，列表不变

#### Scenario: 老平台回落
- **WHEN** `serverCDREnabled == NO`
- **THEN** 弹窗确认后调用 `historyManagerRemoveAll`（与旧基线一致）

#### Scenario: 队列口径删除入口隐藏
- **WHEN** 新路径下当前口径为队列任一口径
- **THEN** 右上角删除按钮隐藏；切回个人口径/所有后恢复显示

### Requirement: 侧滑单条删除维持现状
侧滑单条删除 SHALL 直接执行（不弹确认）。新路径下调用 `deleteHistory:`（单条接口，SDK 已移除批量删除；合并组内逐条调用）；老路径维持 `historyManagerRemove:`。

#### Scenario: 侧滑直接删除（新路径）
- **WHEN** 新路径下用户侧滑某条记录点击 Delete
- **THEN** 不弹确认，调用 `deleteHistory:` 删除该条，成功后依赖 serverHistoryDelete 回调重拉列表

#### Scenario: 侧滑直接删除（老平台）
- **WHEN** `serverCDREnabled == NO` 且用户侧滑删除
- **THEN** 不弹确认，调用 `historyManagerRemove:`（旧基线行为）

### Requirement: 删除结果处理
新路径删除（单条/清空）失败 SHALL toast 提示；成功依赖事件回调重拉。60001（他端已删）已由 SDK 内部消化为成功（completion 不再吐出），demo 侧无需单独处理。

#### Scenario: 删除失败
- **WHEN** 删除请求返回非 0 错误码
- **THEN** toast 提示删除失败
