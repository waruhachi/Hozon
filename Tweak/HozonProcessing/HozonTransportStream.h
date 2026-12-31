#import <Foundation/Foundation.h>

#import "HozonSampleTrack.h"

typedef NS_ENUM(uint8_t, HozonStreamType) {
	HozonStreamTypeAAC = 0x0F,
	HozonStreamTypeH264 = 0x1B,
	HozonStreamTypeHEVC = 0x24,
};

@class HozonTransportStream;

@protocol HozonTransportStreamDelegate <NSObject>
// Times are as the stream gives them, 33 bits wide, or HozonNoTime.
- (void)transportStream:(HozonTransportStream *)stream didReadPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess;
@end

// Takes an MPEG transport stream apart into the packets of its first picture
// and first sound stream.
@interface HozonTransportStream : NSObject

@property (nonatomic, weak) id<HozonTransportStreamDelegate> delegate;
@property (nonatomic, readonly) BOOL hasVideo;
@property (nonatomic, readonly) BOOL hasAudio;
// Lists picture or sound only in formats Hozon can't put in a video file.
@property (nonatomic, readonly) BOOL unsupported;

- (void)appendData:(NSData *)data;
// Hands over what's left and forgets everything, for when a stream starts anew.
- (void)flush;

@end
