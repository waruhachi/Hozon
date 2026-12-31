#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

#import "HozonSampleTrack.h"
#import "HozonTransportStream.h"

// A track whose samples are made from a stream's packets as they're read.
@interface HozonStreamTrack : NSObject <HozonSampleTrack>

// Asked for more packets when it runs out; NO at the end of the stream.
@property (nonatomic, copy) BOOL (^readMore)(void);

// How much has been read that nobody asked for yet.
@property (nonatomic, readonly) NSUInteger waitingLength;

- (instancetype)initWithTimeline:(HozonTimeline *)timeline;
// The stream's clock may restart here.
- (void)beginGroup:(NSInteger)group;
- (void)appendPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess;
- (void)finish;

@end

// H.264 or HEVC.
@interface HozonVideoStreamTrack : HozonStreamTrack
@end

// AAC in ADTS frames.
@interface HozonAudioStreamTrack : HozonStreamTrack
@end
