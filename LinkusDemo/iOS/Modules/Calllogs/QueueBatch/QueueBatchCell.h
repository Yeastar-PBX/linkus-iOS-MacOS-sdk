//
//  QueueBatchCell.h
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/3.
//

#import <UIKit/UIKit.h>
#import <linkus_sdk_iOS/YLSServerHistory.h>

NS_ASSUME_NONNULL_BEGIN

@class QueueBatchCell;

@protocol QueueBatchCellDelegate <NSObject>

// 勾选框点击（canDel == NO 的行不会回调）
- (void)queueBatchCellDidTapCheckbox:(QueueBatchCell *)cell;

@end

/**
 * 批量删除页行：勾选框 + 姓名 + 队列名 + 时间
 */
@interface QueueBatchCell : UITableViewCell

@property (nonatomic, weak, nullable) id<QueueBatchCellDelegate> delegate;

@property (nonatomic, strong, nullable) YLSServerHistory *record;

// 勾选状态（由控制器维护，行仅反映）
- (void)setChecked:(BOOL)checked;

@end

NS_ASSUME_NONNULL_END
