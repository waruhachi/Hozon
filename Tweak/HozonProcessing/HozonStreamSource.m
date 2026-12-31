#import "HozonStreamSource.h"

static NSUInteger const HozonProbePartCount = 8;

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
			return [weakSelf readNextPart];
		};
		_video.readMore = readMore;
		_audio.readMore = readMore;

		[self probe];
	}

	return self;
}

- (void)probe {
	while (_index < HozonProbePartCount && [self readNextPart]) {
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

- (BOOL)readNextPart {
	if (_ended) return NO;

	if (_index >= _reader.count) {
		_ended = YES;
		[_stream flush];
		[_video finish];
		[_audio finish];
		return YES;
	}

	HozonDownloadPart *part = [_reader partAtIndex:_index];
	if (part.initialization) {
		_index++;
		return YES;
	}

	if (part.group != _group) {
		[_stream flush];
		[_video beginGroup:part.group];
		[_audio beginGroup:part.group];
		_group = part.group;
	}

	NSError *error;
	NSData *data = [_reader dataAtIndex:_index error:&error];
	_index++;

	if (!data) {
		_error = error;
		_ended = YES;
		return NO;
	}

	@autoreleasepool {
		if (_container == HozonContainerAudioFrames) {
			NSUInteger tagLength;
			int64_t time = HozonReadAudioTag(data, &tagLength);
			NSData *frames = [data subdataWithRange:NSMakeRange(tagLength, data.length - tagLength)];
			[_audio appendPacket:frames type:HozonStreamTypeAAC presentationTime:time decodeTime:time randomAccess:YES];
		} else {
			[_stream appendData:data];
		}
	}

	return YES;
}

- (void)transportStream:(HozonTransportStream *)stream didReadPacket:(NSData *)packet type:(HozonStreamType)type presentationTime:(int64_t)presentationTime decodeTime:(int64_t)decodeTime randomAccess:(BOOL)randomAccess {
	HozonStreamTrack *track = type == HozonStreamTypeAAC ? _audio : _video;
	[track appendPacket:packet type:type presentationTime:presentationTime decodeTime:decodeTime randomAccess:randomAccess];
}

@end
