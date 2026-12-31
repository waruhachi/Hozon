#import <Foundation/Foundation.h>

#import "HozonMedia.h"

// One quality listed in a stream's main playlist.
@interface HozonPlaylistVariant : NSObject
@property (nonatomic, copy) NSURL *URL;
// Set when the sound is a stream of its own.
@property (nonatomic, copy) NSURL *audioURL;
@property (nonatomic) NSInteger bandwidth;
@property (nonatomic) NSInteger height;
@property (nonatomic, copy) NSString *codecs;
@end

@interface HozonPlaylistSegment : NSObject
@property (nonatomic, copy) NSURL *URL;
@property (nonatomic) NSTimeInterval duration;
// Length 0 means the whole file.
@property (nonatomic) long long byteOffset;
@property (nonatomic) long long byteLength;
@property (nonatomic, copy) NSURL *keyURL;
@property (nonatomic, copy) NSData *initializationVector;
// Holds the setup for the segments after it, not video.
@property (nonatomic) BOOL initialization;
// Goes up each time the stream's own clock restarts, as around ads.
@property (nonatomic) NSInteger group;
@end

@interface HozonPlaylist : NSObject
@property (nonatomic, readonly) NSArray<HozonPlaylistVariant *> *variants;
@property (nonatomic, readonly) NSArray<HozonPlaylistSegment *> *segments;
// Live streams keep growing and never say they've ended.
@property (nonatomic, readonly) BOOL ended;
@property (nonatomic, readonly) BOOL copyProtected;

// Nil when the text isn't a playlist.
- (instancetype)initWithString:(NSString *)string baseURL:(NSURL *)baseURL;

// One per height, best first.
- (NSArray<HozonPlaylistVariant *> *)qualities;
@end
