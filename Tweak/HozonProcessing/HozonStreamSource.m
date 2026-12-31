#import "HozonStreamSource.h"

static NSUInteger const HozonProbeCount = 64;
// When a stream's sound stops long before its picture, the pictures would
// otherwise all wait in memory for more of it.
static NSUInteger const HozonWaitingMaximumLength = 128 * 1024 * 1024;

@interface HozonStreamSource () <HozonTransportStreamDelegate>
@end

// The time in the ID3 tag in front of bare AAC frames, and where they begin.
static int64_t HozonReadAudioTag(NSData *data, NSUInteger *length) {
	const uint8_t *bytes = data.bytes;
	int64_t time = HozonNoTime;
	*length = 0;

	while (*length + 10 <= data.length && memcmp(bytes + *length, "ID3", 3) == 0) {
		const uint8_t *tag = bytes + *length;
		*length += 10 + ((NSUInteger)(tag[6] & 0x7F) << 21 | (NSUInteger)(tag[7] & 0x7F) << 14 | (NSUInteger)(tag[8] & 0x7F) << 7 | (tag[9] & 0x7F));
	}

	NSUInteger tagsLength = MIN(*length, data.length);
	NSData *owner = [NSData dataWithBytes:"com.apple.streaming.transportStreamTimestamp" length:45];
	NSRange range = [data rangeOfData:owner options:0 range:NSMakeRange(0, tagsLength)];

	if (range.location != NSNotFound && NSMaxRange(range) + 8 <= tagsLength) {
		uint64_t value;
		[data getBytes:&value range:NSMakeRange(NSMaxRange(range), sizeof(value))];
		time = (int64_t)(CFSwapInt64BigToHost(value) & ((1ULL << 33) - 1));
	}

	*length = tagsLength;
	return time;
}

@implementation HozonStreamSource {
	HozonPartReader *_reader;
	HozonContainer _container;
	HozonTransportStream *_stream;
	HozonVideoStreamTrack *_video;
	HozonAudioStreamTrack *_audio;
	HozonPartStream *_part;
	BOOL _startsPart;
	NSUInteger _index;
	NSInteger _group;
	BOOL _ended;
}

- (instancetype)initWithReader:(HozonPartReader *)reader container:(HozonContainer)container timeline:(HozonTimeline *)timeline {
	if ((self = [super init])) {
		_reader = reader;
		_container = container;
		_stream = [HozonTransportStream new];
		_stream.delegate = self;
		_video = [[HozonVideoStreamTrack alloc] initWithTimeline:timeline];
		_audio = [[HozonAudioStreamTrack alloc] initWithTimeline:timeline];

		__weak typeof(self) weakSelf = self;
		BOOL (^readMore)(void) = ^{
			return [weakSelf readMore];
		};
		_video.readMore = readMore;
		_audio.readMore = readMore;

		[self probe];
	}

	return self;
}

- (void)probe {
	for (NSUInteger count = 0; count < HozonProbeCount && [self readMore]; count++) {
		BOOL needsVideo = _stream.hasVideo && !_video.formatDescription;
		BOOL needsAudio = (_stream.hasAudio || _container == HozonContainerAudioFrames) && !_audio.formatDescription;
		if (!needsVideo && !needsAudio && (_video.formatDescription || _audio.formatDescription)) break;
	}

	BOOL missesVideo = _stream.hasVideo && !_video.formatDescription;
	BOOL unreadable = _stream.unsupported || missesVideo || (!_video.formatDescription && !_audio.formatDescription);
	if (!_error && unreadable) _error = HozonError(HozonLocalizedString(@"error.format", @"The video is in a format Hozon can't save."));
}

- (id<HozonSampleTrack>)videoTrack {
	return _video.formatDescription ? _video : nil;
}

- (id<HozonSampleTrack>)audioTrack {
	return _audio.formatDescription ? _audio : nil;
}

- (BOOL)readMore {
	if (_ended) return NO;

	if (_video.waitingLength + _audio.waitingLength > HozonWaitingMaximumLength) {
		[self endWithError:HozonError(HozonLocalizedString(@"error.format", @"The video is in a format Hozon can't save."))];
		return NO;
	}

	if (!_part) {
		[self beginNextPart];
		return YES;
	}

	@autoreleasepool {
		NSData *data = [_part nextData];
		if (data) {
			[self appendData:data];
			_startsPart = NO;
			return YES;
		}
	}

	NSError *error = _part.error;
	_part = nil;
	if (error) [self endWithError:error];

	return !error;
}

- (void)endWithError:(NSError *)error {
	_error = error;
	_ended = YES;
	_part = nil;
}

- (void)beginNextPart {
	if (_index >= _reader.count) {
		_ended = YES;
		[_stream flush];
		[_video finish];
		[_audio finish];
		return;
	}

	HozonDownloadPart *part = [_reader partAtIndex:_index];
	if (part.initialization) {
		_index++;
		return;
	}

	if (part.group != _group) {
		[_stream flush];
		[_video beginGroup:part.group];
		[_audio beginGroup:part.group];
		_group = part.group;
	}

	_part = [_reader streamAtIndex:_index];
	_startsPart = YES;
	_index++;
}

- (void)appendData:(NSData *)data {
	if (_container != HozonContainerAudioFrames) {
		[_stream appendData:data];
		return;
	}

	int64_t time = HozonNoTime;
	if (_startsPart) {
		NSUInteger tagLength;
		time = HozonReadAudioTag(data, &tagLength);
		data = [data subdataWithRange:NSMakeRange(tagLength, data.length - tagLength)];
	}

	[_audio appendPacket:data type:HozonStreamTypeAAC presentationTime:time decodeTime:time randomAccess:YES];
}

- (void)transportStream:(HozonTransportStream *)stream didReadPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess {
	HozonStreamTrack *track = type == HozonStreamTypeAAC ? _audio : _video;
	[track appendPacket:packet type:type presentationTime:presentationTime decodeTime:decodeTime randomAccess:randomAccess];
}

@end
