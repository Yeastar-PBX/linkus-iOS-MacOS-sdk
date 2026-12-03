# 任务拆分 — CDR 筛选菜单与删除确认（轻量版）

> 2026-12-02 方向修正：原 mock 双跑方案任务组已随回退作废（实现备份 `.backup/cdr-mock-impl/`）。

## 1. 轻量交互改造（已完成）

- [x] 1.1 左上角改为六选项筛选菜单：All/Personal/Missed 走现有本地过滤（All 与 Personal 同列表），队列三项 toast 占位，按钮标题回显
- [x] 1.2 右上角清空加确认弹窗（文案注明仅清个人、队列记录不受影响），确认后走现有 historyManagerRemoveAll
- [x] 1.3 侧滑单条删除维持基线行为（验证未受影响）
- [x] 1.4 真机构建验证通过（BUILD SUCCEEDED）

## 2. 真机点验（2026-12-03 用户验证通过：六选项菜单、删除确认弹窗）

- [x] 2.1 筛选菜单：三个个人口径切换正确、按钮标题回显、队列三项 toast 且不切换
- [x] 2.2 清空确认：确认后清空、取消不动；真实数据下验证
- [x] 2.3 回归：新记录到达后列表按当前筛选刷新；侧滑删除正常

## 3. 后续登记（非本 change 任务）

SDK v7 接口已在本地构建中就绪（YLSServerHistoryManager 全套），数据接入将在归档本 change 后另起 change 实施（蓝本：docs/cdr-demo-design.md，参考实现：.backup/cdr-mock-impl/）。
