//
//  CDRDetailViewController.h
//  LinkusDemo (iOS)
//
//  Created by zxy on 2026/12/8.
//

#import <UIKit/UIKit.h>
#import "MergeHistory.h"
#import <linkus_sdk_iOS/YLSServerHistoryManager.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * 通话记录详情页（纯展示，不额外调用接口）
 *
 * - 新路径：YLSServerHistory 展示呼叫信息/队列信息（只读处理状态）/调试信息（双轨 ID）
 * - 老路径：record 传 nil，降级展示 compat 字段子集（无队列/调试块）
 * - 操作：回呼（队列记录非本人接听时隐藏，对齐 Linkus）
 */
@interface CDRDetailViewController : UIViewController

// record 为 nil 时走老路径降级展示
- (instancetype)initWithHistory:(MergeHistory *)history serverRecord:(nullable YLSServerHistory *)record;

@end

NS_ASSUME_NONNULL_END
