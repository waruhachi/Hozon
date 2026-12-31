#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

// The clock every stream here is read in, which is a transport stream's own.
FOUNDATION_EXPORT int32_t const HozonTimescale;
// Written videos start here rather than at zero, since sound often begins a
// moment before the picture and times can't go below zero.
FOUNDATION_EXPORT int64_t const HozonTimelineStart;
FOUNDATION_EXPORT int64_t const HozonNoTime;

// One track of a video, handing out its samples in decoding order.
@protocol HozonSampleTrack <NSObject>
@property (nonatomic, readonly) CMFormatDescriptionRef formatDescription;
@property (nonatomic, readonly) CGAffineTransform transform;
// NULL at the end.
- (CMSampleBufferRef)copyNextSample CF_RETURNS_RETAINED;
@end

// Lines up tracks that share a clock, across the places it restarts.
@interface HozonTimeline : NSObject
// What to add to the clock's times. The first track to get to a key decides
// for the others, unless theirs is nowhere near and so must be another clock.
- (int64_t)offsetForKey:(NSString *)key time:(int64_t)time start:(int64_t)start;
@end
