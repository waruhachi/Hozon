#import <Foundation/Foundation.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "HozonMedia.h"
#import "HozonPlaylist.h"

// One way a video can be downloaded: a file, or one quality of a stream.
@interface HozonMediaOption : NSObject
@property (nonatomic, copy) NSURL *URL;
@property (nonatomic, copy) NSURL *audioURL;
@property (nonatomic) BOOL stream;
@property (nonatomic) NSInteger height;
@property (nonatomic) NSInteger bandwidth;
// "720p", or nil when the site doesn't say.
@property (nonatomic, readonly) NSString *name;
@end

@interface HozonMediaResolver : NSObject

// Asks the site what the video is. Best quality first; on the main thread.
+ (void)optionsForMedia:(HozonMedia *)media completion:(void (^)(NSArray<HozonMediaOption *> *options, NSError *error))completion;

// Loads a small file, such as a playlist or a key, on the main thread.
+ (void)loadURL:(NSURL *)URL media:(HozonMedia *)media completion:(void (^)(NSData *data, NSURL *finalURL, NSError *error))completion;

@end
