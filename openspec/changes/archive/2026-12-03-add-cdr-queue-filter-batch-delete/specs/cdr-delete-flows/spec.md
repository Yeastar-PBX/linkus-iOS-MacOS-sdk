# cdr-delete-flows — 删除确认（轻量版）

## ADDED Requirements

### Requirement: 清空确认弹窗
右上角清空按钮点击后 SHALL 先弹出确认对话框，文案 MUST 注明仅清空个人通话记录、队列通话记录不受影响；用户确认后调用现有 SDK `historyManagerRemoveAll` 执行清空，取消则不动作。

#### Scenario: 确认清空
- **WHEN** 用户点击右上角清空按钮并在弹窗中确认
- **THEN** 执行 `historyManagerRemoveAll`（现有 SDK 调用，与改造前一致），列表清空

#### Scenario: 取消清空
- **WHEN** 用户在确认弹窗中点击 Cancel
- **THEN** 不执行任何删除，列表不变

### Requirement: 侧滑单条删除维持现状
侧滑单条删除 SHALL 直接执行（不弹确认），行为与改造前基线完全一致。

#### Scenario: 侧滑直接删除
- **WHEN** 用户侧滑某条记录点击 Delete
- **THEN** 不弹确认，直接调用 `historyManagerRemove:` 删除（基线行为）

## 已顺延（SDK v7 后另起 change）

以下能力在轻量版中**不在范围**，待 SDK v7 提供队列数据源后按 `docs/cdr-demo-design.md` 实施：

- 队列批量删除页（勾选/全选/禁选/两态确认文案/Delete: n）
- 删除 errcode 60001（已被他人删除）toast + 重拉容错
- 20050/20161/21001/20157 等事件的列表联动
