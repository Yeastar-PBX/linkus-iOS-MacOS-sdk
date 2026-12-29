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
#import "FilterGroupView.h"
#import "CDRDetailViewController.h"
#import <linkus_sdk_iOS/YLSServerHistoryManager.h>

static NSInteger const CalllogsPageSize = 15;

// demo 本地 tab 口径（SDK 已不内置口径枚举——fetchHistoryPage 直传服务端参数 status+searchType，
// 映射见 searchParamsForType:；All=个人+队列双通道并发由本页自行合并）
typedef NS_ENUM(NSInteger, DemoCallLogType) {
    DemoCallLogTypeAll           = 0,
    DemoCallLogTypePersonAll     = 1,
    DemoCallLogTypePersonMiss    = 2,
    DemoCallLogTypeQueueAll      = 3,
    DemoCallLogTypeQueueMiss     = 4,
    DemoCallLogTypeQueueIncoming = 5,
};

@interface CalllogsViewController ()<DialpadViewDelegate, DialpadCallViewDelegate, HistoryTableViewCellDelegate,
                                     UITableViewDataSource, UITableViewDelegate, YLSHistoryManagerDelegate,
                                     YLSServerHistoryManagerDelegate, FilterGroupViewDelegate>

@property (nonatomic,strong) UITableView *tableView;

@property (nonatomic,strong) DialpadView *dialpadView;

@property (nonatomic,strong) DialpadCallView *dialpadCallView;

@property (nonatomic,strong) NSMutableArray<MergeHistory *> *historys;

@property (nonatomic,assign) int selectIndex;

// 当前筛选项标题（所有/个人全部/个人未接/队列全部/队列未接/队列来电）
@property (nonatomic,copy) NSString *filterTitle;

// ===== 新链路数据路径（serverCDREnabled == YES 时启用；== NO 走旧路径零改动）=====
// 当前 tab 口径（demo 本地枚举；默认 All=个人+队列混排，与"个人全部"不同列表）
@property (nonatomic,assign) DemoCallLogType callLogType;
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
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Calls";
    self.view.backgroundColor = [UIColor whiteColor];
    UIBarButtonItem *rightButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"icon_delete_all"] style:UIBarButtonItemStylePlain target:self action:@selector(deleteAction)];
    self.navigationItem.rightBarButtonItem = rightButtonItem;
    
    self.filterTitle = @"所有";
    self.callLogType = DemoCallLogTypeAll;
    self.hasMore = YES;
    UIBarButtonItem *leftButtonItem = [[UIBarButtonItem alloc] initWithTitle:self.filterTitle style:UIBarButtonItemStylePlain target:self action:@selector(leftAction)];
    self.navigationItem.leftBarButtonItem = leftButtonItem;

    [self requestAccessAudio];
    [self tableViewAlloc];
    [self dialpadViewAlloc];
    [[[YLSSDK sharedYLSSDK] historyManager] addDelegate:self];
    [[YLSServerHistoryManager sharedServerHistoryManager] addDelegate:self];
    // 播种未读（合计口径 personal + queue）：viewDidLoad 时 view 未挂 window → 非在场分支，
    // 走 updateMissBadge 即纯赋值（合计公式单一来源，防播种与回调漂移）
    YLSServerHistoryManager *serverManager = [YLSServerHistoryManager sharedServerHistoryManager];
    NSLog(@"[CDRIOS] 播种未读 seed=%ld（personal=%ld queue=%ld）",
          (long)(serverManager.personalMissCallCount + serverManager.queueMissCallCount),
          (long)serverManager.personalMissCallCount, (long)serverManager.queueMissCallCount);
    [self updateMissBadge];
    // 回前台兜底（对齐主工程 applicationEnterForeground）：后台期间不 mark，回前台仍在页面则补清
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidBecomeActive)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

- (void)appDidBecomeActive {
    if ([self isPresenceVisible] && self.navigationController.tabBarItem.badgeValue != nil) {
        NSLog(@"[CDRIOS] 回前台补清：在场且有未读 → checkMissedCalls");
        [[YLSServerHistoryManager sharedServerHistoryManager] checkMissedCalls];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        // 新路径：按当前口径标记已读
        NSLog(@"[CDRIOS] viewWillAppear markRead checkMissedCalls");
        [[YLSServerHistoryManager sharedServerHistoryManager] checkMissedCalls];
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

    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Delete" handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        @strongify(self)
        if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
            // 新路径：合并组内逐条单删（SDK 已无多选批量入口；组通常 1-3 条）
            NSMutableArray<YLSServerHistory *> *records = [NSMutableArray array];
            for (YLSHistory *compat in history.theSameHistory) {
                YLSServerHistory *record = [self.serverRecordMap objectForKey:compat];
                if (record) { [records addObject:record]; }
            }
            if (records.count == 0) { return; }
            [self showHUD];
            [self deleteRecords:records];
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

#pragma mark - HistoryTableViewCellDelegate
- (void)historyTableViewCell:(HistoryTableViewCell *)tableViewCell showDetail:(MergeHistory *)history {
    // 详情页：新路径反查服务端记录（队列/调试块），老路径 record=nil 走降级展示
    YLSServerHistory *record = [self.serverRecordMap objectForKey:history.theSameHistory.firstObject];
    CDRDetailViewController *detailVC = [[CDRDetailViewController alloc] initWithHistory:history serverRecord:record];
    [self.navigationController pushViewController:detailVC animated:YES];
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
    NSLog(@"[CDRIOS] eventid:1002|21001 serverHistoryAdd → reload（1002 就绪 / 21001 新 CDR）");
    [self reloadList]; // 重拉当前口径 page 1；loading 串行化见 loadFirstPage 的 needsReload
}

- (void)serverHistoryDelete:(nullable NSArray<NSNumber *> *)cdrIDList newList:(nullable NSArray<NSString *> *)newCdrIDList {
    NSLog(@"[CDRIOS] eventid:20050 serverHistoryDelete → reload（多端删除同步，cdrIDList=%ld new=%ld）",
          (long)cdrIDList.count, (long)newCdrIDList.count);
    [self reloadList];
}

- (void)serverHistoryDeleteAll {
    NSLog(@"[CDRIOS] eventid:20161 serverHistoryDeleteAll → reload（全删同步或本端全删成功）");
    [self reloadList];
}

- (void)serverHistoryMissCallCount:(NSInteger)count {
    NSLog(@"[CDRIOS] eventid:1002|20067|20157 serverHistoryMissCallCount count=%ld（或本端 checkMissedCalls 清零）",(long)count);
    [self updateMissBadge];
}

- (void)serverHistoryQueueMissCallCount:(NSInteger)count {
    NSLog(@"[CDRIOS] eventid:1002|20067|20157 serverHistoryQueueMissCallCount count=%ld（与 personal 回调同源同时触发）",(long)count);
    [self updateMissBadge];
}

// 未接角标（合计口径 personal + queue）：两口径回调同源同时触发，读属性重算幂等
- (void)updateMissBadge {
    YLSServerHistoryManager *manager = [YLSServerHistoryManager sharedServerHistoryManager];
    NSInteger total = manager.personalMissCallCount + manager.queueMissCallCount;
    // 在场即已读（对齐主工程 RootCallsViewController.serverHistoryMissCallCount:）：
    // 列表页在场时新未读不点亮角标，立即上报已读；SDK 回调 0 幂等清角标，无循环（0 不再触发 mark）
    if (total > 0 && [self isPresenceVisible]) {
        NSLog(@"[CDRIOS] 在场即已读：本地清角标 + checkMissedCalls（total=%ld）", (long)total);
        self.navigationController.tabBarItem.badgeValue = nil;
        [manager checkMissedCalls];
        return;
    }
    // tab 结构为 Nav>Calllogs，badge 挂 nav 的 tabBarItem（tab 读的是它）
    self.navigationController.tabBarItem.badgeValue = total > 0 ? [NSString stringWithFormat:@"%ld", (long)total] : nil;
}

// 在场判定（对齐主工程 TopestViewController isKindOfClass 语义）：
// 列表为导航栈顶（未 push 详情页）且 view 已挂 window（tab 正展示）
- (BOOL)isPresenceVisible {
    return self.view.window != nil && self.navigationController.topViewController == self;
}


- (void)updataHistory:(int)index {
    [HistoryProvider matchHistorySegment:index completion:^(NSMutableArray<MergeHistory *> * _Nonnull historys) {
        self.historys = historys;
        [self.tableView reloadData];
    }];
}

#pragma mark - 新链路数据路径（serverCDREnabled == YES 时启用）
// 路由：新链路走 fetchHistoryPage 分页拉取；老链路（p_api_version<16）回落本地全量过滤，零改动
- (void)reloadList {
    NSLog(@"[CDRIOS] reload 口径=%@（进页/切口径/推送事件触发）", self.filterTitle);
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
    @weakify(self)
    void (^apply)(NSArray<YLSServerHistory *> *merged, BOOL hasMore, int result) = ^(NSArray<YLSServerHistory *> *merged, BOOL hasMore, int result) {
        @strongify(self)
        NSLog(@"[CDRIOS] 首页完成 条数=%ld hasMore=%d result=%d", (long)(merged ? merged.count : -1), hasMore, result);
        self.loading = NO;
        [self.tableView.refreshControl endRefreshing];
        if (result != 0 || !merged) {
            // 拉取失败：保留原列表，仅 toast
            [self.view showToastWithText:@"获取通话记录失败"];
            [self updateFooterState];
            return;
        }
        [self.compatHistorys removeAllObjects];
        [self.serverRecordMap removeAllObjects];
        [self.loadedRecordKeys removeAllObjects];
        [self appendServerRecords:merged];
        self.hasMore = hasMore;
        [self rebuildHistorys];
        [self updateFooterState];
        // 加载期间又来了刷新请求（下拉/事件）：补拉一次
        if (self.needsReload) {
            self.needsReload = NO;
            [self loadFirstPage];
        }
    };
    if (self.callLogType == DemoCallLogTypeAll) {
        [self fetchMergedPage:self.currentPage completion:apply];   // All：双通道并发 + 按时间合并（demo 自持）
    } else {
        NSString *searchType = nil; NSInteger status = 0;
        [self searchParamsForType:self.callLogType searchType:&searchType status:&status];
        [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:self.currentPage
                                                                      pageSize:CalllogsPageSize
                                                                    searchType:searchType
                                                                        status:status
                                                                    completion:apply];
    }
}

// All 口径：personal+queue 各拉一页并发，按 timestamp 降序合并；hasMore = 任一通道返回满页；失败以首个错误计
- (void)fetchMergedPage:(NSInteger)page completion:(void (^)(NSArray<YLSServerHistory *> *merged, BOOL hasMore, int result))completion {
    __block NSArray<YLSServerHistory *> *personList = nil;
    __block NSArray<YLSServerHistory *> *queueList = nil;
    __block BOOL personFull = NO, queueFull = NO;
    __block int firstError = 0;
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_enter(group);
    [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:page pageSize:CalllogsPageSize searchType:YLSServerCDRSearchTypePersonal status:YLSServerCDRStatusAll completion:^(NSArray<YLSServerHistory *> *l, BOOL more, int r) {
        if (r == 0 && l) { personList = l; personFull = (l.count >= CalllogsPageSize); } else { firstError = r; }
        dispatch_group_leave(group);
    }];
    if ([YLSServerHistoryManager sharedServerHistoryManager].hasQueueCallLog) {
        dispatch_group_enter(group);
        [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:page pageSize:CalllogsPageSize searchType:YLSServerCDRSearchTypeQueue status:YLSServerCDRStatusAll completion:^(NSArray<YLSServerHistory *> *l, BOOL more, int r) {
            if (r == 0 && l) { queueList = l; queueFull = (l.count >= CalllogsPageSize); }
            dispatch_group_leave(group);
        }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (!personList && !queueList) { completion(nil, NO, firstError); return; }
        NSMutableArray *merged = [NSMutableArray array];
        if (personList) [merged addObjectsFromArray:personList];
        if (queueList)  [merged addObjectsFromArray:queueList];
        [merged sortUsingComparator:^NSComparisonResult(YLSServerHistory *a, YLSServerHistory *b) {
            if (a.timestamp == b.timestamp) return NSOrderedSame;
            return (a.timestamp > b.timestamp) ? NSOrderedAscending : NSOrderedDescending;
        }];
        completion(merged, (personFull || queueFull), 0);
    });
}

// tab 口径 → 服务端参数映射（status：0 全部/1 呼入/2 未接/3 呼出；searchType：personal/queue）
- (void)searchParamsForType:(DemoCallLogType)type searchType:(NSString **)searchType status:(NSInteger *)status {
    switch (type) {
        case DemoCallLogTypePersonAll:     *searchType = YLSServerCDRSearchTypePersonal; *status = YLSServerCDRStatusAll; break;
        case DemoCallLogTypePersonMiss:    *searchType = YLSServerCDRSearchTypePersonal; *status = YLSServerCDRStatusMiss; break;
        case DemoCallLogTypeQueueAll:      *searchType = YLSServerCDRSearchTypeQueue;    *status = YLSServerCDRStatusAll; break;
        case DemoCallLogTypeQueueMiss:     *searchType = YLSServerCDRSearchTypeQueue;    *status = YLSServerCDRStatusMiss; break;
        case DemoCallLogTypeQueueIncoming: *searchType = YLSServerCDRSearchTypeQueue;    *status = YLSServerCDRStatusIncoming; break;
        case DemoCallLogTypeAll:
        default: *searchType = YLSServerCDRSearchTypePersonal; *status = YLSServerCDRStatusAll; break; // All 走 fetchMergedPage，不会进这里
    }
}

// 触底翻页：追加下一页；失败回退游标待下次触底重试
- (void)loadNextPage {
    if (!self.hasMore || self.loading) { return; }
    self.loading = YES;
    [self updateFooterState];
    self.currentPage += 1;
    @weakify(self)
    void (^apply)(NSArray<YLSServerHistory *> *, BOOL, int) = ^(NSArray<YLSServerHistory *> *lists, BOOL hasMore, int result) {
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
    };
    if (self.callLogType == DemoCallLogTypeAll) {
        [self fetchMergedPage:self.currentPage completion:apply];
    } else {
        NSString *searchType = nil; NSInteger status = 0;
        [self searchParamsForType:self.callLogType searchType:&searchType status:&status];
        [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:self.currentPage
                                                                      pageSize:CalllogsPageSize
                                                                    searchType:searchType
                                                                        status:status
                                                                    completion:apply];
    }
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
        YLSHistory *compat = [self compatHistoryFromRecord:record extNum:extNum];
        if (!compat) { continue; }
        [self.loadedRecordKeys addObject:key];
        [self.serverRecordMap setObject:record forKey:compat];
        [self.compatHistorys addObject:compat];
        added++;
    }
    return added;
}

// YLSServerHistory → 旧 YLSHistory 展示模型转换（demo 自持：SDK 已移除内置兼容层，
// 展示管线仍吃旧模型的转换责任归集成方——整套迁移范式的一部分）
- (YLSHistory *)compatHistoryFromRecord:(YLSServerHistory *)record extNum:(NSString *)extNum {
    if (!record) { return nil; }
    YLSHistory *history = [[YLSHistory alloc] init];
    // 双轨 ID 归一：Timeline 记录用新轨 ID，旧记录用旧轨 ID
    if (record.isNewRecord) {
        history.historyId = record.cdrNewId;
    } else {
        history.historyId = [NSString stringWithFormat:@"%ld", (long)record.cdrId];
    }
    history.callerName = record.name;
    history.number = record.number;
    // src/dst 按 status 推导：呼出本机为主叫，呼入/未接对端为主叫
    if (extNum == nil) { extNum = @""; }
    if (record.status == YLSServerHistoryStateCallOut) {
        history.sourceNumber = extNum;
        history.destinationNumber = record.number ?: @"";
        history.calltype = @"callout";
        history.state = HistoryStateCallOut;
    } else if (record.status == YLSServerHistoryStateMissed) {
        history.sourceNumber = record.number ?: @"";
        history.destinationNumber = extNum;
        history.calltype = @"noanswer";
        history.state = HistoryStateMissed;
    } else {
        history.sourceNumber = record.number ?: @"";
        history.destinationNumber = extNum;
        history.calltype = @"answer";
        history.state = HistoryStateAnswer;
    }
    history.duration = [NSString stringWithFormat:@"%ld", (long)record.talkDuration];
    history.timeGMT = [NSString stringWithFormat:@"%ld", (long)record.timestamp];
    // 个人记录：未接即未读
    history.read = (record.status == YLSServerHistoryStateMissed) ? @"no" : @"yes";
    history.linkid = record.uniqueid;
    history.locate = NO;
    return history;
}

// 双轨唯一键（新轨 cdrNewId / 旧轨 cdrId，加前缀防两轨互撞）
- (NSString *)recordKey:(YLSServerHistory *)record {
    if (record.isNewRecord && record.cdrNewId.length > 0) {
        return [NSString stringWithFormat:@"new-%@", record.cdrNewId];
    }
    return [NSString stringWithFormat:@"old-%ld", (long)record.cdrId];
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

#pragma mark - 右上角点击事件（清空前确认；deleteallpersonal 仅清个人记录）
- (void)deleteAction {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空通话记录"
                                                                   message:@"将清空全部个人通话记录，队列通话记录不受影响。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if ([YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
            [self showHUD];
            [[YLSServerHistoryManager sharedServerHistoryManager] deleteAllHistorysWithCompletion:^(int result) {
                [self hideHUD];
                [self handleDeleteResult:result deleted:nil];
            }];
        } else {
            [[[YLSSDK sharedYLSSDK] historyManager] historyManagerRemoveAll];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

// 删除结果统一容错（单条/清空/批量共用）：60001=已被他人删除，服务端可能已部分变更，重拉对齐
// 合并组删除：组内逐条单删（批量入口已随范围收敛移除；客户有需求再基于 batchdeletepersonal 恢复）
- (void)deleteRecords:(NSArray<YLSServerHistory *> *)records {
    dispatch_group_t group = dispatch_group_create();
    __block int firstError = 0;
    for (YLSServerHistory *record in records) {
        dispatch_group_enter(group);
        [[YLSServerHistoryManager sharedServerHistoryManager] deleteHistory:record completion:^(int result) {
            if (result != 0 && firstError == 0) { firstError = result; }
            dispatch_group_leave(group);
        }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        [self hideHUD];
        [self handleDeleteResult:firstError deleted:(firstError == 0 ? records : @[])];
    });
}

- (void)handleDeleteResult:(int)result deleted:(NSArray<YLSServerHistory *> *)deleted {
    if (result == 60001) {
        [self.view showToastWithText:@"记录已被删除，正在刷新"];
        [self reloadList];
    } else if (result != 0) {
        [self.view showToastWithText:@"删除失败"];
    } else {
        // result==0 成功：本地同步移除（与 macOS demo 一致，不依赖 20050 echo 往返；
        // echo 到达后 serverHistoryDelete 回调重拉，幂等兜底）
        [self removeServerRecordsLocally:deleted];
    }
}

// 本端删除成功的本地移除（SDK 的 deleteHistory 成功已同步清理自身缓存，此处保持列表一致）
- (void)removeServerRecordsLocally:(NSArray<YLSServerHistory *> *)records {
    if (records.count == 0) { return; }
    // serverRecordMap 为 compat→record 单向映射，反查需枚举
    NSMutableArray<YLSHistory *> *compatToRemove = [NSMutableArray array];
    NSEnumerator<YLSHistory *> *keyEnum = self.serverRecordMap.keyEnumerator;
    YLSHistory *compat = nil;
    while ((compat = [keyEnum nextObject])) {
        if ([records containsObject:[self.serverRecordMap objectForKey:compat]]) {
            [compatToRemove addObject:compat];
        }
    }
    for (YLSServerHistory *record in records) {
        [self.loadedRecordKeys removeObject:[self recordKey:record]];
    }
    [self.compatHistorys removeObjectsInArray:compatToRemove];
    for (YLSHistory *compat in compatToRemove) {
        [self.serverRecordMap removeObjectForKey:compat];
    }
    [self rebuildHistorys];
    [self updateFooterState];
    NSLog(@"[CDRIOS] 本端删除成功，本地移除 %ld 条", (long)compatToRemove.count);
}

#pragma mark - 左上角点击事件（筛选弹层：底部弹出，选项按权限动态生成）
- (void)leftAction {
    NSArray<NSNumber *> *types = [self filterTypes];
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSNumber *type in types) {
        [titles addObject:[self titleForCallLogType:type.integerValue]];
    }

    FilterGroupView *filterView = [[FilterGroupView alloc] initWithFrame:CGRectMake(0, 0, self.view.width, 56 * titles.count + 16 + TabBarOffset)];
    filterView.titles = titles;
    filterView.selectedIndex = [types indexOfObject:@(self.callLogType)];
    filterView.delegate = self;
    [filterView presentInView:nil]; // nil=挂 keyWindow，避免被 TabBar 遮挡（同主工程）
}

#pragma mark - FilterGroupViewDelegate
- (void)filterGroupView:(FilterGroupView *)view didSelectIndex:(NSInteger)index {
    NSArray<NSNumber *> *types = [self filterTypes];
    if (index >= (NSInteger)types.count) { return; }
    DemoCallLogType type = types[index].integerValue;
    // 老路径本地过滤索引：仅个人未接为 1，其余 0
    int idx = (type == DemoCallLogTypePersonMiss) ? 1 : 0;
    [self applyFilterWithTitle:[self titleForCallLogType:type] index:idx type:type];
}

// 选项固定：新路径六项（无权限的队列项点了即空列表，由用户自行切换）；老路径 2 项（无队列数据源，显示队列项会切出错误状态）
- (NSArray<NSNumber *> *)filterTypes {
    if (![YLSServerHistoryManager sharedServerHistoryManager].serverCDREnabled) {
        return @[@(DemoCallLogTypePersonAll), @(DemoCallLogTypePersonMiss)];
    }
    return @[@(DemoCallLogTypeAll),
             @(DemoCallLogTypePersonAll),
             @(DemoCallLogTypePersonMiss),
             @(DemoCallLogTypeQueueAll),
             @(DemoCallLogTypeQueueMiss),
             @(DemoCallLogTypeQueueIncoming)];
}

- (NSString *)titleForCallLogType:(DemoCallLogType)type {
    switch (type) {
        case DemoCallLogTypeAll:           return @"所有";
        case DemoCallLogTypePersonAll:     return @"个人全部";
        case DemoCallLogTypePersonMiss:    return @"个人未接";
        case DemoCallLogTypeQueueAll:      return @"队列全部";
        case DemoCallLogTypeQueueMiss:     return @"队列未接";
        case DemoCallLogTypeQueueIncoming: return @"队列来电";
    }
}

// 应用筛选：老路径用 index 本地过滤，新路径用 type 走 fetchHistoryPage；切换口径重置分页游标
- (void)applyFilterWithTitle:(NSString *)title index:(int)index type:(DemoCallLogType)type {
    self.selectIndex = index;       // 老路径本地过滤索引（0=全部/1=未接）
    self.callLogType = type;        // 新路径 SDK 口径
    self.filterTitle = title;
    // 队列口径隐藏右上角删除（批量删除入口已随 SDK 移除；清空仅个人，队列口径下语义不成立）
    self.navigationItem.rightBarButtonItem.hidden = (type >= DemoCallLogTypeQueueAll);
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

@end
