//
//  HistoryProvider.h
//  LinkusDemo (iOS)
//
//  Created by 杨桂福 on 2023/4/20.
//

#import <Foundation/Foundation.h>
#import "MergeHistory.h"

NS_ASSUME_NONNULL_BEGIN

@interface HistoryProvider : NSObject

+ (void)matchHistorySegment:(int)index
                 completion:(void (^)(NSMutableArray<MergeHistory *> *historys))completion;

/// 通用 CDR 合并（新数据路径复用同一合并规则：YLSServerHistory 经 compat 转换后喂入）
+ (NSMutableArray<MergeHistory *> *)MergeDataWithData:(NSArray<YLSHistory *> *)historys;

@end

NS_ASSUME_NONNULL_END
