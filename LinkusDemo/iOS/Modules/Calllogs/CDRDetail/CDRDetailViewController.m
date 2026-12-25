//
//  CDRDetailViewController.m
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/8.
//

#import "CDRDetailViewController.h"
#import "CallProvider.h"

// 信息行（左 label 右 value）
@interface CDRDetailCell : UITableViewCell

@property (nonatomic,strong) UILabel *titleLabel;
@property (nonatomic,strong) UILabel *valueLabel;

@end

@implementation CDRDetailCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor whiteColor];

        UILabel *titleLabel = [[UILabel alloc] init];
        self.titleLabel = titleLabel;
        titleLabel.font = FontsizeRegular14;
        titleLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.38];
        [self.contentView addSubview:titleLabel];

        UILabel *valueLabel = [[UILabel alloc] init];
        self.valueLabel = valueLabel;
        valueLabel.font = FontsizeRegular14;
        valueLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.87];
        valueLabel.textAlignment = NSTextAlignmentRight;
        valueLabel.lineBreakMode = NSLineBreakByWordWrapping;
        valueLabel.numberOfLines = 0;
        [self.contentView addSubview:valueLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    [self.titleLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(self.mas_left).offset(16);
        make.centerY.mas_equalTo(self.mas_centerY);
        make.width.mas_lessThanOrEqualTo(self.mas_width).multipliedBy(0.4);
    }];

    [self.valueLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(self.titleLabel.mas_right).offset(12);
        make.right.mas_equalTo(self.mas_right).offset(-16);
        make.centerY.mas_equalTo(self.mas_centerY);
        make.top.mas_greaterThanOrEqualTo(self.mas_top).offset(10);
        make.bottom.mas_lessThanOrEqualTo(self.mas_bottom).offset(-10); // 支持多行自适应
    }];

    [self.titleLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
}

@end

@interface CDRDetailViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic,strong) MergeHistory *history;
@property (nonatomic,strong,nullable) YLSServerHistory *record;

@property (nonatomic,strong) UITableView *tableView;
@property (nonatomic,strong) UIButton *callButton;

// sections: [{@":title": NSString, @":rows": [@[@{@"label":, @"value":}]]}]
@property (nonatomic,strong) NSArray<NSDictionary *> *sections;

@end

@implementation CDRDetailViewController

- (instancetype)initWithHistory:(MergeHistory *)history serverRecord:(nullable YLSServerHistory *)record {
    self = [super init];
    if (self) {
        _history = history;
        _record = record;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRGB:0xF7F7F7];
    self.navigationItem.title = @"Call Detail";
    self.edgesForExtendedLayout = UIRectEdgeNone;

    [self setupSections];
    [self setupTableView];
    [self setupCallButton];
}

#pragma mark - 数据组装
- (void)setupSections {
    NSMutableArray<NSDictionary *> *sections = [NSMutableArray array];
    YLSHistory *compat = self.history.theSameHistory.firstObject;

    // 呼叫信息（新老路径均有）
    NSMutableArray<NSDictionary *> *callRows = [NSMutableArray array];
    [callRows addObject:@{@"label": @"类型", @"value": [self statusText]}];
    [callRows addObject:@{@"label": @"通话时长", @"value": [self talkDurationText]}];
    if (self.record) {
        [callRows addObject:@{@"label": @"响铃时长", @"value": [self formatDuration:self.record.ringDuration]}];
        [callRows addObject:@{@"label": @"时间", @"value": [NSString stringWithFormat:@"%@ %@", self.record.date ?: @"", self.record.time ?: @""]}];
    } else {
        [callRows addObject:@{@"label": @"时间", @"value": compat.timeGMT ?: @""}];
    }
    [sections addObject:@{@":title": @"呼叫信息", @":rows": callRows}];

    // 队列信息（仅新路径且有路径数据；处理状态为只读展示——本端处理接口已下线，展示他端处理结果）
    if (self.record && self.record.pathType.length > 0) {
        NSMutableArray<NSDictionary *> *queueRows = [NSMutableArray array];
        NSString *pathTypeName = [self pathTypeName];
        BOOL isRingGroup = [self.record.pathType isEqualToString:@"RingGroup"];
        if (!isRingGroup && self.record.pathName.length > 0) {
            pathTypeName = [NSString stringWithFormat:@"%@（%@）", pathTypeName, self.record.pathName];
        }
        [queueRows addObject:@{@"label": @"路径", @"value": pathTypeName}];
        // 响铃组：名称/号码各一行，不并入路径行（空值显示 "-"）
        if (isRingGroup) {
            [queueRows addObject:@{@"label": @"响铃组", @"value": self.record.pathName.length > 0 ? self.record.pathName : @"-"}];
            [queueRows addObject:@{@"label": @"响铃组号码", @"value": self.record.pathNumber.length > 0 ? self.record.pathNumber : @"-"}];
        }
        if (self.record.answeredByName.length > 0 || self.record.answeredByNumber.length > 0) {
            NSString *answeredBy = self.record.answeredByName.length > 0 ? self.record.answeredByName : self.record.answeredByNumber;
            [queueRows addObject:@{@"label": @"被接听者", @"value": answeredBy}];
        }
        NSString *process = [self processText];
        if (process.length > 0) {
            [queueRows addObject:@{@"label": @"处理状态", @"value": process}];
        }
        [sections addObject:@{@":title": @"队列信息", @":rows": queueRows}];
    }

    // 调试信息（仅新路径，联调排查用：双轨 ID）
    if (self.record) {
        NSString *trackId = (self.record.isNewRecord && self.record.cdrNewId.length > 0)
            ? [NSString stringWithFormat:@"new: %@", self.record.cdrNewId]
            : [NSString stringWithFormat:@"old: %ld", (long)self.record.cdrId];
        [sections addObject:@{@":title": @"调试信息", @":rows": @[
            @{@"label": @"callID", @"value": self.record.callID ?: @"-"},
            @{@"label": @"flag", @"value": self.record.flag ?: @"-"},
            @{@"label": @"删除ID", @"value": trackId},
        ]}];
    }

    self.sections = sections;
}

- (NSString *)statusText {
    if (self.record) {
        switch (self.record.status) {
            case YLSServerHistoryStateAnswer:  return @"已接听";
            case YLSServerHistoryStateMissed:  return @"未接";
            case YLSServerHistoryStateCallOut: return @"已拨出";
        }
    }
    YLSHistory *compat = self.history.theSameHistory.firstObject;
    switch (compat.state) {
        case HistoryStateAnswer:  return @"已接听";
        case HistoryStateMissed:  return @"未接";
        case HistoryStateCallOut: return @"已拨出";
    }
    return @"-";
}

- (NSString *)talkDurationText {
    if (self.record) {
        return [self formatDuration:self.record.talkDuration];
    }
    YLSHistory *compat = self.history.theSameHistory.firstObject;
    return [self formatDuration:[compat.duration integerValue]];
}

- (NSString *)formatDuration:(NSInteger)seconds {
    if (seconds < 0) { seconds = 0; }
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)seconds / 60, (long)seconds % 60];
}

- (NSString *)pathTypeName {
    if ([self.record.pathType isEqualToString:@"Queue"]) { return @"队列"; }
    if ([self.record.pathType isEqualToString:@"RingGroup"]) { return @"响铃组"; }
    return self.record.pathType;
}

- (NSString *)processText {
    if ([self.record.processResult isEqualToString:@"unprocessed"]) { return @"未处理"; }
    if ([self.record.processResult isEqualToString:@"processing"]) { return @"处理中"; }
    if ([self.record.processResult isEqualToString:@"processed"]) { return @"已处理"; }
    return @"";
}

// 回呼显隐：队列记录且非本人接听时隐藏
- (BOOL)callButtonVisible {
    if (self.record && [self.record.pathType isEqualToString:@"Queue"]) {
        NSString *myNumber = [[[YLSSDK sharedYLSSDK] loginManager] ylsUserNumber];
        BOOL answeredByMe = (self.record.answeredByNumber.length > 0 && [self.record.answeredByNumber isEqualToString:myNumber]);
        return answeredByMe;
    }
    return YES;
}

#pragma mark - UI
- (void)setupTableView {
    UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView = tableView;
    tableView.dataSource = self;
    tableView.delegate = self;
    tableView.backgroundColor = [UIColor clearColor];
    tableView.separatorColor = [UIColor colorWithRGB:0xF2F2F2];
    tableView.tableHeaderView = [self buildHeadView];
    tableView.sectionHeaderHeight = 40;
    tableView.estimatedRowHeight = 48;
    tableView.rowHeight = UITableViewAutomaticDimension; // 调试块长 ID 换行自适应
    if (@available(iOS 15.0, *)) {
        tableView.sectionHeaderTopPadding = 0;
    }
    [self.view addSubview:tableView];
    // 约束布局（底部留出回呼条高度；固定 frame 会因 view 尺寸修正时机错位，导致尾部内容滚不进可视区）
    [tableView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.top.left.and.right.mas_equalTo(self.view);
        make.bottom.mas_equalTo(self.view.mas_bottom).offset(-64);
    }];
}

// 头部：姓名（未接红字）+ 号码 + 状态/时间
- (UIView *)buildHeadView {
    UIView *headView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.width, 132)];

    YLSHistory *compat = self.history.theSameHistory.firstObject;
    NSString *name = self.record.name.length > 0 ? self.record.name : compat.number;
    BOOL missed = [self.statusText isEqualToString:@"未接"];

    UILabel *nameLabel = [[UILabel alloc] init];
    nameLabel.text = name;
    nameLabel.font = [UIFont boldSystemFontOfSize:22];
    nameLabel.textColor = missed ? [UIColor colorWithRGB:0xF63B3B] : [UIColor colorWithRGB:0x000000 alpha:0.87];
    [headView addSubview:nameLabel];

    UILabel *numberLabel = [[UILabel alloc] init];
    numberLabel.text = compat.number;
    numberLabel.font = FontsizeRegular15;
    numberLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.6];
    [headView addSubview:numberLabel];

    UILabel *metaLabel = [[UILabel alloc] init];
    NSString *time = self.record ? [NSString stringWithFormat:@"%@ %@", self.record.date ?: @"", self.record.time ?: @""] : (compat.timeGMT ?: @"");
    metaLabel.text = [NSString stringWithFormat:@"%@ · %@", [self statusText], time];
    metaLabel.font = FontsizeRegular13;
    metaLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.38];
    [headView addSubview:metaLabel];

    [nameLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(headView.mas_left).offset(16);
        make.top.mas_equalTo(headView.mas_top).offset(20);
    }];
    [numberLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(nameLabel.mas_left);
        make.top.mas_equalTo(nameLabel.mas_bottom).offset(6);
    }];
    [metaLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(nameLabel.mas_left);
        make.top.mas_equalTo(numberLabel.mas_bottom).offset(6);
    }];
    return headView;
}

- (void)setupCallButton {
    UIView *bar = [[UIView alloc] init];
    bar.backgroundColor = [UIColor whiteColor];
    [self.view addSubview:bar];
    [bar mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.right.and.bottom.mas_equalTo(self.view);
        make.height.mas_equalTo(64);
    }];

    UIButton *callButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.callButton = callButton;
    callButton.layer.cornerRadius = 8;
    callButton.backgroundColor = [UIColor colorWithRGB:0x1C77D3 alpha:0.95];
    callButton.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [callButton setTitle:@"Call Back" forState:UIControlStateNormal];
    [callButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [callButton addTarget:self action:@selector(callAction) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:callButton];
    [callButton mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(bar.mas_left).offset(15);
        make.right.mas_equalTo(bar.mas_right).offset(-15);
        make.centerY.mas_equalTo(bar.mas_centerY);
        make.height.mas_equalTo(44);
    }];
    bar.hidden = ![self callButtonVisible];
}

#pragma mark - UITableViewDataSource/Delegate
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self.sections[section][@":rows"] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sections[section][@":title"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CDRDetailCell *cell = [tableView dequeueReusableCellWithIdentifier:@"CDRDetailCell"];
    if (!cell) {
        cell = [[CDRDetailCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"CDRDetailCell"];
    }
    NSDictionary *row = self.sections[indexPath.section][@":rows"][indexPath.row];
    cell.titleLabel.text = row[@"label"];
    cell.valueLabel.text = row[@"value"];
    return cell;
}

#pragma mark - action
- (void)callAction {
    YLSHistory *compat = self.history.theSameHistory.firstObject;
    [CallProvider baseCallByNumber:compat.number];
}

@end
