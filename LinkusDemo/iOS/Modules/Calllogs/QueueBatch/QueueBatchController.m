//
//  QueueBatchController.m
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/3.
//

#import "QueueBatchController.h"
#import "QueueBatchCell.h"

static NSString *const QueueBatchCellIdentifier = @"QueueBatchCell";
static NSInteger const QueueBatchPageSize = 20;

@interface QueueBatchController () <UITableViewDataSource, UITableViewDelegate, QueueBatchCellDelegate, YLSServerHistoryManagerDelegate>

@property (nonatomic, assign) YLSHistoryCallLogType callLogType;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIButton *deleteButton;

// 独立分页数据（不共享列表页游标与缓存）
@property (nonatomic, strong) NSMutableArray<YLSServerHistory *> *records;
@property (nonatomic, assign) NSInteger currentPage;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;

// 勾选集合（双轨删除 ID 字符串）
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedKeys;

@end

@implementation QueueBatchController

- (instancetype)initWithCallLogType:(YLSHistoryCallLogType)callLogType {
    self = [super init];
    if (self) {
        _callLogType = callLogType;
        _records = [NSMutableArray array];
        _selectedKeys = [NSMutableSet set];
        _currentPage = 0;
        _hasMore = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor whiteColor];
    self.navigationItem.title = @"Queue Call Logs";
    self.edgesForExtendedLayout = UIRectEdgeNone;

    // 右上全选/取消全选（跳过禁选行）
    UIBarButtonItem *selectAllItem = [[UIBarButtonItem alloc] initWithTitle:@"Select All" style:UIBarButtonItemStylePlain target:self action:@selector(selectAllAction)];
    self.navigationItem.rightBarButtonItem = selectAllItem;

    [self setupTableView];
    [self setupDeleteBar];
    [self fetchPage:1];

    // 他端删除/清空/新记录到达时批量页同步刷新
    [[YLSServerHistoryManager sharedServerHistoryManager] addDelegate:self];
}

- (void)dealloc {
    [[YLSServerHistoryManager sharedServerHistoryManager] removeDelegate:self];
}

- (void)setupTableView {
    UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, self.view.width, self.view.height - 64) style:UITableViewStylePlain];
    self.tableView = tableView;
    tableView.dataSource = self;
    tableView.delegate = self;
    tableView.showsVerticalScrollIndicator = NO;
    tableView.backgroundColor = [UIColor colorWithRGB:0xF7F7F7];
    tableView.separatorColor = [UIColor colorWithRGB:0xF2F2F2];
    if (@available(iOS 15.0, *)) {
        tableView.sectionHeaderTopPadding = 0;
    }
    [self.view addSubview:tableView];

    // 下拉刷新：重拉第一页
    UIRefreshControl *refreshControl = [[UIRefreshControl alloc] init];
    [refreshControl addTarget:self action:@selector(refreshAction) forControlEvents:UIControlEventValueChanged];
    tableView.refreshControl = refreshControl;
}

- (void)setupDeleteBar {
    UIView *bar = [[UIView alloc] init];
    bar.backgroundColor = [UIColor whiteColor];
    [self.view addSubview:bar];
    [bar mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.right.and.bottom.mas_equalTo(self.view);
        make.height.mas_equalTo(64);
    }];

    UIButton *deleteButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.deleteButton = deleteButton;
    deleteButton.layer.cornerRadius = 8;
    deleteButton.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [deleteButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [deleteButton addTarget:self action:@selector(deleteAction) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:deleteButton];
    [deleteButton mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(bar.mas_left).offset(15);
        make.right.mas_equalTo(bar.mas_right).offset(-15);
        make.centerY.mas_equalTo(bar.mas_centerY);
        make.height.mas_equalTo(44);
    }];
    [self updateDeleteButton];
}

#pragma mark - 数据

- (void)fetchPage:(NSInteger)page {
    if (self.loading) { return; }
    self.loading = YES;
    @weakify(self)
    [[YLSServerHistoryManager sharedServerHistoryManager] fetchHistoryPage:page
                                                                   pageSize:QueueBatchPageSize
                                                                 callLogType:self.callLogType
                                                                  completion:^(NSArray<YLSServerHistory *> * _Nullable lists, BOOL hasMore, int result) {
        @strongify(self)
        if (!self) { return; }
        self.loading = NO;
        [self.tableView.refreshControl endRefreshing];
        if (result != 0 || !lists) {
            // 拉取失败：列表不动
            [self.view showToastWithText:@"获取通话记录失败"];
            return;
        }
        if (page == 1) {
            [self.records removeAllObjects];
            [self.selectedKeys removeAllObjects];
        }
        [self.records addObjectsFromArray:lists];
        self.currentPage = page;
        self.hasMore = hasMore;
        [self.tableView reloadData];
        [self updateDeleteButton];
        [self updateSelectAllButton];
    }];
}

- (void)refreshAction {
    if (self.loading) {
        // 翻页进行中：丢弃本次刷新并收起控件，否则转圈永不结束
        [self.tableView.refreshControl endRefreshing];
        return;
    }
    [self fetchPage:1];
}

- (void)loadMoreIfNeeded {
    if (!self.hasMore || self.loading) { return; }
    [self fetchPage:self.currentPage + 1];
}

// 双轨删除 ID：新轨 cdrNewId / 旧轨 recordId 数字串
- (NSString *)deleteIdForRecord:(YLSServerHistory *)record {
    if (record.isNewRecord && record.cdrNewId.length > 0) {
        return record.cdrNewId;
    }
    return [NSString stringWithFormat:@"%ld", (long)record.recordId];
}

#pragma mark - 勾选

- (void)queueBatchCellDidTapCheckbox:(QueueBatchCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || indexPath.row >= self.records.count) { return; }
    YLSServerHistory *record = self.records[indexPath.row];
    if (!record.canDel) { return; } // 禁选行兜底

    NSString *key = [self deleteIdForRecord:record];
    if ([self.selectedKeys containsObject:key]) {
        [self.selectedKeys removeObject:key];
    } else {
        [self.selectedKeys addObject:key];
    }
    [cell setChecked:[self.selectedKeys containsObject:key]];
    [self updateDeleteButton];
    [self updateSelectAllButton];
}

// 选中的记录对象（按双轨 ID 匹配）
- (NSArray<YLSServerHistory *> *)selectedRecords {
    NSMutableArray<YLSServerHistory *> *selected = [NSMutableArray array];
    for (YLSServerHistory *record in self.records) {
        if ([self.selectedKeys containsObject:[self deleteIdForRecord:record]]) {
            [selected addObject:record];
        }
    }
    return selected;
}

// 全部可选行是否都已选中（全选 ↔ 取消全选切换依据）
- (BOOL)allSelectableSelected {
    for (YLSServerHistory *record in self.records) {
        if (record.canDel && ![self.selectedKeys containsObject:[self deleteIdForRecord:record]]) {
            return NO;
        }
    }
    return YES;
}

#pragma mark - 头部按钮

// 全选跳过禁选行；已全选则取消全部（Select All ↔ Deselect All）
- (void)selectAllAction {
    if ([self allSelectableSelected]) {
        [self.selectedKeys removeAllObjects];
    } else {
        for (YLSServerHistory *record in self.records) {
            if (record.canDel) {
                [self.selectedKeys addObject:[self deleteIdForRecord:record]];
            }
        }
    }
    [self.tableView reloadData];
    [self updateDeleteButton];
    [self updateSelectAllButton];
}

- (void)updateSelectAllButton {
    self.navigationItem.rightBarButtonItem.title = [self allSelectableSelected] ? @"Deselect All" : @"Select All";
}

// 未选禁用；选中显示 Delete: n
- (void)updateDeleteButton {
    NSUInteger count = self.selectedKeys.count;
    BOOL enabled = count > 0;
    [self.deleteButton setTitle:[NSString stringWithFormat:@"Delete: %lu", (unsigned long)count] forState:UIControlStateNormal];
    self.deleteButton.userInteractionEnabled = enabled;
    self.deleteButton.backgroundColor = enabled ? [UIColor colorWithRGB:0xF63B3B] : [UIColor colorWithRGB:0x000000 alpha:0.12];
}

#pragma mark - 删除

- (void)deleteAction {
    NSArray<YLSServerHistory *> *selected = [self selectedRecords];
    if (selected.count == 0) { return; }

    // 确认两态文案（spec cdr-queue-batch-delete）：n=1 单条 / n>1 批量数量
    NSString *message = (selected.count == 1)
        ? @"Are you sure you want to delete the selected call log?"
        : [NSString stringWithFormat:@"Are you sure you want to delete %lu selected call logs?", (unsigned long)selected.count];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Delete Call Logs"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    @weakify(self)
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        @strongify(self)
        [self executeDelete:selected];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)executeDelete:(NSArray<YLSServerHistory *> *)records {
    NSMutableArray<NSString *> *historyIds = [NSMutableArray array];
    for (YLSServerHistory *record in records) {
        [historyIds addObject:[self deleteIdForRecord:record]];
    }
    @weakify(self)
    [[YLSServerHistoryManager sharedServerHistoryManager] deleteHistoryIds:historyIds completion:^(int result) {
        @strongify(self)
        if (!self) { return; }
        if (result == 0) {
            // 成功：重拉第一页并清空选择
            [self fetchPage:1];
        } else if (result == 60001) {
            // 记录已被他人删除：toast + 重拉同步最新数据
            [self.view showToastWithText:@"Records already deleted by others"];
            [self fetchPage:1];
        } else {
            // 失败：toast，列表不动
            [self.view showToastWithText:@"Delete failed"];
        }
    }];
}

#pragma mark - YLSServerHistoryManagerDelegate（他端变化同步批量页）

- (void)serverHistoryAdd {
    [self fetchPage:1];
}

- (void)serverHistoryDelete:(nullable NSArray<NSNumber *> *)cdrIDList newList:(nullable NSArray<NSString *> *)newCdrIDList {
    [self fetchPage:1];
}

- (void)serverHistoryDeleteAll {
    [self fetchPage:1];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.records.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    QueueBatchCell *cell = [tableView dequeueReusableCellWithIdentifier:QueueBatchCellIdentifier];
    if (!cell) {
        cell = [[QueueBatchCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:QueueBatchCellIdentifier];
        cell.delegate = self;
    }
    YLSServerHistory *record = self.records[indexPath.row];
    cell.record = record;
    [cell setChecked:[self.selectedKeys containsObject:[self deleteIdForRecord:record]]];
    return cell;
}

#pragma mark - UITableViewDelegate

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 56.f;
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= self.records.count - 4) {
        [self loadMoreIfNeeded];
    }
}

@end
