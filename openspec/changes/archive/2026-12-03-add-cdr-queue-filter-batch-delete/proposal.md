# CDR 筛选菜单与删除确认（轻量交互版）

> 2026-12-02 方向修正：原"六 tab + mock 双跑"方案已实现后经用户裁定回退（过重），改为在现有数据路径上做轻量交互改造。完整设计仍保留在 `docs/cdr-demo-design.md`，作为 SDK v7 落地后的实施蓝本。

## Why

Demo 通话记录页的筛选只有左上角 All↔Missed 两态循环点击，不可发现、无法对齐 Linkus 主工程的六口径筛选；右上清空按钮无确认，误触即清空。SDK v7（分页/队列数据接口）发布前，队列口径无数据源，但交互壳可以先就位。

## What Changes

- 左上角按钮改为**筛选菜单**（ActionSheet 六选项，名称对齐 Linkus：所有 / 个人全部 / 个人未接 / 队列全部 / 队列未接 / 队列来电）；前三个用现有 SDK `historys` 数据本地过滤（"所有"与"个人全部"在当前数据源下列表相同），三个队列选项占位 toast 提示等待 SDK v7
- 右上角清空按钮加**确认弹窗**，文案注明仅清空个人通话记录、队列记录不受影响
- 数据获取路径**零改动**：仍是 `historyManager.historys` → `HistoryProvider` 本地过滤 → `MergeHistory` 合并展示
- 侧滑单条删除维持现状（直接删，不加确认）
- 队列 tab 真实数据、批量删除页、事件面板等**全部顺延**到 SDK v7 发布后的后续 change

## Capabilities

### New Capabilities

- `cdr-filter-menu`: 六选项筛选菜单——个人三口径本地过滤生效，队列三口径占位提示，选中状态在按钮标题回显
- `cdr-delete-flows`: 清空确认弹窗（含"队列不受影响"文案）；侧滑单条删除不加确认维持现状

### Modified Capabilities

（无——`openspec/specs/` 为空，本变更为首个正式 spec）

## Impact

- **代码**：仅 `LinkusDemo/iOS/Modules/Calllogs/CalllogsViewController.m`（两个方法体 + 一个属性）；其余文件零改动
- **SDK 依赖**：零新增（SDK 1.2.1 现有接口即可）
- **兼容性**：数据链路与 224e3ee 基线完全一致，纯交互层变化
