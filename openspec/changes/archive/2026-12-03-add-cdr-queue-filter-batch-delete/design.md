# CDR 筛选菜单与删除确认 — 技术设计（轻量版）

## Context

SDK v7（CDR 分页/队列接口）未发布，队列口径无数据源。曾按"薄适配层 + MockProvider + respondsToSelector 双跑门控"实现完整六 tab 方案（Provider/QueueBatch/EventPanel 等 13 个新文件），2026-12-02 用户裁定**过重回退**——期望是现有页面上的轻量交互改造，数据全部走现有真实链路。

回退产物已备份至仓库根 `.backup/cdr-mock-impl/`（不在 git 内，可随时删除）；SDK v7 落地后的完整方案见 `docs/cdr-demo-design.md`。

## Goals / Non-Goals

**Goals:**

- 筛选入口可视化：六选项菜单对齐 Linkus 口径，个人三口径真实生效
- 清空加确认，文案澄清"仅个人、队列不受影响"
- 数据链路零改动，改动面收敛在一个文件

**Non-Goals:**

- 队列 tab 数据（等 SDK v7，点选项仅 toast 占位）
- 批量删除页、事件面板、双跑门控、mock 数据层（全部顺延）
- macOS 端

## Decisions

### D1 六选项一次给全，队列项占位而非隐藏

菜单展示全部六口径（含队列三项），点击队列项 toast "Queue call logs require SDK v7"。备选：只放三个能用的——否决，菜单结构 SDK 发布后不用再改，用户也能提前感知完整口径。

### D2 All 与 Personal 同列表，不额外造数据差异

当前 `historys` 仅含个人记录，All（所有=个人+队列归并）与 Personal（个人全部）过滤结果天然相同，二者共用 selectIndex=0。不为了区分而造数据；SDK v7 后 All 自然分化为归并口径。

### D3 复用 selectIndex 过滤语义，最小侵入

菜单项映射到现有 `matchHistorySegment:` 的 0/1 两态；`filterTitle` 属性仅用于按钮标题回显。`historyReload:` 回调沿用 selectIndex，刷新语义不变。

### D4 清空确认文案保留"队列不受影响"句式

虽当前数据源无队列记录，文案仍注明——语义与主工程对齐，且 SDK v7 后该口径真实生效时无需改文案。

## Risks / Trade-offs

- [菜单与真实能力不一致（队列项点了没数据）] → 占位 toast 明示等待 SDK，不是坏按钮
- [ActionSheet 六项在小屏略长] → iPhone 上 ActionSheet 最多容纳合理，可接受；demo 场景无碍
- [mock 方案回退信息丢失] → 完整设计在 docs/cdr-demo-design.md；实现备份在 .backup/cdr-mock-impl/

## Migration Plan

直接生效，无迁移。SDK v7 发布后另起 change 按 docs/cdr-demo-design.md 实施完整方案（可参考 .backup 产物与该文档 §6 主工程锚点）。

## Open Questions

- SDK v7 发布时间与 G1~G4 缺口确认（见 docs/cdr-demo-design.md §3）
- 后续 change 是否复用备份中的适配层代码
