#import "HozonSampleTrack.h"

int32_t const HozonTimescale = 90000;
int64_t const HozonTimelineStart = 10 * 90000;
int64_t const HozonNoTime = INT64_MIN;

static int64_t const HozonSameClockTolerance = 10 * 90000;

@implementation HozonTimeline {
	NSMutableDictionary<NSString *, NSNumber *> *_offsets;
}

- (instancetype)init {
	if ((self = [super init])) _offsets = [NSMutableDictionary dictionary];

	return self;
}

- (int64_t)offsetForKey:(NSString *)key time:(int64_t)time start:(int64_t)start {
	NSNumber *shared = _offsets[key];
	if (shared && llabs(time + shared.longLongValue - start) < HozonSameClockTolerance) return shared.longLongValue;

	if (!shared) _offsets[key] = @(start - time);

	return start - time;
}

@end
