#import <Foundation/Foundation.h>

#import "../HozonMedia/HozonMedia.h"

typedef NS_ENUM(NSInteger, HozonDownloadState) {
	HozonDownloadStateDownloading = 0,
	HozonDownloadStatePaused = 1,
	// Everything has arrived and is being put together.
	HozonDownloadStateFinishing = 2,
	HozonDownloadStateFinished = 3,
	HozonDownloadStateFailed = 4,
};

typedef NS_ENUM(NSInteger, HozonTrack) {
	HozonTrackMain = 0,
	// The sound, when it's a stream of its own.
	HozonTrackAudio = 1,
};

// One request's worth of a download: a whole file, or one piece of a stream.
@interface HozonDownloadPart : NSObject
@property (nonatomic, copy) NSURL *URL;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic) HozonTrack track;
@property (nonatomic) NSTimeInterval duration;
// Length 0 means the whole file.
@property (nonatomic) long long byteOffset;
@property (nonatomic) long long byteLength;
@property (nonatomic, copy) NSData *key;
@property (nonatomic, copy) NSData *initializationVector;
@property (nonatomic) BOOL initialization;
@property (nonatomic) NSInteger group;
@end

@interface HozonDownload : NSObject

@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *quality;
@property (nonatomic, copy) NSURL *sourceURL;
@property (nonatomic, copy) NSURL *pageURL;
@property (nonatomic, readonly) NSDate *created;
@property (nonatomic) BOOL stream;
@property (nonatomic) BOOL allowsMobileData;
@property (nonatomic, copy) NSArray<HozonDownloadPart *> *parts;
@property (nonatomic) HozonDownloadState state;
@property (nonatomic, copy) NSString *errorMessage;
// How often Safari began finishing it without getting to the end.
@property (nonatomic) NSInteger finishAttempts;
// In the downloads folder, once finished.
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic) long long fileSize;

// Not saved: worked out again from what's on disk and what's running.
@property (nonatomic) double progress;
@property (nonatomic) long long receivedBytes;
@property (nonatomic) long long expectedBytes;
@property (nonatomic) double bytesPerSecond;

- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionary;

@end
