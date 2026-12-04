# cdr-paging — 通话记录下拉刷新与触底分页


### Requirement: 下拉刷新
通话记录列表 SHALL 提供下拉刷新（UIRefreshControl）：新路径下重新拉取当前口径 page 1 并全量替换列表；老路径下重新过滤本地缓存。刷新失败 SHALL 保留原列表并 toast 提示。

#### Scenario: 新路径下拉刷新
- **WHEN** 新路径下用户下拉列表
- **THEN** 以当前口径调用 `fetchHistoryPage:1:...`，成功后全量替换列表并收起刷新控件，分页游标重置

#### Scenario: 老平台下拉刷新
- **WHEN** `serverCDREnabled == NO` 且用户下拉列表
- **THEN** 重新过滤本地缓存并刷新展示（数据来源不变）

#### Scenario: 刷新失败
- **WHEN** 拉取失败（网络错误等）
- **THEN** 保留原列表数据，toast 提示失败，收起刷新控件

### Requirement: 触底分页
新路径下列表滚动到底部且 `hasMore == YES` 且无进行中的加载时 SHALL 自动拉取下一页并追加到列表尾部。hasMore 语义按 SDK completion（单口径=返回条数 < pageSize；All=任一通道满页）。`hasMore == NO` 后不再触发；切换筛选口径 SHALL 重置游标。老路径无分页（全量缓存），触底无动作。

#### Scenario: 加载下一页
- **WHEN** 新路径下列表滚动到底部且 hasMore=YES
- **THEN** 拉取 page+1 并追加到列表尾部，页码游标 +1

#### Scenario: 最后一页后不再加载
- **WHEN** 某次加载后 hasMore=NO 且用户继续滚动到底部
- **THEN** 不再发起分页请求

#### Scenario: 加载中不重复触发
- **WHEN** 一次分页请求进行中列表再次触底
- **THEN** 不发起重复请求

#### Scenario: 切换筛选重置游标
- **WHEN** 用户切换筛选口径
- **THEN** 页码游标与 hasMore 重置，列表从 page 1 重新拉取

### Requirement: 事件回调刷新联动
新路径下 `YLSServerHistoryManagerDelegate` 数据事件（serverHistoryAdd / serverHistoryDelete / serverHistoryDeleteAll）SHALL 触发当前口径重拉 page 1；若回调到达时正在加载，SHALL 置脏标记并在当前加载完成后补拉一次，避免并发请求交错。

#### Scenario: 新记录到达
- **WHEN** serverHistoryAdd 回调到达
- **THEN** 按当前口径重拉 page 1 并替换列表

#### Scenario: 删除事件
- **WHEN** serverHistoryDelete 或 serverHistoryDeleteAll 回调到达
- **THEN** 按当前口径重拉 page 1 并替换列表

#### Scenario: 加载中事件到达
- **WHEN** 数据事件回调到达时分页请求正在进行
- **THEN** 不并发发起请求，当前请求完成后补拉一次
