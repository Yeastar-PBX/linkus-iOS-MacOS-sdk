//
//  QueueBatchController.h
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/3.
//

#import <UIKit/UIKit.h>
#import <linkus_sdk_iOS/YLSServerHistoryManager.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * 队列通话记录批量删除页
 *
 * - 独立分页数据（fetchHistoryPage），不共享列表页游标与缓存
 * - canDel == NO 的行禁选；全选跳过禁选行
 * - 删除确认两态文案（n=1 单条 / n>1 批量数量）
 * - 批量 deleteHistoryIds（双轨 ID）；60001 冲突 toast + 重拉
 */
@interface QueueBatchController : UIViewController

- (instancetype)initWithCallLogType:(YLSHistoryCallLogType)callLogType;

@end

NS_ASSUME_NONNULL_END
