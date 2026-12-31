#import <Foundation/Foundation.h>

#import "HozonPartReader.h"
#import "HozonSampleTrack.h"
#import "HozonStreamTrack.h"
#import "HozonTransportStream.h"

// The tracks in downloaded transport stream or bare AAC pieces.
@interface HozonStreamSource : NSObject

@property (nonatomic, readonly) id<HozonSampleTrack> videoTrack;
@property (nonatomic, readonly) id<HozonSampleTrack> audioTrack;
// Set if a piece couldn't be read, now or later.
@property (nonatomic, readonly) NSError *error;

// Reads far enough to know the tracks.
- (instancetype)initWithReader:(HozonPartReader *)reader container:(HozonContainer)container timeline:(HozonTimeline *)timeline;

@end
