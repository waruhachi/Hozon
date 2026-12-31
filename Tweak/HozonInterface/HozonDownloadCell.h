#import <UIKit/UIKit.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "../HozonDownloads/HozonDownload.h"

@interface HozonDownloadCell : UITableViewCell

// Pause, resume or try again, depending on the state.
@property (nonatomic, copy) void (^buttonAction)(void);

- (void)showDownload:(HozonDownload *)download thumbnail:(UIImage *)thumbnail;
- (void)updateProgressOfDownload:(HozonDownload *)download;

@end
