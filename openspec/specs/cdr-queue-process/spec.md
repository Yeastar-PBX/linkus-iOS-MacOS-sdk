# cdr-queue-process — 队列未接处理


### Requirement: 队列未接处理
新路径下队列口径（队列全部/队列未接）的记录 SHALL 提供处理入口（侧滑 "Process" 动作），弹出三态选择（未处理 unprocessed / 处理中 processing / 已处理 processed，对齐主工程 QueueDealTableView），确认后调用 SDK `processMissCall:processResult:completion:`。处理成功 SHALL 有 toast 反馈；`serverHistoryQueueMissCallProcess:`（20155 联动）在队列未接/队列全部口径下触发列表重拉。记录的当前处理状态 SHALL 在行类型文案处显示（未处理/处理中/已处理；无状态显示默认文案）。老路径无此入口。

#### Scenario: 处理入口
- **WHEN** 新路径下当前口径为队列口径，用户侧滑某条记录
- **THEN** 出现 Process 与 Delete 两个动作；非队列口径仅 Delete（基线行为）

#### Scenario: 三态选择与提交
- **WHEN** 用户点击 Process 并选择一个处理状态
- **THEN** 调用 `processMissCall:processResult:` 提交该状态；成功 toast"处理状态已更新"，失败 toast"处理失败"

#### Scenario: 处理状态显示与联动刷新
- **WHEN** 记录有处理状态（本端处理或他端 20155 推送）
- **THEN** 该行类型文案显示 未处理/处理中/已处理；队列未接/队列全部口径下 20155 回调触发列表重拉使状态可见

#### Scenario: 老路径不受影响
- **WHEN** serverCDREnabled == NO
- **THEN** 侧滑仅 Delete，类型文案为默认"Extension"（基线行为）
