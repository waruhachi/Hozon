#import "HozonFragmentSource.h"

// A file joined from the pieces that share one setup.
@interface HozonFragmentFile : NSObject
@property (nonatomic) NSURL *URL;
@property (nonatomic) NSInteger group;
@end

@implementation HozonFragmentFile
@end

@interface HozonFragmentTrack : NSObject <HozonSampleTrack>
- (instancetype)initWithFiles:(NSArray<HozonFragmentFile *> *)files mediaType:(AVMediaType)mediaType timeline:(HozonTimeline *)timeline;
@end

@implementation HozonFragmentTrack {
	NSArray<HozonFragmentFile *> *_files;
	AVMediaType _mediaType;
	HozonTimeline *_timeline;

	NSUInteger _index;
	AVAssetReader *_reader;
	AVAssetReaderTrackOutput *_output;
	BOOL _started;
	CMTime _offset;
	CMTime _end;

	CMSampleBufferRef _first;
	CMFormatDescriptionRef _format;
	CGAffineTransform _transform;
}

- (instancetype)initWithFiles:(NSArray<HozonFragmentFile *> *)files mediaType:(AVMediaType)mediaType timeline:(HozonTimeline *)timeline {
	if ((self = [super init])) {
		_files = files;
		_mediaType = mediaType;
		_timeline = timeline;
		_transform = CGAffineTransformIdentity;
		_end = CMTimeMake(HozonTimelineStart, HozonTimescale);

		_first = [self copyNextSample];
		if (!_first) return nil;

		_format = (CMFormatDescriptionRef)CFRetain(CMSampleBufferGetFormatDescription(_first));
	}

	return self;
}

- (void)dealloc {
	[_reader cancelReading];
	if (_first) CFRelease(_first);
	if (_format) CFRelease(_format);
}

- (CMFormatDescriptionRef)formatDescription {
	return _format;
}

- (CGAffineTransform)transform {
	return _transform;
}

- (BOOL)openNextFile {
	while (_index < _files.count) {
		HozonFragmentFile *file = _files[_index++];
		AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file.URL options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
		AVAssetTrack *track = [asset tracksWithMediaType:_mediaType].firstObject;
		AVAssetReader *reader = track ? [AVAssetReader assetReaderWithAsset:asset error:nil] : nil;
		if (!reader) continue;

		AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
		output.alwaysCopiesSampleData = NO;
		[reader addOutput:output];
		if (![reader startReading]) continue;

		if (_index == 1) _transform = track.preferredTransform;
		_reader = reader;
		_output = output;
		_started = NO;
		return YES;
	}

	return NO;
}

- (CMSampleBufferRef)copyNextSample {
	if (_first) {
		CMSampleBufferRef first = _first;
		_first = NULL;
		return first;
	}

	while (_output || [self openNextFile]) {
		CMSampleBufferRef sample = [_output copyNextSampleBuffer];

		if (!sample) {
			_output = nil;
			_reader = nil;
			continue;
		}
		if (CMSampleBufferGetNumSamples(sample) == 0 || !CMSampleBufferGetFormatDescription(sample)) {
			CFRelease(sample);
			continue;
		}

		CMSampleBufferRef moved = [self copySampleOnTimeline:sample];
		CFRelease(sample);
		if (moved) return moved;
	}

	return NULL;
}

- (CMSampleBufferRef)copySampleOnTimeline:(CMSampleBufferRef)sample CF_RETURNS_RETAINED {
	CMItemCount count = 0;
	CMSampleBufferGetSampleTimingInfoArray(sample, 0, NULL, &count);
	NSMutableData *data = [NSMutableData dataWithLength:MAX((NSUInteger)count, (NSUInteger)1) * sizeof(CMSampleTimingInfo)];
	CMSampleTimingInfo *timings = data.mutableBytes;
	CMSampleBufferGetSampleTimingInfoArray(sample, count, timings, &count);
	if (count == 0) return NULL;

	if (!_started) {
		CMTime time = CMTIME_IS_VALID(timings[0].decodeTimeStamp) ? timings[0].decodeTimeStamp : timings[0].presentationTimeStamp;
		int64_t clock = CMTimeConvertScale(time, HozonTimescale, kCMTimeRoundingMethod_RoundHalfAwayFromZero).value;
		int64_t start = CMTimeConvertScale(_end, HozonTimescale, kCMTimeRoundingMethod_RoundHalfAwayFromZero).value;
		// Joined files share a clock only when the playlist says nothing.
		NSString *key = [NSString stringWithFormat:@"%ld.0", (long)_files[_index - 1].group];
		_offset = CMTimeMake([_timeline offsetForKey:key time:clock start:start], HozonTimescale);
		_started = YES;
	}

	for (CMItemCount index = 0; index < count; index++) {
		timings[index].presentationTimeStamp = CMTimeAdd(timings[index].presentationTimeStamp, _offset);
		if (CMTIME_IS_VALID(timings[index].decodeTimeStamp)) timings[index].decodeTimeStamp = CMTimeAdd(timings[index].decodeTimeStamp, _offset);
	}

	CMSampleBufferRef moved = NULL;
	CMSampleBufferCreateCopyWithNewTiming(NULL, sample, count, timings, &moved);
	if (moved) _end = CMTimeMaximum(_end, CMTimeAdd(CMSampleBufferGetPresentationTimeStamp(moved), CMSampleBufferGetDuration(moved)));

	return moved;
}

@end

@implementation HozonFragmentSource

- (instancetype)initWithReader:(HozonPartReader *)reader folder:(NSURL *)folder name:(NSString *)name timeline:(HozonTimeline *)timeline error:(NSError **)error {
	if ((self = [super init])) {
		NSArray<HozonFragmentFile *> *files = [self joinPartsOfReader:reader folder:folder name:name error:error];
		if (!files) return nil;

		_videoTrack = [[HozonFragmentTrack alloc] initWithFiles:files mediaType:AVMediaTypeVideo timeline:timeline];
		_audioTrack = [[HozonFragmentTrack alloc] initWithFiles:files mediaType:AVMediaTypeAudio timeline:timeline];

		if (!_videoTrack && !_audioTrack) {
			if (error) *error = HozonError(HozonLocalizedString(@"error.format", @"The video is in a format Hozon can't save."));
			return nil;
		}
	}

	return self;
}

- (NSArray<HozonFragmentFile *> *)joinPartsOfReader:(HozonPartReader *)reader folder:(NSURL *)folder name:(NSString *)name error:(NSError **)error {
	NSMutableArray<HozonFragmentFile *> *files = [NSMutableArray array];
	NSFileHandle *handle;
	NSData *setup;

	for (NSUInteger index = 0; index < reader.count; index++) {
		@autoreleasepool {
			HozonDownloadPart *part = [reader partAtIndex:index];
			HozonPartStream *stream = part.initialization ? nil : [reader streamAtIndex:index];
			NSData *data = stream ? [stream nextData] : [reader dataAtIndex:index error:error];
			if (!data) {
				if (!stream || stream.error) {
					if (stream && error) *error = stream.error;
					return nil;
				}
				continue;
			}

			// Some playlists repeat the same setup before every piece.
			BOOL startsFile = part.initialization || (data.length > 8 && memcmp((const uint8_t *)data.bytes + 4, "ftyp", 4) == 0);
			if (startsFile && handle && part.initialization && [setup isEqualToData:data] && files.lastObject.group == part.group) continue;
			if (part.initialization) setup = data;

			if (startsFile || !handle || files.lastObject.group != part.group) {
				HozonFragmentFile *file = [HozonFragmentFile new];
				file.URL = [folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%lu.mp4", name, (unsigned long)files.count]];
				file.group = part.group;
				[files addObject:file];

				[handle closeFile];
				if (![[NSData data] writeToURL:file.URL options:0 error:error]) return nil;
				handle = [NSFileHandle fileHandleForWritingToURL:file.URL error:error];
				if (!handle) return nil;

				// A new clock doesn't have to come with a new setup.
				if (!startsFile && setup && ![handle writeData:setup error:error]) return nil;
			}

			if (![handle writeData:data error:error]) return nil;
			if (stream && ![self writeRestOfStream:stream toHandle:handle error:error]) return nil;
		}
	}

	[handle closeFile];
	return files;
}

- (BOOL)writeRestOfStream:(HozonPartStream *)stream toHandle:(NSFileHandle *)handle error:(NSError **)error {
	BOOL hasMore = YES;
	NSError *problem;

	while (hasMore && !problem) {
		@autoreleasepool {
			NSData *data = [stream nextData];
			hasMore = data != nil;
			if (data) [handle writeData:data error:&problem];
		}
	}

	problem = problem ?: stream.error;
	if (problem && error) *error = problem;

	return !problem;
}

@end
