#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "HozonMedia.h"

@interface _WKFrameTreeNode : NSObject
@property (nonatomic, readonly) WKFrameInfo *info;
@property (nonatomic, readonly) NSArray<_WKFrameTreeNode *> *childFrames;
@end

@interface WKWebView (HozonFrames)
- (void)_frames:(void (^)(_WKFrameTreeNode *mainFrame))completion;
@end

@interface HozonMediaFinder : NSObject

// Finds the video being watched in the scene's visible page: the fullscreen
// one, or else a playing one, or else the biggest. Calls back on the main
// thread.
+ (void)findMediaInScene:(UIWindowScene *)scene completion:(void (^)(HozonMedia *media, NSError *error))completion;

@end
