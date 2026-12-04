//
//  QueueBatchCell.m
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/3.
//

#import "QueueBatchCell.h"

@interface QueueBatchCell ()
@property (nonatomic, strong) UIButton *checkboxButton;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *queueLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@end

@implementation QueueBatchCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        [self setupControls];
    }
    return self;
}

- (void)setupControls {
    self.backgroundColor = [UIColor whiteColor];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.separatorInset = UIEdgeInsetsMake(0.0f, 53.0f, 0.0f, 0.0f);

    UIButton *checkboxButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.checkboxButton = checkboxButton;
    checkboxButton.layer.cornerRadius = 11;
    checkboxButton.layer.borderWidth = 1.5;
    checkboxButton.layer.borderColor = [UIColor colorWithRGB:0x000000 alpha:0.25].CGColor;
    checkboxButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [checkboxButton setTitle:@"✓" forState:UIControlStateSelected];
    [checkboxButton addTarget:self action:@selector(checkboxAction) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:checkboxButton];

    UILabel *nameLabel = [[UILabel alloc] init];
    self.nameLabel = nameLabel;
    nameLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.87];
    nameLabel.font = FontsizeRegular17;
    [self.contentView addSubview:nameLabel];

    UILabel *queueLabel = [[UILabel alloc] init];
    self.queueLabel = queueLabel;
    queueLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.38];
    queueLabel.font = FontsizeRegular13;
    [self.contentView addSubview:queueLabel];

    UILabel *timeLabel = [[UILabel alloc] init];
    self.timeLabel = timeLabel;
    timeLabel.textAlignment = NSTextAlignmentRight;
    timeLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.38];
    timeLabel.font = FontsizeRegular12;
    [self.contentView addSubview:timeLabel];
}

- (void)layoutSubviews {
    [super layoutSubviews];

    [self.checkboxButton mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(self.mas_left).with.offset(15);
        make.height.width.mas_equalTo(22);
        make.centerY.mas_equalTo(self.mas_centerY);
    }];

    [self.timeLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.right.mas_equalTo(self.mas_right).offset(-15);
        make.centerY.mas_equalTo(self.mas_centerY);
    }];

    [self.nameLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(self.checkboxButton.mas_right).offset(16);
        make.top.mas_equalTo(self.mas_top).offset(9);
        make.right.mas_equalTo(self.timeLabel.mas_left).offset(-8);
    }];

    [self.queueLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(self.nameLabel.mas_left);
        make.bottom.mas_equalTo(self.mas_bottom).offset(-9);
    }];

    [self.nameLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.timeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
}

- (void)setRecord:(YLSServerHistory *)record {
    self.nameLabel.text = record.name.length > 0 ? record.name : record.number;
    self.queueLabel.text = record.pathName;
    self.timeLabel.text = record.time;

    // canDel == NO 的行勾选框置灰禁选
    self.checkboxButton.userInteractionEnabled = record.canDel;
    self.checkboxButton.alpha = record.canDel ? 1.0 : 0.3;

    _record = record;
}

- (void)setChecked:(BOOL)checked {
    self.checkboxButton.selected = checked;
    self.checkboxButton.backgroundColor = checked ? [UIColor colorWithRGB:0x2E6BE6] : [UIColor clearColor];
    self.checkboxButton.layer.borderColor = checked ? [UIColor colorWithRGB:0x2E6BE6].CGColor : [UIColor colorWithRGB:0x000000 alpha:0.25].CGColor;
}

#pragma mark - 点击事件

- (void)checkboxAction {
    if (self.delegate && [self.delegate respondsToSelector:@selector(queueBatchCellDidTapCheckbox:)]) {
        [self.delegate queueBatchCellDidTapCheckbox:self];
    }
}

@end
