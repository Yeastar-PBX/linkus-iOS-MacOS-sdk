//
//  FilterGroupView.m
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/7.
//

#import "FilterGroupView.h"

static NSString *const FilterGroupCellIdentifier = @"FilterGroupCell";

// 行：标题 + 右侧勾选图标（选中态）
@interface FilterGroupCell : UITableViewCell

@property (nonatomic,strong) UILabel *titleLabel;

@property (nonatomic,strong) UIImageView *checkImageView;

@end

@implementation FilterGroupCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor clearColor];

        UILabel *titleLabel = [[UILabel alloc] init];
        self.titleLabel = titleLabel;
        titleLabel.font = FontsizeRegular17;
        titleLabel.textColor = [UIColor colorWithRGB:0x000000 alpha:0.87];
        [self.contentView addSubview:titleLabel];

        UIImageView *checkImageView = [[UIImageView alloc] init];
        self.checkImageView = checkImageView;
        checkImageView.image = [UIImage imageNamed:@"Public_Check"];
        [self.contentView addSubview:checkImageView];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    [self.titleLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.left.mas_equalTo(self.mas_left).offset(16);
        make.centerY.mas_equalTo(self.mas_centerY);
    }];

    [self.checkImageView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.right.mas_equalTo(self.mas_right).offset(-11);
        make.height.width.mas_equalTo(24);
        make.centerY.mas_equalTo(self.mas_centerY);
    }];
}

@end

@interface FilterGroupView () <UITableViewDelegate, UITableViewDataSource>

@property (nonatomic,strong) UITableView *tableView;

@end

@implementation FilterGroupView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, frame.size.height) style:UITableViewStylePlain];
        self.tableView = tableView;
        tableView.contentInset = UIEdgeInsetsMake(16, 0, 0, 0);
        tableView.delegate = self;
        tableView.dataSource = self;
        tableView.rowHeight = 56;
        tableView.backgroundColor = [UIColor colorWithRGB:0xF7F7F7];
        tableView.separatorColor = [UIColor colorWithRGB:0xF2F2F2];
        tableView.tableFooterView = [[UIView alloc] init];
        [self addSubview:tableView];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    [self.tableView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.edges.mas_equalTo(UIEdgeInsetsZero);
    }];

    [self.tableView reloadData];
}

#pragma mark - UITableViewDataSource/Delegate
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.titles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FilterGroupCell *cell = [tableView dequeueReusableCellWithIdentifier:FilterGroupCellIdentifier];
    if (!cell) {
        cell = [[FilterGroupCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:FilterGroupCellIdentifier];
    }
    cell.titleLabel.text = self.titles[indexPath.row];
    cell.checkImageView.hidden = (indexPath.row != self.selectedIndex);
    // 最后一行隐藏分隔线
    cell.separatorInset = (indexPath.row == self.titles.count - 1)
        ? UIEdgeInsetsMake(0, self.width, 0, 0)
        : UIEdgeInsetsMake(0, 15, 0, 0);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ([self.delegate respondsToSelector:@selector(filterGroupView:didSelectIndex:)]) {
        [self.delegate filterGroupView:self didSelectIndex:indexPath.row];
    }
    [self dismissAnimated:YES completion:nil];
}

#pragma mark - HWPanModalPresentable
- (CGFloat)topOffset {
    return 120;
}

- (PanModalHeight)longFormHeight {
    return PanModalHeightMake(PanModalHeightTypeContent, 56 * self.titles.count + 16 + TabBarOffset);
}

- (UIScrollView *)panScrollable {
    return self.tableView;
}

- (HWBackgroundConfig *)backgroundConfig {
    HWBackgroundConfig *config = [HWBackgroundConfig configWithBehavior:HWBackgroundBehaviorDefault];
    config.backgroundAlpha = 0.38;
    return config;
}

@end
