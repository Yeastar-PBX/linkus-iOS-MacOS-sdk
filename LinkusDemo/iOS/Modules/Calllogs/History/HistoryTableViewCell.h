//
//  HistoryTableViewCell.h
//  Linkus (iOS)
//
//  Created by 杨桂福 on 2023/3/27.
//


#import <UIKit/UIKit.h>
#import "MergeHistory.h"

@class HistoryTableViewCell;

@protocol HistoryTableViewCellDelegate <NSObject>

- (void)historyTableViewCell:(HistoryTableViewCell *)tableViewCell
                  showDetail:(MergeHistory *)history;

@end

@interface HistoryTableViewCell : UITableViewCell

@property (nonatomic,  weak) id<HistoryTableViewCellDelegate> delegate;

@property (nonatomic,strong) MergeHistory *history;

// 新路径（SDK v7 CDR）服务端联系人名（contact_name）：优先于 sipName（号码）显示，nil 时走老行为。
@property (nonatomic,copy, nullable) NSString *serverName;

// 新路径 path_type（Queue/RingGroup）：显示对应图标；nil 时走老行为（仅呼出显示 Call_Made）
@property (nonatomic,copy, nullable) NSString *pathType;

// 队列处理状态（unprocessed/processing/processed）：有值时类型文案显示处理状态
@property (nonatomic,copy, nullable) NSString *processResult;

@end
