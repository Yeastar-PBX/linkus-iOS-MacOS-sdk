## MODIFIED Requirements

### Requirement: 清空确认弹窗
右上角删除按钮的行为 SHALL 按当前口径区分：

- **个人口径 / 所有**：点击后先弹确认对话框，文案 MUST 注明仅清空个人通话记录、队列通话记录不受影响。新路径（`serverCDREnabled == YES`）确认后调用 `deleteAllHistorysWithCompletion:`；老路径维持 `historyManagerRemoveAll`。取消则不动作。
- **队列口径**（新路径且有权限）：点击后不弹窗，push 队列批量删除页（详见 cdr-queue-batch-delete 规格）。老路径下队列口径不可达（占位 toast 不切换），此分支不存在。

#### Scenario: 确认清空（新路径）
- **WHEN** 新路径下当前口径为个人口径或"所有"，用户点击右上角删除并在弹窗中确认
- **THEN** 调用 `deleteAllHistorysWithCompletion:`，成功后列表按回调重拉

#### Scenario: 取消清空
- **WHEN** 用户在确认弹窗中点击 Cancel
- **THEN** 不执行任何删除，列表不变

#### Scenario: 老平台回落
- **WHEN** `serverCDREnabled == NO`
- **THEN** 弹窗确认后调用 `historyManagerRemoveAll`（与旧基线一致）

#### Scenario: 队列口径删除入口
- **WHEN** 新路径下当前口径为队列任一口径，用户点击右上角删除
- **THEN** 不弹窗，push 队列批量删除页

### Requirement: 侧滑单条删除维持现状
侧滑单条删除 SHALL 直接执行（不弹确认）。新路径下调用 `deleteHistoryIds:` 传入双轨 ID（`isNewRecord` ? `cdrNewId` : `recordId` 数字串）；老路径维持 `historyManagerRemove:`。

#### Scenario: 侧滑直接删除（新路径）
- **WHEN** 新路径下用户侧滑某条记录点击 Delete
- **THEN** 不弹确认，调用 `deleteHistoryIds:` 删除该条，成功后依赖 serverHistoryDelete 回调重拉列表

#### Scenario: 侧滑直接删除（老平台）
- **WHEN** `serverCDREnabled == NO` 且用户侧滑删除
- **THEN** 不弹确认，调用 `historyManagerRemove:`（旧基线行为）

## ADDED Requirements

### Requirement: 删除容错（60001）
新路径删除（单条/清空/批量）返回 errcode 60001（记录已被他人删除）时 SHALL toast 提示并重新拉取当前列表，不得仅做本地移除。

#### Scenario: 60001 容错
- **WHEN** 删除请求返回 60001
- **THEN** toast 提示记录已被删除，列表重新拉取以对齐服务端实际状态
