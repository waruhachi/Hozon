#import <UIKit/UIKit.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "../HozonDownloads/HozonDownloadManager.h"
#import "../HozonMedia/HozonMediaFinder.h"
#import "../HozonMedia/HozonMediaResolver.h"
#import "HozonBanner.h"
#import "HozonDownloadsViewController.h"
#import "HozonPreferences.h"

// Everything that starts from a tap in Safari. Main thread only.
@interface HozonPresenter : NSObject

// Messages about downloads that end go to whichever scene is in front.
+ (void)start;
+ (void)downloadVideoInScene:(UIWindowScene *)scene;
+ (void)showDownloadsInScene:(UIWindowScene *)scene;

@end
