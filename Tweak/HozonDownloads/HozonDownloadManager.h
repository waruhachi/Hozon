#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "../HozonMedia/HozonMedia.h"
#import "../HozonMedia/HozonMediaResolver.h"
#import "../HozonMedia/HozonPlaylist.h"
#import "../HozonProcessing/HozonAssembler.h"
#import "HozonDownload.h"
#import "HozonDownloadStore.h"

// A download was added, removed or changed state.
FOUNDATION_EXPORT NSNotificationName const HozonDownloadsDidChangeNotification;
// Only a download's progress moved; the download is the object.
FOUNDATION_EXPORT NSNotificationName const HozonDownloadDidProgressNotification;
// The download is the object. It either finished or failed.
FOUNDATION_EXPORT NSNotificationName const HozonDownloadDidEndNotification;

FOUNDATION_EXPORT NSString *const HozonBackgroundSessionIdentifier;

// Everything here is for the main thread.
@interface HozonDownloadManager : NSObject

@property (class, nonatomic, readonly) HozonDownloadManager *sharedManager;
// Newest first.
@property (nonatomic, readonly) NSArray<HozonDownload *> *downloads;
@property (nonatomic, readonly) HozonDownloadStore *store;

- (void)startOption:(HozonMediaOption *)option media:(HozonMedia *)media allowsMobileData:(BOOL)allowsMobileData completion:(void (^)(HozonDownload *download, NSError *error))completion;
// For when iOS wakes Safari because downloads finished. Calls iOS's completion
// once they've been dealt with.
- (void)handleBackgroundEventsWithCompletion:(void (^)(void))completion;
- (HozonDownload *)activeDownloadForURL:(NSURL *)URL;

- (void)pauseDownload:(HozonDownload *)download;
// Also tries a failed download again, keeping what already arrived.
- (void)resumeDownload:(HozonDownload *)download;
- (void)deleteDownload:(HozonDownload *)download;

@end
