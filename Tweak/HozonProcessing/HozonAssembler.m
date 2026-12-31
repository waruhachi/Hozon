#import "HozonAssembler.h"

static CGFloat const HozonThumbnailSize = 320;

static BOOL HozonDataHasBytes(NSData *data, NSUInteger offset, const char *bytes, NSUInteger length) {
	return data.length >= offset + length && memcmp((const uint8_t *)data.bytes + offset, bytes, length) == 0;
}

@implementation HozonAssembler

+ (NSURL *)assembleParts:(NSArray<HozonDownloadPart *> *)parts files:(NSArray<NSURL *> *)files stream:(BOOL)stream workFolder:(NSURL *)workFolder error:(NSError **)error {
	if (!stream) return [self assembleFile:files.firstObject part:parts.firstObject workFolder:workFolder error:error];

	HozonPartReader *main = [[HozonPartReader alloc] initWithParts:parts files:files track:HozonTrackMain];
	HozonPartReader *audio = [[HozonPartReader alloc] initWithParts:parts files:files track:HozonTrackAudio];
	HozonTimeline *timeline = [HozonTimeline new];

	NSURL *temporary = [workFolder URLByAppendingPathComponent:@"joined" isDirectory:YES];
	[NSFileManager.defaultManager removeItemAtURL:temporary error:nil];
	if (![NSFileManager.defaultManager createDirectoryAtURL:temporary withIntermediateDirectories:YES attributes:nil error:error]) return nil;

	NSError *streamError;
	NSURL *result = [self assembleMain:main audio:audio timeline:timeline temporary:temporary workFolder:workFolder error:&streamError];
	[NSFileManager.defaultManager removeItemAtURL:temporary error:nil];

	// Other apps can still play what iOS can't put in a video file.
	if (!result && !audio.count) result = [self joinTransportStream:main workFolder:workFolder];
	if (!result && error) *error = streamError;

	return result;
}

+ (NSURL *)assembleMain:(HozonPartReader *)main audio:(HozonPartReader *)audio timeline:(HozonTimeline *)timeline temporary:(NSURL *)temporary workFolder:(NSURL *)workFolder error:(NSError **)error {
	NSArray *sources = @[];
	NSMutableArray<id<HozonSampleTrack>> *tracks = [NSMutableArray array];
	id<HozonSampleTrack> video;
	id<HozonSampleTrack> sound;

	for (HozonPartReader *reader in @[main, audio]) {
		if (!reader.count) continue;

		HozonContainer container = [reader containerWithError:error];
		id source;

		if (container == HozonContainerFragments) {
			HozonFragmentSource *fragments = [[HozonFragmentSource alloc] initWithReader:reader folder:temporary name:reader == main ? @"main" : @"audio" timeline:timeline error:error];
			video = video ?: fragments.videoTrack;
			sound = fragments.audioTrack ?: sound;
			source = fragments;
		} else if (container != HozonContainerUnknown) {
			HozonStreamSource *stream = [[HozonStreamSource alloc] initWithReader:reader container:container timeline:timeline];
			if (stream.error) {
				if (error) *error = stream.error;
				return nil;
			}

			video = video ?: stream.videoTrack;
			sound = stream.audioTrack ?: sound;
			source = stream;
		} else if (error && !*error) {
			*error = HozonError(HozonLocalizedString(@"error.format", @"The video is in a format Hozon can't save."));
		}

		if (!source) return nil;
		sources = [sources arrayByAddingObject:source];
	}

	if (video) [tracks addObject:video];
	if (sound) [tracks addObject:sound];

	NSURL *result = [workFolder URLByAppendingPathComponent:video ? @"result.mp4" : @"result.m4a"];
	if (![HozonMovieWriter writeTracks:tracks toURL:result error:error]) return nil;

	// The tracks only stop early when a piece couldn't be read.
	for (id source in sources) {
		if (![source isKindOfClass:HozonStreamSource.class] || ![source error]) continue;

		if (error) *error = [source error];
		return nil;
	}

	return result;
}

+ (NSURL *)joinTransportStream:(HozonPartReader *)reader workFolder:(NSURL *)workFolder {
	if ([reader containerWithError:nil] != HozonContainerTransportStream) return nil;

	NSURL *result = [workFolder URLByAppendingPathComponent:@"result.ts"];
	if (![[NSData data] writeToURL:result atomically:NO]) return nil;

	NSFileHandle *handle = [NSFileHandle fileHandleForWritingToURL:result error:nil];
	for (NSUInteger index = 0; index < reader.count; index++) {
		HozonPartStream *stream = [reader streamAtIndex:index];
		BOOL hasMore = YES;

		while (hasMore) {
			@autoreleasepool {
				NSData *data = [stream nextData];
				hasMore = data != nil;
				if (data && ![handle writeData:data error:nil]) return nil;
			}
		}

		if (stream.error) return nil;
	}

	[handle closeFile];
	return result;
}

+ (NSURL *)assembleFile:(NSURL *)file part:(HozonDownloadPart *)part workFolder:(NSURL *)workFolder error:(NSError **)error {
	NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:file error:error];
	if (!handle) return nil;

	NSData *start = [handle readDataUpToLength:4096 error:nil];
	[handle closeFile];

	if (HozonContainerOfData(start) == HozonContainerTransportStream) return [self assembleParts:@[part] files:@[file] stream:YES workFolder:workFolder error:error];

	NSString *extension = [self extensionForData:start address:part.URL];
	if (!extension) {
		if (error) *error = HozonError(HozonLocalizedString(@"error.web_page", @"The site sent a web page instead of the video."));
		return nil;
	}

	// A copy shares its space with the original, and leaves that in place in
	// case Safari is closed before this is over.
	NSURL *result = [workFolder URLByAppendingPathComponent:[@"result" stringByAppendingPathExtension:extension]];
	[NSFileManager.defaultManager removeItemAtURL:result error:nil];

	return [NSFileManager.defaultManager copyItemAtURL:file toURL:result error:error] ? result : nil;
}

// Goes by the contents, since addresses often say nothing or lie. Nil for a
// web page.
+ (NSString *)extensionForData:(NSData *)data address:(NSURL *)address {
	if (HozonDataHasBytes(data, 4, "ftyp", 4)) {
		if (HozonDataHasBytes(data, 8, "qt  ", 4)) return @"mov";
		if (HozonDataHasBytes(data, 8, "M4A ", 4)) return @"m4a";
		return @"mp4";
	}
	if (HozonDataHasBytes(data, 4, "moov", 4) || HozonDataHasBytes(data, 4, "mdat", 4) || HozonDataHasBytes(data, 4, "wide", 4)) return @"mov";
	if (HozonDataHasBytes(data, 0, "\x1A\x45\xDF\xA3", 4)) return @"webm";
	if (HozonDataHasBytes(data, 0, "ID3", 3)) return @"mp3";
	if (HozonDataHasBytes(data, 0, "OggS", 4)) return @"ogg";
	if (HozonDataHasBytes(data, 0, "RIFF", 4)) return @"wav";
	if (HozonDataHasBytes(data, 0, "fLaC", 4)) return @"flac";

	NSString *text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding].lowercaseString;
	text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	if ([text hasPrefix:@"<!doctype"] || [text hasPrefix:@"<html"] || !data.length) return nil;

	NSString *extension = address.pathExtension.lowercaseString;
	return extension.length > 0 && extension.length <= 4 ? extension : @"mp4";
}

+ (void)writeThumbnailOfVideo:(NSURL *)video toURL:(NSURL *)URL {
	AVURLAsset *asset = [AVURLAsset URLAssetWithURL:video options:nil];
	if (![asset tracksWithMediaType:AVMediaTypeVideo].count) return;

	AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
	generator.appliesPreferredTrackTransform = YES;
	generator.maximumSize = CGSizeMake(HozonThumbnailSize, HozonThumbnailSize);

	// The very start is often black.
	CMTime time = CMTimeMultiplyByFloat64(asset.duration, 0.1);
	CGImageRef image = [generator copyCGImageAtTime:time actualTime:NULL error:nil];
	if (!image) return;

	CGImageDestinationRef destination = CGImageDestinationCreateWithURL((__bridge CFURLRef)URL, CFSTR("public.jpeg"), 1, NULL);
	if (destination) {
		CGImageDestinationAddImage(destination, image, NULL);
		CGImageDestinationFinalize(destination);
		CFRelease(destination);
	}

	CGImageRelease(image);
}

@end
