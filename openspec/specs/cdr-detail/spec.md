# cdr-detail — 通话记录详情页

### Requirement: 详情页展示
通话记录行右侧 ⓘ 点击 SHALL push 详情页（纯展示，不额外调用接口）。新路径（有 YLSServerHistory）展示：头部（姓名优先 contact_name、号码、状态未接红字、时间）+ 呼叫信息（类型/通话时长/响铃时长/时间）+ 队列信息（路径、被接听者、处理状态只读——本端处理接口已下线，展示他端处理结果）+ 调试信息（callID/flag/双轨删除 ID）。老路径（record 为 nil）降级展示 compat 字段子集（无队列/调试块）。

#### Scenario: 新路径详情
- **WHEN** 新路径下用户点击记录行 ⓘ
- **THEN** push 详情页，展示呼叫信息；队列记录额外展示队列信息与调试信息块

#### Scenario: 老路径降级
- **WHEN** serverCDREnabled == NO 时点击 ⓘ
- **THEN** 详情页展示号码/状态/时长/时间（compat 字段），无队列与调试块

### Requirement: 回呼操作
详情页底部 SHALL 提供 Call Back 按钮（回呼该记录号码）。队列记录且非本人接听（answeredByNumber ≠ 本机分机）时 SHALL 隐藏按钮；个人记录与本人接听的队列记录显示。

#### Scenario: 回呼
- **WHEN** 按钮可见时用户点击 Call Back
- **THEN** 以记录号码发起呼叫（CallProvider）

#### Scenario: 队列非本人接听隐藏
- **WHEN** 队列记录且接听者非本机分机
- **THEN** 底部操作条隐藏
