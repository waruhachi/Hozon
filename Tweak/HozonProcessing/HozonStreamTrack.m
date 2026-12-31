#import "HozonStreamTrack.h"

static int64_t const HozonTimestampWrap = 1LL << 33;
// Further than this and the clock was reset without the playlist saying so.
static int64_t const HozonClockJump = 10 * 90000;
// Times this close to where the last frame ended are only rounded differently.
static int64_t const HozonAudioTolerance = 90000 / 25;
static NSUInteger const HozonAudioHeaderLength = 7;

static BOOL HozonSetFormat(CMFormatDescriptionRef *current, CMFormatDescriptionRef CF_RELEASES_ARGUMENT format) {
	if (!format) return NO;

	if (*current && CMFormatDescriptionEqual(*current, format)) {
		CFRelease(format);
		return YES;
	}

	if (*current) CFRelease(*current);
	*current = format;
	return YES;
}

@interface HozonStreamTrack ()
@property (nonatomic) int64_t endTime;
- (int64_t)timelineTimeForTime:(int64_t)time;
- (void)addSample:(CMSampleBufferRef CF_RELEASES_ARGUMENT)sample;
@end

@implementation HozonStreamTrack {
	@protected
	CMFormatDescriptionRef _firstFormat;
	CMFormatDescriptionRef _format;

	@private
	HozonTimeline *_timeline;
	NSMutableArray *_samples;
	NSInteger _group;
	NSInteger _jumps;
	int64_t _lastTime;
	int64_t _offset;
}

- (instancetype)initWithTimeline:(HozonTimeline *)timeline {
	if ((self = [super init])) {
		_timeline = timeline;
		_samples = [NSMutableArray array];
		_lastTime = HozonNoTime;
		_endTime = HozonTimelineStart;
	}

	return self;
}

- (void)dealloc {
	if (_firstFormat) CFRelease(_firstFormat);
	if (_format) CFRelease(_format);
}

- (CMFormatDescriptionRef)formatDescription {
	return _firstFormat;
}

- (CGAffineTransform)transform {
	return CGAffineTransformIdentity;
}

- (void)beginGroup:(NSInteger)group {
	_group = group;
	_jumps = 0;
	_lastTime = HozonNoTime;
}

- (int64_t)timelineTimeForTime:(int64_t)time {
	if (_lastTime != HozonNoTime) {
		// The clock is 33 bits wide and starts over about once a day.
		int64_t turns = (_lastTime - time + HozonTimestampWrap / 2) / HozonTimestampWrap;
		if (_lastTime - time + HozonTimestampWrap / 2 < 0) turns--;
		time += turns * HozonTimestampWrap;
	}

	BOOL jumped = _lastTime != HozonNoTime && llabs(time - _lastTime) > HozonClockJump;
	if (jumped) _jumps++;

	if (jumped || _lastTime == HozonNoTime) {
		NSString *key = [NSString stringWithFormat:@"%ld.%ld", (long)_group, (long)_jumps];
		_offset = [_timeline offsetForKey:key time:time start:self.endTime];
	}

	_lastTime = time;
	return time + _offset;
}

- (void)addSample:(CMSampleBufferRef)sample {
	if (!_firstFormat) _firstFormat = (CMFormatDescriptionRef)CFRetain(CMSampleBufferGetFormatDescription(sample));

	_waitingLength += CMSampleBufferGetTotalSampleSize(sample);
	[_samples addObject:(__bridge_transfer id)sample];
}

- (CMSampleBufferRef)copyNextSample {
	while (!_samples.count) {
		if (!self.readMore || !self.readMore()) break;
	}
	if (!_samples.count) return NULL;

	id sample = _samples.firstObject;
	[_samples removeObjectAtIndex:0];
	_waitingLength -= CMSampleBufferGetTotalSampleSize((__bridge CMSampleBufferRef)sample);

	return (__bridge_retained CMSampleBufferRef)sample;
}

- (void)appendPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess {
}

- (void)finish {
}

@end

// Parameter sets carry their number as the first thing after their header,
// written so that small numbers take fewer bits.
static uint32_t HozonReadParameterNumber(const uint8_t *bytes, NSUInteger length) {
	NSUInteger bit = 0;
	NSUInteger bits = length * 8;
	int zeros = 0;

	while (bit < bits && !((bytes[bit / 8] >> (7 - bit % 8)) & 1)) {
		zeros++;
		bit++;
	}
	if (zeros > 16) return 0;

	uint32_t value = 0;
	for (int index = 0; index <= zeros && bit < bits; index++, bit++) value = value << 1 | ((bytes[bit / 8] >> (7 - bit % 8)) & 1);

	return value ? value - 1 : 0;
}

// The time in a packet's header, for the picture that begins in it.
@interface HozonTimestamp : NSObject
@property (nonatomic) NSUInteger position;
@property (nonatomic) int64_t presentation;
@property (nonatomic) int64_t decode;
@property (nonatomic) BOOL randomAccess;
@end

@implementation HozonTimestamp
@end

// Packets don't line up with pictures: one often ends with the start of the
// next one's. So this reads their contents as one long run of units.
@implementation HozonVideoStreamTrack {
	HozonStreamType _type;
	NSMutableDictionary<NSNumber *, NSData *> *_parameterSets;
	BOOL _parametersChanged;

	NSMutableData *_buffer;
	// Where the buffer begins in everything read so far.
	NSUInteger _bufferPosition;
	NSUInteger _scanOffset;
	NSUInteger _unitOffset;
	NSMutableArray<HozonTimestamp *> *_timestamps;

	// The picture being gathered.
	NSMutableData *_picture;
	BOOL _hasPicture;
	BOOL _hasParameters;
	BOOL _isSync;
	BOOL _isTimed;
	int64_t _decode;
	int64_t _presentation;

	int64_t _duration;
}

- (instancetype)initWithTimeline:(HozonTimeline *)timeline {
	if ((self = [super initWithTimeline:timeline])) {
		_parameterSets = [NSMutableDictionary dictionary];
		_duration = HozonTimescale / 30;
		[self reset];
	}

	return self;
}

- (void)reset {
	_buffer = [NSMutableData data];
	_bufferPosition = 0;
	_scanOffset = 0;
	_unitOffset = NSNotFound;
	_timestamps = [NSMutableArray array];
	[self beginPicture];
}

- (void)beginPicture {
	_picture = [NSMutableData data];
	_hasPicture = NO;
	_hasParameters = NO;
	_isSync = NO;
	_isTimed = NO;
}

- (void)appendPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess {
	if (type != _type) {
		[self finish];
		[_parameterSets removeAllObjects];
		_type = type;
	}

	if (presentationTime != HozonNoTime) {
		HozonTimestamp *timestamp = [HozonTimestamp new];
		timestamp.position = _bufferPosition + _buffer.length;
		timestamp.presentation = presentationTime;
		timestamp.decode = decodeTime;
		timestamp.randomAccess = randomAccess;
		[_timestamps addObject:timestamp];
	}

	[_buffer appendData:packet];
	[self readUnits];
}

// Reads the units that are followed by another, so are known to be whole.
- (void)readUnits {
	const uint8_t *bytes = _buffer.bytes;
	NSUInteger length = _buffer.length;
	NSUInteger offset = _scanOffset;

	while (offset + 3 <= length) {
		if (bytes[offset + 2] > 1) {
			offset += 3;
			continue;
		}
		if (bytes[offset] != 0 || bytes[offset + 1] != 0 || bytes[offset + 2] != 1) {
			offset++;
			continue;
		}

		if (_unitOffset != NSNotFound) [self readUnitFrom:_unitOffset to:offset];

		offset += 3;
		_unitOffset = offset;
	}

	_scanOffset = offset;

	NSUInteger used = _unitOffset == NSNotFound ? MIN(offset, length) : _unitOffset - 3;
	[_buffer replaceBytesInRange:NSMakeRange(0, used) withBytes:NULL length:0];
	_bufferPosition += used;
	_scanOffset -= used;
	if (_unitOffset != NSNotFound) _unitOffset -= used;
}

- (void)readUnitFrom:(NSUInteger)start to:(NSUInteger)end {
	const uint8_t *unit = (const uint8_t *)_buffer.bytes + start;
	NSUInteger length = end - start;
	while (length > 0 && unit[length - 1] == 0) length--;

	BOOL isHEVC = _type == HozonStreamTypeHEVC;
	NSUInteger headerLength = isHEVC ? 2 : 1;
	if (length <= headerLength && !(length == headerLength && !isHEVC)) return;

	uint8_t kind = isHEVC ? (unit[0] >> 1) & 0x3F : unit[0] & 0x1F;
	BOOL isPicture = isHEVC ? kind < 32 : kind >= 1 && kind <= 5;
	BOOL isParameters = isHEVC ? kind >= 32 && kind <= 34 : kind == 7 || kind == 8;
	BOOL isSeparator = kind == (isHEVC ? 35 : 9);
	// Ends of streams, and padding.
	BOOL isFiller = isHEVC ? kind >= 36 && kind <= 38 : kind >= 10 && kind <= 12;
	if (isFiller) return;

	// A picture's first slice starts with a set bit. Extra information after
	// a picture belongs to the next one, except HEVC's own kind for that.
	BOOL isFirstSlice = isPicture && length > headerLength && (unit[headerLength] & 0x80);
	BOOL precedesPicture = isParameters || kind == (isHEVC ? 39 : 6);
	if (isSeparator || (_hasPicture && (isFirstSlice || precedesPicture))) [self finishPictureBeforePosition:_bufferPosition + start - 3];

	if (!_isTimed && (isSeparator || isPicture || precedesPicture)) [self takeTimestampAtPosition:_bufferPosition + start - 3];
	if (isSeparator) return;

	if (isParameters) {
		[self addParameterSet:unit length:length kind:kind];
		return;
	}

	if (isPicture) _hasPicture = YES;
	if (isPicture && (isHEVC ? kind >= 16 && kind <= 21 : kind == 5)) _isSync = YES;

	uint32_t size = CFSwapInt32HostToBig((uint32_t)length);
	[_picture appendBytes:&size length:sizeof(size)];
	[_picture appendBytes:unit length:length];
}

- (void)addParameterSet:(const uint8_t *)unit length:(NSUInteger)length kind:(uint8_t)kind {
	// HEVC's first two kinds number themselves differently, and streams don't
	// use more than one of either.
	NSUInteger header = kind == 34 ? 2 : kind == 7 ? 4
		: kind == 8								   ? 1
												   : NSNotFound;
	uint32_t number = header != NSNotFound && length > header ? HozonReadParameterNumber(unit + header, length - header) : 0;

	NSNumber *key = @(kind * 1000 + number);
	NSData *set = [NSData dataWithBytes:unit length:length];
	_hasParameters = YES;
	if ([_parameterSets[key] isEqualToData:set]) return;

	_parameterSets[key] = set;
	_parametersChanged = YES;
}

- (void)takeTimestampAtPosition:(NSUInteger)position {
	// The mark in front of a picture is three bytes long, and may itself be
	// split between two packets.
	HozonTimestamp *timestamp;
	while (_timestamps.count && _timestamps.firstObject.position <= position + 3) {
		if (timestamp && _timestamps.firstObject.position > position) break;

		timestamp = _timestamps.firstObject;
		[_timestamps removeObjectAtIndex:0];
	}

	if (!timestamp) return;

	_decode = [self timelineTimeForTime:timestamp.decode];
	// Some streams show a picture before its own decoding time.
	int64_t delay = (timestamp.presentation - timestamp.decode) & (HozonTimestampWrap - 1);
	if (delay > HozonTimestampWrap / 2) delay -= HozonTimestampWrap;
	_presentation = _decode + (llabs(delay) < HozonClockJump ? delay : 0);
	_isTimed = YES;
	if (timestamp.randomAccess && _hasParameters) _isSync = YES;
}

- (void)finishPictureBeforePosition:(NSUInteger)position {
	NSData *picture = _picture;
	BOOL hasPicture = _hasPicture;
	BOOL isTimed = _isTimed;
	BOOL isSync = _isSync;
	int64_t decode = _decode;
	int64_t presentation = _presentation;

	if (!hasPicture) return;

	if (_parametersChanged) [self updateFormat];
	[self beginPicture];
	if (position != NSNotFound) [self takeTimestampAtPosition:position];

	// Several pictures in one packet share its time, so the rest follow on.
	if (!isTimed) {
		decode = self.endTime;
		presentation = decode;
	}
	if (!_format || (!isTimed && !_firstFormat)) return;

	if (_firstFormat && decode < self.endTime) decode = self.endTime;

	if (_isTimed && _decode > decode && _decode - decode < HozonClockJump) _duration = _decode - decode;

	[self addPicture:picture decode:decode presentation:presentation sync:isSync || !_firstFormat];
	self.endTime = decode + _duration;
}

- (void)addPicture:(NSData *)picture decode:(int64_t)decode presentation:(int64_t)presentation sync:(BOOL)sync {
	CMBlockBufferRef block = NULL;
	if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, picture.length, NULL, NULL, 0, picture.length, kCMBlockBufferAssureMemoryNowFlag, &block) != noErr) return;
	CMBlockBufferReplaceDataBytes(picture.bytes, block, 0, picture.length);

	CMSampleTimingInfo timing = {
		.duration = CMTimeMake(_duration, HozonTimescale),
		.presentationTimeStamp = CMTimeMake(presentation, HozonTimescale),
		.decodeTimeStamp = CMTimeMake(decode, HozonTimescale),
	};
	size_t size = picture.length;
	CMSampleBufferRef sample = NULL;
	CMSampleBufferCreateReady(NULL, block, _format, 1, 1, &timing, 1, &size, &sample);
	CFRelease(block);
	if (!sample) return;

	if (!sync) {
		CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sample, true);
		CFMutableDictionaryRef attachment = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments, 0);
		CFDictionarySetValue(attachment, kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
		CFDictionarySetValue(attachment, kCMSampleAttachmentKey_DependsOnOthers, kCFBooleanTrue);
	}

	[self addSample:sample];
}

- (void)updateFormat {
	NSArray<NSNumber *> *keys = [_parameterSets.allKeys sortedArrayUsingSelector:@selector(compare:)];
	size_t count = keys.count;
	const uint8_t *pointers[count + 1];
	size_t sizes[count + 1];

	for (size_t index = 0; index < count; index++) {
		NSData *set = _parameterSets[keys[index]];
		pointers[index] = set.bytes;
		sizes[index] = set.length;
	}

	CMFormatDescriptionRef format = NULL;
	if (_type == HozonStreamTypeHEVC) {
		if (count >= 3) CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL, count, pointers, sizes, 4, NULL, &format);
	} else if (count >= 2) {
		CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, count, pointers, sizes, 4, &format);
	}

	HozonSetFormat(&_format, format);
	_parametersChanged = NO;
}

- (void)beginGroup:(NSInteger)group {
	[self finish];
	[super beginGroup:group];
}

- (void)finish {
	if (_unitOffset != NSNotFound && _unitOffset < _buffer.length) [self readUnitFrom:_unitOffset to:_buffer.length];

	[self finishPictureBeforePosition:NSNotFound];
	[self reset];
}

@end

static void HozonAudioPropertyFound(void *context, AudioFileStreamID stream, AudioFileStreamPropertyID property, AudioFileStreamPropertyFlags *flags) {
	if (property == kAudioFileStreamProperty_ReadyToProducePackets) *(BOOL *)context = YES;
}

static void HozonAudioPacketsFound(void *context, UInt32 byteCount, UInt32 packetCount, const void *data, AudioStreamPacketDescription *descriptions) {
}

// Lets the system read the frames, since only looking inside them tells plain
// AAC from the kinds with twice the sample rate.
static CMFormatDescriptionRef HozonCreateAudioFormat(NSData *frames) CF_RETURNS_RETAINED {
	AudioFileStreamID stream = NULL;
	BOOL ready = NO;
	if (AudioFileStreamOpen(&ready, HozonAudioPropertyFound, HozonAudioPacketsFound, kAudioFileAAC_ADTSType, &stream) != noErr) return NULL;

	CMFormatDescriptionRef format = NULL;
	AudioFileStreamParseBytes(stream, (UInt32)frames.length, frames.bytes, 0);

	if (ready) {
		AudioStreamBasicDescription description = {0};
		UInt32 size = sizeof(description);
		AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_DataFormat, &size, &description);

		if (AudioFileStreamGetPropertyInfo(stream, kAudioFileStreamProperty_FormatList, &size, NULL) == noErr && size >= sizeof(AudioFormatListItem)) {
			NSMutableData *list = [NSMutableData dataWithLength:size];
			// The first is the fullest one.
			if (AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_FormatList, &size, list.mutableBytes) == noErr) description = ((AudioFormatListItem *)list.bytes)->mASBD;
		}

		NSMutableData *cookie;
		if (AudioFileStreamGetPropertyInfo(stream, kAudioFileStreamProperty_MagicCookieData, &size, NULL) == noErr && size > 0) {
			cookie = [NSMutableData dataWithLength:size];
			if (AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_MagicCookieData, &size, cookie.mutableBytes) != noErr) cookie = nil;
		}

		if (description.mSampleRate > 0) CMAudioFormatDescriptionCreate(NULL, &description, 0, NULL, cookie.length, cookie.bytes, NULL, &format);
	}

	AudioFileStreamClose(stream);
	return format;
}

@implementation HozonAudioStreamTrack {
	NSMutableData *_buffer;
	uint32_t _header;

	// Whole frames waiting for the format to be known, with their headers.
	NSMutableData *_frames;
	NSMutableArray<NSNumber *> *_frameLengths;
	int64_t _framesTime;

	// Counted in the sound's own sample rate, so nothing is lost to rounding.
	CMTime _next;
}

- (instancetype)initWithTimeline:(HozonTimeline *)timeline {
	if ((self = [super initWithTimeline:timeline])) {
		_buffer = [NSMutableData data];
		_frames = [NSMutableData data];
		_frameLengths = [NSMutableArray array];
		_framesTime = HozonNoTime;
		_next = kCMTimeInvalid;
	}

	return self;
}

- (void)appendPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess {
	// The time belongs to the first frame that starts in this packet, so a
	// frame begun in the last one is finished first.
	NSUInteger carried = _buffer.length;
	[_buffer appendData:packet];

	if (carried) [self readFramesUpToOffset:carried];
	if (carried && _format) [self emitFrames];

	if (presentationTime != HozonNoTime) {
		int64_t time = [self timelineTimeForTime:presentationTime];
		if (!_frameLengths.count) _framesTime = time;
	}

	[self readFramesUpToOffset:NSUIntegerMax];
	[self emitFrames];
}

// Moves the frames that start before the offset out of the buffer.
- (void)readFramesUpToOffset:(NSUInteger)limit {
	const uint8_t *bytes = _buffer.bytes;
	NSUInteger length = _buffer.length;
	NSUInteger position = 0;

	while (position < limit && position + HozonAudioHeaderLength <= length) {
		const uint8_t *frame = bytes + position;
		if (frame[0] != 0xFF || (frame[1] & 0xF6) != 0xF0) {
			position++;
			continue;
		}

		NSUInteger frameLength = (NSUInteger)((frame[3] & 3) << 11 | frame[4] << 3 | frame[5] >> 5);
		if (frameLength <= HozonAudioHeaderLength) {
			position++;
			continue;
		}
		if (position + frameLength > length) break;

		// Profile, sample rate and channels.
		uint32_t header = (uint32_t)((frame[2] & 0xFD) << 8 | (frame[3] & 0xC0));
		if (header != _header) {
			[self emitFrames];
			if (_format) CFRelease(_format);
			_format = NULL;
			_header = header;
		}

		[_frames appendBytes:frame length:frameLength];
		[_frameLengths addObject:@(frameLength)];
		position += frameLength;
	}

	[_buffer replaceBytesInRange:NSMakeRange(0, MIN(position, length)) withBytes:NULL length:0];
}

- (void)emitFrames {
	if (!_frameLengths.count) return;
	if (!_format && !HozonSetFormat(&_format, HozonCreateAudioFormat(_frames))) return;

	const AudioStreamBasicDescription *description = CMAudioFormatDescriptionGetStreamBasicDescription(_format);
	NSUInteger skipped = [self scheduleFramesWithDescription:description];
	NSUInteger count = _frameLengths.count - MIN(skipped, _frameLengths.count);

	NSMutableData *data = [NSMutableData dataWithCapacity:_frames.length];
	NSMutableData *descriptions = [NSMutableData dataWithLength:MAX(count, (NSUInteger)1) * sizeof(AudioStreamPacketDescription)];
	AudioStreamPacketDescription *packets = descriptions.mutableBytes;
	const uint8_t *frame = _frames.bytes;

	for (NSUInteger index = 0; index < _frameLengths.count; index++) {
		NSUInteger length = _frameLengths[index].unsignedIntegerValue;
		NSUInteger header = frame[1] & 1 ? HozonAudioHeaderLength : HozonAudioHeaderLength + 2;

		if (index >= skipped) {
			AudioStreamPacketDescription *packet = &packets[index - skipped];
			packet->mStartOffset = (SInt64)data.length;
			packet->mDataByteSize = (UInt32)(length > header ? length - header : 0);
			[data appendBytes:frame + header length:packet->mDataByteSize];
		}

		frame += length;
	}

	[_frames setLength:0];
	[_frameLengths removeAllObjects];
	_framesTime = HozonNoTime;
	if (!data.length) return;

	CMBlockBufferRef block = NULL;
	if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, data.length, NULL, NULL, 0, data.length, kCMBlockBufferAssureMemoryNowFlag, &block) != noErr) return;
	CMBlockBufferReplaceDataBytes(data.bytes, block, 0, data.length);

	CMSampleBufferRef sample = NULL;
	CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _format, (CMItemCount)count, _next, packets, &sample);
	CFRelease(block);
	if (!sample) return;

	_next = CMTimeAdd(_next, CMTimeMake((int64_t)count * description->mFramesPerPacket, (int32_t)description->mSampleRate));
	self.endTime = CMTimeConvertScale(_next, HozonTimescale, kCMTimeRoundingMethod_RoundHalfAwayFromZero).value;
	[self addSample:sample];
}

// Settles when the waiting frames play. Returns how many to leave out because
// the ones before them already cover that time, as can happen around ads.
- (NSUInteger)scheduleFramesWithDescription:(const AudioStreamBasicDescription *)description {
	int32_t rate = (int32_t)description->mSampleRate;
	CMTime start = CMTimeConvertScale(CMTimeMake(_framesTime == HozonNoTime ? self.endTime : _framesTime, HozonTimescale), rate, kCMTimeRoundingMethod_RoundHalfAwayFromZero);

	if (CMTIME_IS_INVALID(_next)) {
		_next = start;
		return 0;
	}

	_next = CMTimeConvertScale(_next, rate, kCMTimeRoundingMethod_RoundHalfAwayFromZero);
	if (_framesTime == HozonNoTime) return 0;

	int64_t difference = _framesTime - self.endTime;
	int64_t frameDuration = (int64_t)description->mFramesPerPacket * HozonTimescale / rate;
	if (difference > HozonAudioTolerance) _next = start;

	return difference < -frameDuration ? (NSUInteger)(-difference / frameDuration) : 0;
}

- (void)beginGroup:(NSInteger)group {
	[self finish];
	[super beginGroup:group];
}

- (void)finish {
	[self readFramesUpToOffset:NSUIntegerMax];
	[self emitFrames];
	[_buffer setLength:0];
	[_frames setLength:0];
	[_frameLengths removeAllObjects];
}

@end
