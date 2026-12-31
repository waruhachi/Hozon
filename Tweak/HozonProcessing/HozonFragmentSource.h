#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>

#import "HozonPartReader.h"
#import "HozonSampleTrack.h"

// The tracks in downloaded fragmented MP4 pieces.
@interface HozonFragmentSource : NSObject

@property (nonatomic, readonly) id<HozonSampleTrack> videoTrack;
@property (nonatomic, readonly) id<HozonSampleTrack> audioTrack;

// Joins the pieces into files in the folder first.
- (instancetype)initWithReader:(HozonPartReader *)reader folder:(NSURL *)folder name:(NSString *)name timeline:(HozonTimeline *)timeline error:(NSError **)error;

@end
