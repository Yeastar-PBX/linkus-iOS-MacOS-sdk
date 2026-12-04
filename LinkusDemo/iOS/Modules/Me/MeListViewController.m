//
//  MeListViewController.m
//  LinkusDemo (iOS)
//
//  Created by 杨桂福 on 2024/1/24.
//

#import "MeListViewController.h"

@interface MeListViewController ()<UITableViewDataSource, UITableViewDelegate>

@property (nonatomic,strong) UITableView *tableView;

@property (nonatomic,strong) NSArray *dataArr;

@end

@implementation MeListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    
    self.navigationItem.title = @"Me";
    UIBarButtonItem *rightButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Login out" style:UIBarButtonItemStylePlain target:self action:@selector(loginOutAction)];
    self.navigationItem.rightBarButtonItem = rightButtonItem;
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
    tableView.separatorColor = [UIColor clearColor];
    tableView.contentInset = UIEdgeInsetsMake(0, 0, 104, 0);
    if (@available(iOS 15.0, *)) {
        tableView.sectionHeaderTopPadding = 0;
    }
    [self.view addSubview:tableView];

    // 表头显示当前登录分机号（联调核对登录账号用）
    NSString *extNum = [[[YLSSDK sharedYLSSDK] loginManager] ylsUserNumber];
    UIView *headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.width, 48)];
    headerView.backgroundColor = [UIColor whiteColor];
    UILabel *extLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, self.view.width - 32, 48)];
    extLabel.text = extNum.length > 0 ? [NSString stringWithFormat:@"Extension: %@", extNum] : @"Extension: -";
    extLabel.font = [UIFont systemFontOfSize:15];
    extLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.6];
    [headerView addSubview:extLabel];
    tableView.tableHeaderView = headerView;
    
    UISwitch *switcher = [[UISwitch alloc] initWithFrame:CGRectMake(16.0f, 448.0f, 64, 64)]; // 448 = 原 400 + 表头 48
    [switcher addTarget:self action:@selector(switchAction:) forControlEvents:UIControlEventValueChanged];
    switcher.on = [[NSUserDefaults standardUserDefaults] boolForKey:@"CallWaiting"];
    [tableView addSubview:switcher];
}

#pragma mark - UITableViewDataSource
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{
    return self.dataArr.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"UITableViewCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"UITableViewCell"];
    }
    cell.textLabel.text = self.dataArr[indexPath.row];
    return cell;
}

#pragma mark - UITableViewDelegate
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 64.f;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath{
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    NSString *text = self.dataArr[indexPath.row];
    BOOL result = [YLSCallTool setCodec:text];
    if (result) {
        [[NSUserDefaults standardUserDefaults] setValue:text forKey:@"sipCode"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self showHUDSuccessWithText:@"成功"];
    }else{
        [self showHUDErrorWithText:@"失败"];
    }
}

- (NSArray *)dataArr {
    if (!_dataArr) {
        _dataArr = @[@"ulaw",@"alaw",@"ilbc",@"g722",@"g729",@"opus"];
    }
    return _dataArr;
}

- (void)switchAction:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:@"CallWaiting"];
    [[NSUserDefaults standardUserDefaults] synchronize];

}

#pragma mark - 右上角点击事件
- (void)loginOutAction {
    [self showHUD];
    [[[YLSSDK sharedYLSSDK] loginManager] logout:^(NSError * _Nullable error) {
        [self hideHUD];
        extern NSString *NotificationLogout;
        [[NSNotificationCenter defaultCenter] postNotificationOnMainThreadWithName:NotificationLogout object:nil];
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"EVER_LOGIN"];
    }];
}

@end
