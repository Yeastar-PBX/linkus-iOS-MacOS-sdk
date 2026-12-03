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

@interface CalllogsViewController ()<DialpadViewDelegate, DialpadCallViewDelegate, HistoryTableViewCellDelegate,
                                     UITableViewDataSource, UITableViewDelegate, YLSHistoryManagerDelegate>

@property (nonatomic,strong) UITableView *tableView;

@property (nonatomic,strong) DialpadView *dialpadView;

@property (nonatomic,strong) DialpadCallView *dialpadCallView;

@property (nonatomic,strong) NSMutableArray<MergeHistory *> *historys;

@property (nonatomic,assign) int selectIndex;

// 当前筛选项标题（All/Personal/Missed；当前数据源仅个人记录，All 与 Personal 列表相同）
@property (nonatomic,copy) NSString *filterTitle;

@end

@implementation CalllogsViewController

- (void)dealloc {
    [[[YLSSDK sharedYLSSDK] historyManager] removeDelegate:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Calls";
    self.view.backgroundColor = [UIColor whiteColor];
    UIBarButtonItem *rightButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"icon_delete_all"] style:UIBarButtonItemStylePlain target:self action:@selector(deleteAction)];
    self.navigationItem.rightBarButtonItem = rightButtonItem;
    
    self.filterTitle = @"所有";
    UIBarButtonItem *leftButtonItem = [[UIBarButtonItem alloc] initWithTitle:self.filterTitle style:UIBarButtonItemStylePlain target:self action:@selector(leftAction)];
    self.navigationItem.leftBarButtonItem = leftButtonItem;

    [self requestAccessAudio];
    [self tableViewAlloc];
    [self dialpadViewAlloc];
    [[[YLSSDK sharedYLSSDK] historyManager] addDelegate:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[[YLSSDK sharedYLSSDK] historyManager] checkMissedCalls];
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
    [self updataHistory:0];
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
    cell.history = self.historys[indexPath.row];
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

-(BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    @weakify(self)
    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Delete" handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        @strongify(self)
        MergeHistory *history = self.historys[indexPath.row];
        [[[YLSSDK sharedYLSSDK] historyManager] historyManagerRemove:history.theSameHistory];
    }];
    deleteAction.backgroundColor = [UIColor colorWithRGB:0xF63B3B];
    
    UISwipeActionsConfiguration *Configuration = [UISwipeActionsConfiguration configurationWithActions:@[deleteAction]];
    Configuration.performsFirstActionWithFullSwipe = NO;
    return Configuration;
}

#pragma mark - HistoryTableViewCellDelegate
- (void)historyTableViewCell:(HistoryTableViewCell *)tableViewCell showDetail:(MergeHistory *)history {
    NSLog(@"查看CDR详情");
}

#pragma mark - YLSHistoryManagerDelegate
- (void)historyReload:(NSMutableArray<YLSHistory *> *)historys {
    [self updataHistory:self.selectIndex];
}

- (void)historyMissCallCount:(NSInteger)count {
    NSLog(@"未读数量 %ld",count);
}

- (void)updataHistory:(int)index {
    [HistoryProvider matchHistorySegment:index completion:^(NSMutableArray<MergeHistory *> * _Nonnull historys) {
        self.historys = historys;
        [self.tableView reloadData];
    }];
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

#pragma mark - 右上角点击事件（清空前确认：注明仅清个人记录，队列记录不受影响）
- (void)deleteAction {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空通话记录"
                                                                   message:@"将清空全部个人通话记录，队列通话记录不受影响。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[[YLSSDK sharedYLSSDK] historyManager] historyManagerRemoveAll];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 左上角点击事件（筛选菜单：6 选项对齐 Linkus；队列类等 SDK v7 提供数据源）
- (void)leftAction {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"筛选" message:nil preferredStyle:UIAlertControllerStyleActionSheet];

    @weakify(self)
    void (^applyFilter)(NSString *, int) = ^(NSString *title, int index) {
        @strongify(self)
        self.selectIndex = index;
        self.filterTitle = title;
        [self updataHistory:index];
        UIBarButtonItem *leftButtonItem = [[UIBarButtonItem alloc] initWithTitle:title style:UIBarButtonItemStylePlain target:self action:@selector(leftAction)];
        self.navigationItem.leftBarButtonItem = leftButtonItem;
    };
    void (^queuePlaceholder)(void) = ^{
        @strongify(self)
        // 队列通话记录数据源依赖 SDK v7 分页接口，先占位提示
        [self.view showToastWithText:@"队列通话记录需要 SDK v7 支持"];
    };

    [sheet addAction:[UIAlertAction actionWithTitle:@"所有" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        applyFilter(@"所有", 0);
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"个人全部" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        applyFilter(@"个人全部", 0); // 当前数据源仅个人记录，与"所有"同列表
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"个人未接" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        applyFilter(@"个人未接", 1);
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"队列全部" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        queuePlaceholder();
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"队列未接" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        queuePlaceholder();
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"队列来电" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        queuePlaceholder();
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    // iPad 弹出锚点
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
