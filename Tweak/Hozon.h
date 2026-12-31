#import <AVKit/AVKit.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <roothide.h>

#import "HozonDownloads/HozonDownloadManager.h"
#import "HozonInterface/HozonActivity.h"
#import "HozonInterface/HozonPreferences.h"
#import "HozonInterface/HozonPresenter.h"

// A button of the system player's own, next to AirPlay and the like.
@interface AVControlItem : NSObject
@property (nonatomic, copy) void (^action)(void);
@property (nonatomic, strong) UIImage *image;
- (instancetype)initWithTitle:(NSString *)title type:(NSInteger)type;
@end

@interface AVPlayerViewController (Hozon)
@property (nonatomic, copy) NSArray<AVControlItem *> *customControlItems;
@end

@interface _SFActivityViewController : UIActivityViewController
@end

// Safari's app delegate.
@interface Application : UIApplication
@end
