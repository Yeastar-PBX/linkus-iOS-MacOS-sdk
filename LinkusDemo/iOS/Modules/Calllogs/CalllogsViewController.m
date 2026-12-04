//
//  CalllogsViewController.m
//  Linkus (iOS)
//
//  Created by 杨桂福 on 2023/3/21.
//

#import "CalllogsViewController.h"
#import "DialpadView.h"
#import "DialpadCallView.h"
#import "HistoryTableViewCell.h"
#import "CallProvider.h"
#import "HistoryProvider.h"
#import "QueueBatchController.h"
#import <linkus_sdk_iOS/YLSServerHistoryManager.h>

static NSInteger const CalllogsPageSize = 15;

@interface CalllogsViewController ()<DialpadViewDelegate, DialpadCallViewDelegate, HistoryTableViewCellDelegate,
                                     UITableViewDataSource, UITableViewDelegate, YLSHistoryManagerDelegate,
                                     YLSServerHistoryManagerDelegate>

@property (nonatomic,strong) UITableView *tableView;

@property (nonatomic,strong) DialpadView *dialpadView;

@property (nonatomic,strong) DialpadCallView *dialpadCallView;

@property (nonatomic,strong) NSMutableArray<MergeHistory *> *historys;

@property (nonatomic,assign) int selectIndex;

// 当前筛选项标题（所有/个人全部/个人未接/队列全部/队列未接/队列来电）
@property (nonatomic,copy) NSString *filterTitle;

// ===== SDK v7 新数据路径（serverCDREnabled == YES 时启用；== NO 走旧路径零改动）=====
// 当前口径对应的 SDK 枚举（默认 All=个人+队列混排，与"个人全部"不同列表）
@property (nonatomic,assign) YLSHistoryCallLogType callLogType;
// 分页游标：page 从 1 起
@property (nonatomic,assign) NSInteger currentPage;
@property (nonatomic,assign) BOOL hasMore;
@property (nonatomic,assign) BOOL loading;
// 加载进行中又来了刷新请求（下拉/事件）时置脏，当前加载完成后补拉一次，避免并发请求交错
@property (nonatomic,assign) BOOL needsReload;
// 当前口径已加载的 compat 模型（合并展示的数据源；翻页追加、刷新全量替换）
@property (nonatomic,strong) NSMutableArray<YLSHistory *> *compatHistorys;
// compat YLSHistory（对象身份）→ 原 YLSServerHistory，删除时反查双轨 ID
@property (nonatomic,strong) NSMapTable<YLSHistory *, YLSServerHistory *> *serverRecordMap;
// 已加载记录的双轨唯一键
@property (nonatomic,strong) NSMutableSet<NSString *> *loadedRecordKeys;
// 触底上拉加载 footer（三态：上拉加载更多/加载中…/没有更多了；仅新路径显示）
@property (nonatomic,strong) UIActivityIndicatorView *footerSpinner;
@property (nonatomic,strong) UILabel *footerLabel;

@end

@implementation CalllogsViewController

- (void)dealloc {
    [[[YLSSDK sharedYLSSDK] historyManager] removeDelegate:self];
    [[YLSServerHistoryManager sharedServerHistoryManager] removeDelegate:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Calls";
    self.view.backgroundColor = [UIColor whiteColor];
    UIBarButtonItem *rightButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"icon_delete_all"] style:UIBarButtonItemStylePlain target:self action:@selector(deleteAction)];
    self.navigationItem.rightBarButtonItem = rightButtonItem;
    
    self.filterTitle = @"所有";
    self.callLogType = YLSHistoryCallLogTypeAll;
    self.hasMore = YES;
    UIBarButtonItem *leftButtonItem = [[UIBarButtonItem alloc] initWithTitle:self.filterTitle style:UIBarButtonItemStylePlain target:self action:@selector(leftAction)];
    self.navigationItem.leftBarButtonItem = leftButtonItem;

    [self requestAccessAudio];
    [self tableViewAlloc];
    [self dialpadViewAlloc];
    [[[YLSSDK sharedYLSSDK] historyManager] addDelegate:self];
    [[YLSServerHistoryManager sharedServerHistoryManager] addDelegate:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        // 新路径：按当前口径标记已读
        [[YLSServerHistoryManager sharedServerHistoryManager] checkMissedCallsForType:self.callLogType];
    } else {
        [[[YLSSDK sharedYLSSDK] historyManager] checkMissedCalls];
    }
}

- (void)requestAccessAudio {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
        AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
        if (granted) {
            NSLog(@"同意麦克风权限");
        } else {
            if (status == AVAuthorizationStatusDenied) {
                NSLog(@"不同意麦克风权限");
            } else if (status == AVAuthorizationStatusNotDetermined) {
                NSLog(@"未授权麦克风权限");
            } else if (status == AVAuthorizationStatusRestricted) {
                NSLog(@"AVAuthorizationStatusRestricted");
            }
        }
    }];
}

- (void)tableViewAlloc {
    UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, self.view.width, self.view.height)
                                                          style:UITableViewStylePlain];
    self.tableView = tableView;
    tableView.dataSource = self;
    tableView.delegate = self;
    tableView.showsVerticalScrollIndicator = NO;
    tableView.delaysContentTouches = NO;
    tableView.backgroundColor = [UIColor colorWithRGB:0xF7F7F7];
    tableView.estimatedRowHeight = 100.f;
    tableView.estimatedSectionFooterHeight = 0;
    tableView.estimatedSectionHeaderHeight = 0;
    tableView.rowHeight = UITableViewAutomaticDimension;
    tableView.separatorColor = [UIColor colorWithRGB:0xF2F2F2];
    tableView.contentInset = UIEdgeInsetsMake(0, 0, 104, 0);
    if (@available(iOS 15.0, *)) {
        tableView.sectionHeaderTopPadding = 0;
    }
    [self.view addSubview:tableView];

    // 下拉刷新：新路径重拉 page 1；老路径重新过滤本地缓存
    UIRefreshControl *refreshControl = [[UIRefreshControl alloc] init];
    [refreshControl addTarget:self action:@selector(refreshAction) forControlEvents:UIControlEventValueChanged];
    tableView.refreshControl = refreshControl;

    // 触底上拉加载 footer
    [self setupLoadMoreFooter];

    [self reloadList];
}

- (void)dialpadViewAlloc {
    DialpadView *dialpadView = [[DialpadView alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, self.view.frame.size.height)];
    self.dialpadView = dialpadView;
    dialpadView.delegate = self;
    [dialpadView presentInView:self.view];
    self.dialpadCallView.hidden = NO;
    [self.view insertSubview:self.dialpadCallView aboveSubview:dialpadView];
    
    DialpadCallView *dialpadCallView = [[DialpadCallView alloc] init];
    self.dialpadCallView = dialpadCallView;
    dialpadCallView.delegate = self;
    [self.view addSubview:dialpadCallView];
    
    [dialpadCallView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.bottom.mas_equalTo(self.view.mas_bottom).offset(-72-TabBarOffset);
        make.centerX.mas_equalTo(self.view.mas_centerX);
        make.height.mas_equalTo(56);
        make.width.mas_equalTo(56);
    }];
}

#pragma mark - UITableViewDataSource
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{
    return self.historys.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath{
    HistoryTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"HistoryTableViewCell"];
    if (!cell) {
        cell = [[HistoryTableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"DailpadHistoryCell"];
        cell.delegate = self;
    }
    MergeHistory *history = self.historys[indexPath.row];
    YLSServerHistory *record = [self.serverRecordMap objectForKey:history.theSameHistory.firstObject];
    cell.serverName = record.name;
    cell.pathType = record.pathType;
    cell.processResult = record.processResult;
    cell.history = history;
    return cell;
}

#pragma mark - UITableViewDelegate
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 64.f;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    MergeHistory *history = self.historys[indexPath.row];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dialWithNum:) object:history.number];
    [self performSelector:@selector(dialWithNum:) withObject:history.number afterDelay:0.2];
}

- (void)dialWithNum:(NSString *)number {
    [CallProvider baseCallByNumber:number];
}

// 触底自动加载下一页（仅新路径；hasMore==NO 或加载中不触发）
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (![YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) { return; }
    if (indexPath.row < self.historys.count - 1) { return; }
    [self loadNextPage];
}

// 用户主动上划拖到底也触发（覆盖"最后一行早已显示、willDisplay 不再回调"的场景；不满一屏时无滚动，交给 willDisplay）
// dragging 或惯性减速中都算上划（甩一下松手的场景）
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (![YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) { return; }
    if (!scrollView.dragging && !scrollView.decelerating) { return; }
    if (!self.hasMore || self.loading) { return; }
    if (scrollView.contentSize.height <= scrollView.bounds.size.height) { return; }
    CGFloat triggerOffset = scrollView.contentSize.height - scrollView.bounds.size.height + 60;
    if (scrollView.contentOffset.y > triggerOffset) {
        [self loadNextPage];
    }
}

-(BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    @weakify(self)
    NSMutableArray<UIContextualAction *> *actions = [NSMutableArray array];
    MergeHistory *history = self.historys[indexPath.row];

    // 队列口径：处理入口（侧滑 + 三态选择）
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled
        && self.callLogType >= YLSHistoryCallLogTypeQueueAll) {
        UIContextualAction *processAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Process" handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
            @strongify(self)
            [self showProcessSheetForHistory:history];
        }];
        processAction.backgroundColor = [UIColor colorWithRGB:0x2E6BE6];
        [actions addObject:processAction];
    }

    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Delete" handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        @strongify(self)
        if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
            // 新路径：合并组内逐条反查双轨 ID（isNewRecord ? cdrNewId : recordId 数字串），整组删除
            NSMutableArray<NSString *> *historyIds = [NSMutableArray array];
            for (YLSHistory *compat in history.theSameHistory) {
                YLSServerHistory *record = [self.serverRecordMap objectForKey:compat];
                if (!record) { continue; }
                if (record.isNewRecord && record.cdrNewId.length > 0) {
                    [historyIds addObject:record.cdrNewId];
                } else {
                    [historyIds addObject:[NSString stringWithFormat:@"%ld", (long)record.recordId]];
                }
            }
            if (historyIds.count == 0) { return; }
            [[YLSServerHistoryManager sharedServerHistoryManager] deleteHistoryIds:historyIds completion:^(int result) {
                [self handleDeleteResult:result];
            }];
        } else {
            [[[YLSSDK sharedYLSSDK] historyManager] historyManagerRemove:history.theSameHistory];
        }
    }];
    deleteAction.backgroundColor = [UIColor colorWithRGB:0xF63B3B];
    [actions addObject:deleteAction];

    UISwipeActionsConfiguration *Configuration = [UISwipeActionsConfiguration configurationWithActions:actions];
    Configuration.performsFirstActionWithFullSwipe = NO;
    return Configuration;
}

// 队列处理三态（unprocessed/processing/processed）
- (void)showProcessSheetForHistory:(MergeHistory *)history {
    YLSServerHistory *record = [self.serverRecordMap objectForKey:history.theSameHistory.firstObject];
    if (!record) { return; }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"队列处理" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    @weakify(self)
    void (^applyProcess)(NSString *) = ^(NSString *value) {
        @strongify(self)
        [[YLSServerHistoryManager sharedServerHistoryManager] processMissCall:record processResult:value completion:^(int result) {
            if (result == 0) {
                [self.view showToastWithText:@"处理状态已更新"];
                // SDK 本地先行更新 + 20155 推送联动刷新（见 serverHistoryQueueMissCallProcess:）
            } else {
                [self.view showToastWithText:@"处理失败"];
            }
        }];
    };
    [sheet addAction:[UIAlertAction actionWithTitle:@"未处理" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { applyProcess(@"unprocessed"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"处理中" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { applyProcess(@"processing"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"已处理" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { applyProcess(@"processed"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - HistoryTableViewCellDelegate
- (void)historyTableViewCell:(HistoryTableViewCell *)tableViewCell showDetail:(MergeHistory *)history {
    NSLog(@"查看CDR详情");
}

#pragma mark - YLSHistoryManagerDelegate
- (void)historyReload:(NSMutableArray<YLSHistory *> *)historys {
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        return; // 新数据路径：旧管理器回调不再驱动列表（新路径事件见 YLSServerHistoryManagerDelegate）
    }
    [self updataHistory:self.selectIndex];
}

- (void)historyMissCallCount:(NSInteger)count {
    NSLog(@"未读数量 %ld",count);
}

#pragma mark - YLSServerHistoryManagerDelegate（新数据路径事件）
- (void)serverHistoryAdd {
    [self reloadList]; // 重拉当前口径 page 1；loading 串行化见 loadFirstPage 的 needsReload
}

- (void)serverHistoryDelete:(nullable NSArray<NSNumber *> *)cdrIDList newList:(nullable NSArray<NSString *> *)newCdrIDList {
    [self reloadList];
}

- (void)serverHistoryDeleteAll {
    [self reloadList];
}

- (void)serverHistoryMissCallCount:(NSInteger)count {
    NSLog(@"新路径未接数量 %ld",count);
    // 未接角标
    // tab 结构为 Nav>Calllogs，badge 挂 nav 的 tabBarItem（tab 读的是它）
    self.navigationController.tabBarItem.badgeValue = count > 0 ? [NSString stringWithFormat:@"%ld", (long)count] : nil;
}

- (void)serverHistoryQueueMissCallProcess:(YLSServerHistory *)history {
    // 20155 联动：队列未接/队列全部口径下刷新（处理状态在两类口径都可见）
    if (self.callLogType == YLSHistoryCallLogTypeQueueMiss || self.callLogType == YLSHistoryCallLogTypeQueueAll) {
        [self reloadList];
    }
}

- (void)historyPermissionChange:(BOOL)hasQueueCallLog viewRange:(NSInteger)viewRange {
    // 权限变化：当前生效的队列口径被收回时回落"所有"（个人口径不受影响，菜单每次弹出实时读矩阵）
    if (self.callLogType >= YLSHistoryCallLogTypeQueueAll && ![self queueTypeAllowed:self.callLogType]) {
        [self applyFilterWithTitle:@"所有" index:0 type:YLSHistoryCallLogTypeAll];
    }
}

- (void)updataHistory:(int)index {
    [HistoryProvider matchHistorySegment:index completion:^(NSMutableArray<MergeHistory *> * _Nonnull historys) {
        self.historys = historys;
        [self.tableView reloadData];
    }];
}

#pragma mark - SDK v7 数据路径（serverCDREnabled == YES 时启用）
// 路由：新链路走 fetchHistoryPage 分页拉取；老链路（p_api_version<16）回落本地全量过滤，零改动
- (void)reloadList {
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        [self loadFirstPage];
    } else {
        [self updataHistory:self.selectIndex];
    }
}

// 首屏/切换口径/刷新：page 1 全量替换
- (void)loadFirstPage {
    if (self.loading) { self.needsReload = YES; return; }
    self.loading = YES;
    self.currentPage = 1;
    YLSHistoryCallLogType type = self.callLogType;
    @weakify(self)
    [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:self.currentPage
                                                                   pageSize:CalllogsPageSize
                                                                 callLogType:type
                                                                  completion:^(NSArray<YLSServerHistory *> * _Nullable lists, BOOL hasMore, int result) {
        @strongify(self)
        self.loading = NO;
        [self.tableView.refreshControl endRefreshing];
        if (result != 0 || !lists) {
            // 拉取失败：保留原列表，仅 toast
            [self.view showToastWithText:@"获取通话记录失败"];
            [self updateFooterState];
            return;
        }
        [self.compatHistorys removeAllObjects];
        [self.serverRecordMap removeAllObjects];
        [self.loadedRecordKeys removeAllObjects];
        [self appendServerRecords:lists];
        self.hasMore = hasMore;
        [self rebuildHistorys];
        [self updateFooterState];
        // 加载期间又来了刷新请求（下拉/事件）：补拉一次
        if (self.needsReload) {
            self.needsReload = NO;
            [self loadFirstPage];
        }
    }];
}

// 触底翻页：追加下一页；失败回退游标待下次触底重试
- (void)loadNextPage {
    if (!self.hasMore || self.loading) { return; }
    self.loading = YES;
    [self updateFooterState];
    self.currentPage += 1;
    YLSHistoryCallLogType type = self.callLogType;
    @weakify(self)
    [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:self.currentPage
                                                                   pageSize:CalllogsPageSize
                                                                 callLogType:type
                                                                  completion:^(NSArray<YLSServerHistory *> * _Nullable lists, BOOL hasMore, int result) {
        @strongify(self)
        self.loading = NO;
        if (result != 0 || !lists) {
            self.currentPage -= 1;
            [self.view showToastWithText:@"获取通话记录失败"];
            [self updateFooterState]; // 失败也要复位 footer，否则停在"加载中…"
            return;
        }
        NSUInteger added = [self appendServerRecords:lists];
        // 整页重复（added==0）= 服务端对越界/过滤页重复返回同一批数据，熔断停止翻页
        self.hasMore = hasMore && (added > 0);
        [self rebuildHistorys];
        [self updateFooterState];
    }];
}

- (void)refreshAction {
    if (![YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        // 老路径：本地缓存过滤，同步完成直接收起
        [self updataHistory:self.selectIndex];
        [self.tableView.refreshControl endRefreshing];
        return;
    }
    if (self.loading) {
        self.needsReload = YES;
        [self.tableView.refreshControl endRefreshing];
        return;
    }
    [self loadFirstPage];
}

// 程序化触发下拉刷新动画
- (void)beginRefreshingFeedback {
    if (self.loading) { return; }
    [self.tableView setContentOffset:CGPointMake(0, -self.tableView.refreshControl.frame.size.height - self.tableView.adjustedContentInset.top) animated:YES];
    [self.tableView.refreshControl beginRefreshing];
}

// 上拉加载 footer（三态：加载中…/没有更多了/上拉加载更多）
- (void)setupLoadMoreFooter {
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.width, 44)];

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.footerSpinner = spinner;
    [footer addSubview:spinner];

    UILabel *label = [[UILabel alloc] init];
    self.footerLabel = label;
    label.textColor = [UIColor colorWithRGB:0x000000 alpha:0.38];
    label.font = [UIFont systemFontOfSize:13];
    label.text = @"上拉加载更多";
    [footer addSubview:label];

    [spinner mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.right.mas_equalTo(footer.mas_centerX).offset(-36);
        make.centerY.mas_equalTo(footer.mas_centerY);
    }];
    [label mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(footer.mas_centerX).offset(-24);
        make.centerY.mas_equalTo(footer.mas_centerY);
    }];

    self.tableView.tableFooterView = footer;
    [self updateFooterState];
}

- (void)updateFooterState {
    if (![YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        self.tableView.tableFooterView = nil; // 老路径无分页
        return;
    }
    if (self.loading) {
        self.footerLabel.text = @"加载中…";
        [self.footerSpinner startAnimating];
    } else if (!self.hasMore) {
        self.footerLabel.text = self.historys.count > 0 ? @"没有更多了" : @"";
        [self.footerSpinner stopAnimating];
    } else {
        self.footerLabel.text = @"上拉加载更多";
        [self.footerSpinner stopAnimating];
    }
}

// compat 转换单点发生：UI 层（cell/合并/侧滑）继续吃旧 YLSHistory，同时按对象身份留反查映射。
// 按双轨唯一键去重：服务端翻页在过滤口径（如 status=2 队列未接）下可能重叠返回同一批记录
// （SDK appendToCache 同策略），append 前过滤，否则列表出现重复行。返回实际新增条数（0=整页重复）
- (NSUInteger)appendServerRecords:(NSArray<YLSServerHistory *> *)records {
    NSString *extNum = [[[YLSSDK sharedYLSSDK] loginManager] ylsUserNumber];
    NSUInteger added = 0;
    for (YLSServerHistory *record in records) {
        // 保留日志：contact_name 一致性问题（服务端匹配不稳定）排查用，问题关闭后可删
        NSLog(@"[CDR] name=%@ number=%@ flag=%@ pathType=%@ searchType=%@ status=%ld", record.name, record.number, record.flag, record.pathType, record.searchType, (long)record.status);
        NSString *key = [self recordKey:record];
        if ([self.loadedRecordKeys containsObject:key]) { continue; }
        YLSHistory *compat = [record compatHistoryWithExtNum:extNum];
        if (!compat) { continue; }
        [self.loadedRecordKeys addObject:key];
        [self.serverRecordMap setObject:record forKey:compat];
        [self.compatHistorys addObject:compat];
        added++;
    }
    return added;
}

// 双轨唯一键（新轨 cdrNewId / 旧轨 recordId，加前缀防两轨互撞）
- (NSString *)recordKey:(YLSServerHistory *)record {
    if (record.isNewRecord && record.cdrNewId.length > 0) {
        return [NSString stringWithFormat:@"new-%@", record.cdrNewId];
    }
    return [NSString stringWithFormat:@"old-%ld", (long)record.recordId];
}

- (void)rebuildHistorys {
    // All 口径 = 个人+队列双通道同页码合并，两通道页深不同步会页间时间倒错（如第2页混入比第1页末尾更新的记录），
    // 追加后按服务端 timestamp 全局降序重排自愈；merge 合并依赖顺序，重排后分组也更准确
    [self.compatHistorys sortUsingComparator:^NSComparisonResult(YLSHistory *a, YLSHistory *b) {
        long ta = [self.serverRecordMap objectForKey:a].timestamp;
        long tb = [self.serverRecordMap objectForKey:b].timestamp;
        if (ta == tb) { return NSOrderedSame; }
        return (ta > tb) ? NSOrderedAscending : NSOrderedDescending;
    }];
    self.historys = [HistoryProvider MergeDataWithData:self.compatHistorys];
    [self.tableView reloadData];
}

- (NSMutableArray<YLSHistory *> *)compatHistorys {
    if (!_compatHistorys) {
        _compatHistorys = [NSMutableArray array];
    }
    return _compatHistorys;
}

// 按指针身份做键（同一记录产生的 compat 实例唯一对应，避免等值冲突）
- (NSMapTable<YLSHistory *, YLSServerHistory *> *)serverRecordMap {
    if (!_serverRecordMap) {
        _serverRecordMap = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
                                                 valueOptions:NSPointerFunctionsStrongMemory];
    }
    return _serverRecordMap;
}

- (NSMutableSet<NSString *> *)loadedRecordKeys {
    if (!_loadedRecordKeys) {
        _loadedRecordKeys = [NSMutableSet set];
    }
    return _loadedRecordKeys;
}

#pragma mark - DialpadViewDelegate
-(void)dialpadView:(DialpadView *)dialpadView searchNumber:(NSString *)number {
    
}

- (void)dialpadViewHidden:(DialpadView *)dialpadView {
    self.dialpadCallView.dialpadShow = NO;
    [self.dialpadCallView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.bottom.mas_equalTo(self.view.mas_bottom).offset(-72-TabBarOffset);
        make.right.mas_equalTo(self.view.mas_right).offset(-15);
        make.height.mas_equalTo(56);
        make.width.mas_equalTo(56);
    }];
}

- (void)dialpadView:(DialpadView *)dialpadView personNumberAdd:(NSString *)number {
    
}

#pragma mark - DialpadCallViewDelegate
- (void)dialpadCallViewShowAction:(DialpadCallView *)dialpadCallView {
    [self.dialpadView presentInView:self.view];
    dialpadCallView.dialpadShow = YES;
    [self.view insertSubview:dialpadCallView aboveSubview:self.dialpadView];
    [self.dialpadCallView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.bottom.mas_equalTo(self.view.mas_bottom).offset(-72-TabBarOffset);
        make.centerX.mas_equalTo(self.view.mas_centerX);
        make.height.mas_equalTo(56);
        make.width.mas_equalTo(56);
    }];
}

- (void)dialpadCallViewCallAction:(DialpadCallView *)dialpadCallView touchAction:(BOOL)longTouch {
    [CallProvider baseCallByNumber:self.dialpadView.number];
}

#pragma mark - 右上角点击事件（个人口径/所有：清空前确认；队列口径：进批量删除页）
- (void)deleteAction {
    // 新路径 + 队列口径：push 批量删除页（复选/全选/两态确认）
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled
        && self.callLogType >= YLSHistoryCallLogTypeQueueAll) {
        QueueBatchController *batchController = [[QueueBatchController alloc] initWithCallLogType:self.callLogType];
        [self.navigationController pushViewController:batchController animated:YES];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空通话记录"
                                                                   message:@"将清空全部个人通话记录，队列通话记录不受影响。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
            [[YLSServerHistoryManager sharedServerHistoryManager] deleteAllHistorysWithCompletion:^(int result) {
                [self handleDeleteResult:result];
            }];
        } else {
            [[[YLSSDK sharedYLSSDK] historyManager] historyManagerRemoveAll];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

// 删除结果统一容错（单条/清空/批量共用）：60001=已被他人删除，服务端可能已部分变更，重拉对齐
- (void)handleDeleteResult:(int)result {
    if (result == 60001) {
        [self.view showToastWithText:@"记录已被删除，正在刷新"];
        [self reloadList];
    } else if (result != 0) {
        // result==0 成功（码表已核对）：依赖 serverHistoryDelete 回调重拉，下拉刷新兜底
        [self.view showToastWithText:@"删除失败"];
    }
}

#pragma mark - 左上角点击事件（筛选菜单：6 选项，新路径映射 YLSHistoryCallLogType）
- (void)leftAction {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"筛选" message:nil preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:@"所有" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self applyFilterWithTitle:@"所有" index:0 type:YLSHistoryCallLogTypeAll];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"个人全部" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self applyFilterWithTitle:@"个人全部" index:0 type:YLSHistoryCallLogTypePersonAll];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"个人未接" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self applyFilterWithTitle:@"个人未接" index:1 type:YLSHistoryCallLogTypePersonMiss];
    }]];
    [self addQueueActionToSheet:sheet title:@"队列全部" type:YLSHistoryCallLogTypeQueueAll];
    [self addQueueActionToSheet:sheet title:@"队列未接" type:YLSHistoryCallLogTypeQueueMiss];
    [self addQueueActionToSheet:sheet title:@"队列来电" type:YLSHistoryCallLogTypeQueueIncoming];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    // iPad 弹出锚点
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

// 应用筛选：老路径用 index 本地过滤，新路径用 type 走 fetchHistoryPage；切换口径重置分页游标
- (void)applyFilterWithTitle:(NSString *)title index:(int)index type:(YLSHistoryCallLogType)type {
    self.selectIndex = index;       // 老路径本地过滤索引（0=全部/1=未接）
    self.callLogType = type;        // 新路径 SDK 口径
    self.filterTitle = title;
    self.currentPage = 0;
    self.hasMore = YES;
    // tableView回滚到顶部，停留在列表中部会看不到顶部的新数据与转圈反馈
    [self.tableView setContentOffset:CGPointMake(0, -self.tableView.adjustedContentInset.top) animated:NO];
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        // 切口径加载中反馈：顶部转圈（completion 统一收起）
        [self beginRefreshingFeedback];
    }
    [self reloadList];
    UIBarButtonItem *leftButtonItem = [[UIBarButtonItem alloc] initWithTitle:title style:UIBarButtonItemStylePlain target:self action:@selector(leftAction)];
    self.navigationItem.leftBarButtonItem = leftButtonItem;
}

// 队列权限矩阵：hasQueueCallLog==NO 全不可用；viewRange 1=仅队列来电 / 2=仅队列未接 / 3=全部
- (BOOL)queueTypeAllowed:(YLSHistoryCallLogType)type {
    YLSServerHistoryManager *manager = [YLSServerHistoryManager sharedServerHistoryManager];
    if (!manager.hasQueueCallLog) { return NO; }
    switch (type) {
        case YLSHistoryCallLogTypeQueueAll:
            return manager.queueViewRange == 3;
        case YLSHistoryCallLogTypeQueueMiss:
            return (manager.queueViewRange == 2 || manager.queueViewRange == 3);
        case YLSHistoryCallLogTypeQueueIncoming:
            return (manager.queueViewRange == 1 || manager.queueViewRange == 3);
        default:
            return NO;
    }
}

- (void)addQueueActionToSheet:(UIAlertController *)sheet title:(NSString *)title type:(YLSHistoryCallLogType)type {
    UIAlertAction *action = [UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *aAction) {
        if (![YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
            // 老 PBX：队列口径不可达，占位提示不切换
            [self.view showToastWithText:@"当前服务器不支持队列通话记录"];
            return;
        }
        if (![self queueTypeAllowed:type]) {
            // 有 CDR 但无队列权限：置灰提示，不切换
            [self.view showToastWithText:@"无权限查看该队列通话记录"];
            return;
        }
        [self applyFilterWithTitle:title index:0 type:type];
    }];
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled && ![self queueTypeAllowed:type]) {
        // 新路径无权限：置灰展示（保持可点击，点击出提示；titleTextColor 为常用 KVC 手法）
        [action setValue:[UIColor grayColor] forKey:@"titleTextColor"];
    }
    [sheet addAction:action];
}

@end
