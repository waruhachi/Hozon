#import <Foundation/Foundation.h>

#import "../HozonDownloads/HozonDownload.h"
#import "HozonPartStream.h"

typedef NS_ENUM(NSInteger, HozonContainer) {
	HozonContainerUnknown = 0,
	HozonContainerTransportStream = 1,
	HozonContainerFragments = 2,
	// Bare AAC frames, usually with an ID3 tag for the time.
	HozonContainerAudioFrames = 3,
};

FOUNDATION_EXPORT HozonContainer HozonContainerOfData(NSData *data);

// The downloaded pieces of one track, in order and decrypted.
@interface HozonPartReader : NSObject

@property (nonatomic, readonly) NSUInteger count;

- (instancetype)initWithParts:(NSArray<HozonDownloadPart *> *)parts files:(NSArray<NSURL *> *)files track:(HozonTrack)track;
- (HozonDownloadPart *)partAtIndex:(NSUInteger)index;
- (HozonPartStream *)streamAtIndex:(NSUInteger)index;
// All of it at once, for the small ones that only hold a stream's setup.
- (NSData *)dataAtIndex:(NSUInteger)index error:(NSError **)error;
// What the first piece with video or sound in it looks like.
- (HozonContainer)containerWithError:(NSError **)error;

@end
