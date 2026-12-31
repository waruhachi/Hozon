#import "HozonMovieWriter.h"

@interface HozonMovieInput : NSObject
@property (nonatomic) id<HozonSampleTrack> track;
@property (nonatomic) AVAssetWriterInput *input;
@property (nonatomic) id sample;
@end

@implementation HozonMovieInput {
	BOOL _finished;
}

// NO once, when there's nothing left to append or the writer gave up.
- (BOOL)appendWhileReady {
	if (_finished) return YES;

	while (self.sample && self.input.readyForMoreMediaData) {
		@autoreleasepool {
			if (![self.input appendSampleBuffer:(__bridge CMSampleBufferRef)self.sample]) {
				self.sample = nil;
				break;
			}

			self.sample = (__bridge_transfer id)[self.track copyNextSample];
		}
	}
	if (self.sample) return YES;

	_finished = YES;
	[self.input markAsFinished];
	return NO;
}

@end

@implementation HozonMovieWriter

+ (BOOL)writeTracks:(NSArray<id<HozonSampleTrack>> *)tracks toURL:(NSURL *)URL error:(NSError **)error {
	NSError *unknown = HozonError(HozonLocalizedString(@"error.format", @"The video is in a format Hozon can't save."));
	[NSFileManager.defaultManager removeItemAtURL:URL error:nil];

	BOOL audioOnly = [URL.pathExtension isEqualToString:@"m4a"];
	AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:URL fileType:audioOnly ? AVFileTypeAppleM4A : AVFileTypeMPEG4 error:error];
	if (!writer) return NO;

	NSMutableArray<HozonMovieInput *> *inputs = [NSMutableArray array];
	CMTime start = kCMTimePositiveInfinity;

	for (id<HozonSampleTrack> track in tracks) {
		HozonMovieInput *input = [HozonMovieInput new];
		input.track = track;
		input.sample = (__bridge_transfer id)[track copyNextSample];
		if (!input.sample) continue;

		AVMediaType mediaType = CMFormatDescriptionGetMediaType(track.formatDescription) == kCMMediaType_Video ? AVMediaTypeVideo : AVMediaTypeAudio;
		input.input = [AVAssetWriterInput assetWriterInputWithMediaType:mediaType outputSettings:nil sourceFormatHint:track.formatDescription];
		input.input.expectsMediaDataInRealTime = NO;
		if (mediaType == AVMediaTypeVideo) input.input.transform = track.transform;

		if (![writer canAddInput:input.input]) {
			if (error) *error = unknown;
			return NO;
		}

		[writer addInput:input.input];
		[inputs addObject:input];
		start = CMTimeMinimum(start, CMSampleBufferGetPresentationTimeStamp((__bridge CMSampleBufferRef)input.sample));
	}

	if (!inputs.count || ![writer startWriting]) {
		if (error) *error = writer.error ?: unknown;
		return NO;
	}

	[writer startSessionAtSourceTime:start];

	// One queue for all, since tracks may come from the same source. The writer
	// asks for more of whichever track is behind.
	dispatch_queue_t queue = dispatch_queue_create("moe.waru.hozon.writer", DISPATCH_QUEUE_SERIAL);
	dispatch_group_t group = dispatch_group_create();

	for (HozonMovieInput *input in inputs) {
		dispatch_group_enter(group);
		[input.input requestMediaDataWhenReadyOnQueue:queue
										   usingBlock:^{
											   if (![input appendWhileReady]) dispatch_group_leave(group);
										   }];
	}

	// A writer that failed, as when space runs out, may stop asking.
	while (dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC))) {
		if (writer.status != AVAssetWriterStatusWriting) break;
	}

	dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
	if (writer.status == AVAssetWriterStatusWriting) {
		[writer finishWritingWithCompletionHandler:^{
			dispatch_semaphore_signal(semaphore);
		}];
		dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
	}

	if (writer.status != AVAssetWriterStatusCompleted) {
		if (error) *error = writer.error ?: unknown;
		return NO;
	}

	return YES;
}

@end
