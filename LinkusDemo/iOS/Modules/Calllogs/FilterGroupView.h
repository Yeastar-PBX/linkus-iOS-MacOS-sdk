//
//  FilterGroupView.h
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/7.
//

#import <UIKit/UIKit.h>
#import <HWPanModal/HWPanModal.h>

NS_ASSUME_NONNULL_BEGIN

@class FilterGroupView;

@protocol FilterGroupViewDelegate <NSObject>

@optional
// 选中某项（弹层自动收起）
- (void)filterGroupView:(FilterGroupView *)view didSelectIndex:(NSInteger)index;

@end

/**
 * 筛选口径底部弹层（HWPanModal），样式对齐 Linkus 分组选择：
 * 行高 56、顶部留白 16、右侧 Public_Check 勾选、遮罩 0.38
 */
@interface FilterGroupView : HWPanModalContentView

@property (nonatomic, copy) NSArray<NSString *> *titles;

// 当前选中行（显示勾选）
@property (nonatomic, assign) NSInteger selectedIndex;

@property (nonatomic, weak, nullable) id<FilterGroupViewDelegate> delegate;

@end

NS_ASSUME_NONNULL_END
