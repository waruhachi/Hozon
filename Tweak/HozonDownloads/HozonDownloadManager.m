#import "HozonDownloadManager.h"

NSNotificationName const HozonDownloadsDidChangeNotification = @"HozonDownloadsDidChangeNotification";
NSNotificationName const HozonDownloadDidProgressNotification = @"HozonDownloadDidProgressNotification";
NSNotificationName const HozonDownloadDidEndNotification = @"HozonDownloadDidEndNotification";

NSString *const HozonBackgroundSessionIdentifier = @"moe.waru.hozon.downloads";

static NSInteger const HozonPartMaximumAttempts = 4;
static NSInteger const HozonFinishMaximumAttempts = 2;
static NSTimeInterval const HozonProgressInterval = 0.5;
// Long streams have thousands of pieces, and queueing them all in one go would
// freeze Safari for seconds.
static NSUInteger const HozonPartBatchCount = 25;
// Gives what ended while Safari was closed time to be reported first.
static NSTimeInterval const HozonReconnectDelay = 1;

@interface HozonDownloadManager () <NSURLSessionDownloadDelegate>
@end

@interface HozonDownloadActivity : NSObject
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSURLSessionDownloadTask *> *tasks;
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSNumber *> *attempts;
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSNumber *> *runningBytes;
@property (nonatomic, readonly) NSMutableIndexSet *arrived;
@property (nonatomic) long long arrivedBytes;
@property (nonatomic) BOOL assembling;
@property (nonatomic) NSTimeInterval lastUpdate;
@property (nonatomic) long long lastBytes;
@end

@implementation HozonDownloadActivity

- (instancetype)init {
	if ((self = [super init])) {
		_tasks = [NSMutableDictionary dictionary];
		_attempts = [NSMutableDictionary dictionary];
		_runningBytes = [NSMutableDictionary dictionary];
		_arrived = [NSMutableIndexSet indexSet];
	}

	return self;
}

@end

@implementation HozonDownloadManager {
	NSMutableArray<HozonDownload *> *_downloads;
	NSMutableDictionary<NSString *, HozonDownloadActivity *> *_activities;
	NSURLSession *_session;
	dispatch_queue_t _assemblyQueue;
	void (^_backgroundEventsCompletion)(void);
}

+ (HozonDownloadManager *)sharedManager {
	static HozonDownloadManager *manager;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		manager = [HozonDownloadManager new];
	});

	return manager;
}

- (instancetype)init {
	if ((self = [super init])) {
		_store = [HozonDownloadStore new];
		_downloads = [[_store loadDownloads] mutableCopy];
		_activities = [NSMutableDictionary dictionary];
		_assemblyQueue = dispatch_queue_create("moe.waru.hozon.assembly", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));

		BOOL hasUnfinished = NO;
		for (HozonDownload *download in _downloads) {
			[self readArrivedPartsOfDownload:download];
			hasUnfinished = hasUnfinished || download.state != HozonDownloadStateFinished;
		}

		if (hasUnfinished) [self reconnect];
	}

	return self;
}

- (NSURLSession *)session {
	if (!_session) {
		NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration backgroundSessionConfigurationWithIdentifier:HozonBackgroundSessionIdentifier];
		configuration.sessionSendsLaunchEvents = YES;
		configuration.discretionary = NO;
		configuration.HTTPShouldSetCookies = NO;
		configuration.HTTPCookieStorage = nil;
		configuration.URLCache = nil;

		_session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:NSOperationQueue.mainQueue];
	}

	return _session;
}

- (NSArray<HozonDownload *> *)downloads {
	return [_downloads copy];
}

- (void)reconnect {
	[self.session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(HozonReconnectDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			for (NSURLSessionTask *task in tasks) {
				NSUInteger index;
				HozonDownload *download = [self downloadForTask:task index:&index];

				if (!download || download.state != HozonDownloadStateDownloading) {
					[task cancel];
				} else if (task.state == NSURLSessionTaskStateRunning && [task isKindOfClass:NSURLSessionDownloadTask.class]) {
					[self activityForDownload:download].tasks[@(index)] = (NSURLSessionDownloadTask *)task;
				}
			}

			for (HozonDownload *download in self.downloads) {
				if (download.state == HozonDownloadStateDownloading) [self continueDownload:download];
				if (download.state == HozonDownloadStateFinishing) [self assembleDownload:download];
			}
		});
	}];
}

- (HozonDownloadActivity *)activityForDownload:(HozonDownload *)download {
	HozonDownloadActivity *activity = _activities[download.identifier];

	if (!activity) {
		activity = [HozonDownloadActivity new];
		_activities[download.identifier] = activity;
	}

	return activity;
}

- (void)readArrivedPartsOfDownload:(HozonDownload *)download {
	if (download.state == HozonDownloadStateFinished) return;

	HozonDownloadActivity *activity = [self activityForDownload:download];

	for (NSUInteger index = 0; index < download.parts.count; index++) {
		NSNumber *size;
		if (![[_store partURLForDownload:download index:index] getResourceValue:&size forKey:NSURLFileSizeKey error:nil]) continue;

		[activity.arrived addIndex:index];
		activity.arrivedBytes += size.longLongValue;
	}

	activity.lastBytes = activity.arrivedBytes;
	[self updateProgressOfDownload:download];
}

- (HozonDownload *)downloadForTask:(NSURLSessionTask *)task index:(NSUInteger *)index {
	NSArray<NSString *> *parts = [task.taskDescription componentsSeparatedByString:@"/"];
	if (parts.count != 2) return nil;

	*index = (NSUInteger)parts[1].integerValue;

	for (HozonDownload *download in _downloads) {
		if ([download.identifier isEqualToString:parts[0]]) return *index < download.parts.count ? download : nil;
	}

	return nil;
}

- (HozonDownload *)activeDownloadForURL:(NSURL *)URL {
	for (HozonDownload *download in _downloads) {
		if (download.state != HozonDownloadStateFinished && download.state != HozonDownloadStateFailed && [download.sourceURL isEqual:URL]) return download;
	}

	return nil;
}

- (void)startOption:(HozonMediaOption *)option media:(HozonMedia *)media allowsMobileData:(BOOL)allowsMobileData completion:(void (^)(HozonDownload *, NSError *))completion {
	HozonDownload *download = [HozonDownload new];
	download.title = media.title;
	download.quality = option.name;
	download.sourceURL = option.URL;
	download.pageURL = media.pageURL;
	download.stream = option.stream;
	download.allowsMobileData = allowsMobileData;

	void (^start)(NSArray<HozonDownloadPart *> *) = ^(NSArray<HozonDownloadPart *> *parts) {
		download.parts = parts;
		[self->_store saveDownload:download];
		[self->_downloads insertObject:download atIndex:0];
		[self continueDownload:download];
		[self postChange];
		completion(download, nil);
	};

	if (!option.stream) {
		HozonDownloadPart *part = [HozonDownloadPart new];
		part.URL = option.URL;
		part.headers = [media headersForURL:option.URL];
		start(@[part]);
		return;
	}

	[self loadPartsFromURL:option.URL
					 track:HozonTrackMain
					 media:media
				completion:^(NSArray<HozonDownloadPart *> *parts, NSError *error) {
					if (error) {
						completion(nil, error);
						return;
					}

					if (!option.audioURL) {
						start(parts);
						return;
					}

					[self loadPartsFromURL:option.audioURL
									 track:HozonTrackAudio
									 media:media
								completion:^(NSArray<HozonDownloadPart *> *audioParts, NSError *audioError) {
									if (audioError) {
										completion(nil, audioError);
										return;
									}

									start([parts arrayByAddingObjectsFromArray:audioParts]);
								}];
				}];
}

- (void)loadPartsFromURL:(NSURL *)URL track:(HozonTrack)track media:(HozonMedia *)media completion:(void (^)(NSArray<HozonDownloadPart *> *, NSError *))completion {
	[HozonMediaResolver loadURL:URL
						  media:media
					 completion:^(NSData *data, NSURL *finalURL, NSError *error) {
						 if (error) {
							 completion(nil, error);
							 return;
						 }

						 NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
						 HozonPlaylist *playlist = text ? [[HozonPlaylist alloc] initWithString:text baseURL:finalURL] : nil;

						 if (playlist.copyProtected) {
							 completion(nil, HozonError(HozonLocalizedString(@"error.protected", @"This video is copy protected, so it can't be downloaded.")));
							 return;
						 }
						 if (!playlist.segments.count) {
							 completion(nil, HozonError(HozonLocalizedString(@"error.unreadable", @"Hozon couldn't read this video's stream.")));
							 return;
						 }
						 if (!playlist.ended) {
							 completion(nil, HozonError(HozonLocalizedString(@"error.live", @"This video is still live. Try again once it has ended.")));
							 return;
						 }

						 [self loadKeysForSegments:playlist.segments
											 media:media
										completion:^(NSDictionary<NSURL *, NSData *> *keys, NSError *keyError) {
											if (keyError) {
												completion(nil, keyError);
												return;
											}

											NSMutableArray<HozonDownloadPart *> *parts = [NSMutableArray array];
											for (HozonPlaylistSegment *segment in playlist.segments) {
												HozonDownloadPart *part = [HozonDownloadPart new];
												part.URL = segment.URL;
												part.headers = [media headersForURL:segment.URL];
												part.track = track;
												part.duration = segment.duration;
												part.byteOffset = segment.byteOffset;
												part.byteLength = segment.byteLength;
												part.key = segment.keyURL ? keys[segment.keyURL] : nil;
												part.initializationVector = segment.initializationVector;
												part.initialization = segment.initialization;
												part.group = segment.group;
												[parts addObject:part];
											}

											completion(parts, nil);
										}];
					 }];
}

// Now rather than later, since keys and their sign-ins can run out.
- (void)loadKeysForSegments:(NSArray<HozonPlaylistSegment *> *)segments media:(HozonMedia *)media completion:(void (^)(NSDictionary<NSURL *, NSData *> *, NSError *))completion {
	NSMutableOrderedSet<NSURL *> *URLs = [NSMutableOrderedSet orderedSet];
	for (HozonPlaylistSegment *segment in segments) {
		if (segment.keyURL) [URLs addObject:segment.keyURL];
	}

	[self loadKeys:URLs.array index:0 media:media keys:[NSMutableDictionary dictionary] completion:completion];
}

- (void)loadKeys:(NSArray<NSURL *> *)URLs index:(NSUInteger)index media:(HozonMedia *)media keys:(NSMutableDictionary<NSURL *, NSData *> *)keys completion:(void (^)(NSDictionary<NSURL *, NSData *> *, NSError *))completion {
	if (index >= URLs.count) {
		completion(keys, nil);
		return;
	}

	[HozonMediaResolver loadURL:URLs[index]
						  media:media
					 completion:^(NSData *data, NSURL *finalURL, NSError *error) {
						 if (data.length != 16) {
							 completion(nil, error ?: HozonError(HozonLocalizedString(@"error.protected", @"This video is copy protected, so it can't be downloaded.")));
							 return;
						 }

						 keys[URLs[index]] = data;
						 [self loadKeys:URLs index:index + 1 media:media keys:keys completion:completion];
					 }];
}

- (void)continueDownload:(HozonDownload *)download {
	if (download.state != HozonDownloadStateDownloading || ![_downloads containsObject:download]) return;

	HozonDownloadActivity *activity = [self activityForDownload:download];
	NSUInteger started = 0;

	for (NSUInteger index = 0; index < download.parts.count; index++) {
		if ([activity.arrived containsIndex:index] || activity.tasks[@(index)]) continue;

		if (started == HozonPartBatchCount) {
			dispatch_async(dispatch_get_main_queue(), ^{
				[self continueDownload:download];
			});
			return;
		}

		[self startPartAtIndex:index ofDownload:download];
		started++;
	}

	[self finishIfComplete:download];
}

- (void)startPartAtIndex:(NSUInteger)index ofDownload:(HozonDownload *)download {
	NSURL *resumeURL = [_store resumeDataURLForDownload:download index:index];
	NSData *resumeData = [NSData dataWithContentsOfURL:resumeURL];
	NSURLSessionDownloadTask *task;

	if (resumeData) {
		[NSFileManager.defaultManager removeItemAtURL:resumeURL error:nil];
		task = [self.session downloadTaskWithResumeData:resumeData];
	}

	if (!task) {
		HozonDownloadPart *part = download.parts[index];
		NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:part.URL];
		request.allowsCellularAccess = download.allowsMobileData;

		[part.headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
			[request setValue:value forHTTPHeaderField:name];
		}];

		if (part.byteLength > 0) [request setValue:[NSString stringWithFormat:@"bytes=%lld-%lld", part.byteOffset, part.byteOffset + part.byteLength - 1] forHTTPHeaderField:@"Range"];

		task = [self.session downloadTaskWithRequest:request];
	}

	task.taskDescription = [NSString stringWithFormat:@"%@/%lu", download.identifier, (unsigned long)index];
	[self activityForDownload:download].tasks[@(index)] = task;
	[task resume];
}

- (void)cancelTasksOfDownload:(HozonDownload *)download keepingProgress:(BOOL)keepingProgress {
	HozonDownloadActivity *activity = [self activityForDownload:download];
	NSDictionary<NSNumber *, NSURLSessionDownloadTask *> *tasks = [activity.tasks copy];
	[activity.tasks removeAllObjects];
	[activity.runningBytes removeAllObjects];
	download.bytesPerSecond = 0;

	// A stream's pieces are small enough to start over.
	if (!keepingProgress || download.stream) {
		for (NSURLSessionDownloadTask *task in tasks.allValues) [task cancel];
		return;
	}

	[tasks enumerateKeysAndObjectsUsingBlock:^(NSNumber *index, NSURLSessionDownloadTask *task, BOOL *stop) {
		NSURL *resumeURL = [self->_store resumeDataURLForDownload:download index:index.unsignedIntegerValue];
		[task cancelByProducingResumeData:^(NSData *resumeData) {
			[resumeData writeToURL:resumeURL options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
		}];
	}];
}

- (void)pauseDownload:(HozonDownload *)download {
	if (download.state != HozonDownloadStateDownloading) return;

	download.state = HozonDownloadStatePaused;
	[_store saveDownload:download];
	[self cancelTasksOfDownload:download keepingProgress:YES];
	[self postChange];
}

- (void)resumeDownload:(HozonDownload *)download {
	if (download.state != HozonDownloadStatePaused && download.state != HozonDownloadStateFailed) return;

	download.state = HozonDownloadStateDownloading;
	download.errorMessage = nil;
	download.finishAttempts = 0;
	[[self activityForDownload:download].attempts removeAllObjects];
	[_store saveDownload:download];
	[self continueDownload:download];
	[self postChange];
}

- (void)deleteDownload:(HozonDownload *)download {
	[self cancelTasksOfDownload:download keepingProgress:NO];
	[_downloads removeObject:download];
	[_activities removeObjectForKey:download.identifier];
	[_store deleteDownload:download];
	[self postChange];
}

- (void)failDownload:(HozonDownload *)download message:(NSString *)message {
	[self cancelTasksOfDownload:download keepingProgress:NO];
	download.state = HozonDownloadStateFailed;
	download.errorMessage = message;
	[_store saveDownload:download];
	[self postChange];
	[NSNotificationCenter.defaultCenter postNotificationName:HozonDownloadDidEndNotification object:download];
}

- (void)finishIfComplete:(HozonDownload *)download {
	if (download.state != HozonDownloadStateDownloading || [self activityForDownload:download].arrived.count < download.parts.count) return;

	download.state = HozonDownloadStateFinishing;
	download.progress = 1;
	download.bytesPerSecond = 0;
	[_store saveDownload:download];
	[self postChange];
	[self assembleDownload:download];
}

- (void)assembleDownload:(HozonDownload *)download {
	// The last piece can arrive while reconnecting, and both end up here.
	HozonDownloadActivity *activity = [self activityForDownload:download];
	if (activity.assembling) return;

	// Finishing may be what closes Safari, and would then do so at every launch.
	// Everything that arrived stays for another try.
	if (download.finishAttempts >= HozonFinishMaximumAttempts) {
		[self failDownload:download message:HozonLocalizedString(@"error.closed", @"Safari closed each time Hozon tried to finish this video.")];
		return;
	}

	activity.assembling = YES;

	UIApplication *application = UIApplication.sharedApplication;
	__block UIBackgroundTaskIdentifier backgroundTask = [application beginBackgroundTaskWithName:@"moe.waru.hozon.assembly"
																			   expirationHandler:^{
																				   // Safari is suspended and carries on when it's next open.
																				   [self setFinishAttempts:0 ofDownload:download];
																				   [application endBackgroundTask:backgroundTask];
																				   backgroundTask = UIBackgroundTaskInvalid;
																			   }];

	NSMutableArray<NSURL *> *files = [NSMutableArray array];
	for (NSUInteger index = 0; index < download.parts.count; index++) [files addObject:[_store partURLForDownload:download index:index]];

	NSURL *workFolder = [_store folderForDownload:download];
	NSURL *thumbnailURL = [_store thumbnailURLForDownload:download];

	dispatch_async(_assemblyQueue, ^{
		// Not any sooner, as only the one being finished can be the cause.
		dispatch_sync(dispatch_get_main_queue(), ^{
			[self setFinishAttempts:download.finishAttempts + 1 ofDownload:download];
		});

		NSError *error;
		NSURL *assembled = [HozonAssembler assembleParts:download.parts files:files stream:download.stream workFolder:workFolder error:&error];
		if (assembled) [HozonAssembler writeThumbnailOfVideo:assembled toURL:thumbnailURL];

		dispatch_async(dispatch_get_main_queue(), ^{
			[self finishDownload:download withFile:assembled error:error];

			[application endBackgroundTask:backgroundTask];
			backgroundTask = UIBackgroundTaskInvalid;
		});
	});
}

- (void)setFinishAttempts:(NSInteger)attempts ofDownload:(HozonDownload *)download {
	if (![_downloads containsObject:download]) return;

	download.finishAttempts = attempts;
	[_store saveDownload:download];
}

- (void)finishDownload:(HozonDownload *)download withFile:(NSURL *)file error:(NSError *)error {
	// Deleted while it was being put together.
	if (![_downloads containsObject:download]) {
		[NSFileManager.defaultManager removeItemAtURL:[_store folderForDownload:download] error:nil];
		return;
	}

	NSString *fileName = file ? [_store fileNameForDownload:download extension:file.pathExtension] : nil;
	NSURL *destination = fileName ? [_store.downloadsFolder URLByAppendingPathComponent:fileName] : nil;

	if (!destination || ![NSFileManager.defaultManager moveItemAtURL:file toURL:destination error:&error]) {
		// What arrived isn't usable, so trying again starts over.
		[_store deletePartsOfDownload:download];
		[_activities removeObjectForKey:download.identifier];
		download.progress = 0;
		[self failDownload:download message:error.localizedDescription];
		return;
	}

	NSNumber *size;
	[destination getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
	[destination setResourceValue:NSURLFileProtectionCompleteUntilFirstUserAuthentication forKey:NSURLFileProtectionKey error:nil];

	download.fileName = fileName;
	download.fileSize = size.longLongValue;
	download.state = HozonDownloadStateFinished;
	download.parts = @[];
	[_activities removeObjectForKey:download.identifier];
	// Saved first, so that closing Safari in between doesn't lose the video.
	[_store saveDownload:download];
	[_store deletePartsOfDownload:download];
	[self postChange];
	[NSNotificationCenter.defaultCenter postNotificationName:HozonDownloadDidEndNotification object:download];
}

- (void)postChange {
	[NSNotificationCenter.defaultCenter postNotificationName:HozonDownloadsDidChangeNotification object:self];
}

- (void)updateProgressOfDownload:(HozonDownload *)download {
	HozonDownloadActivity *activity = [self activityForDownload:download];

	long long received = activity.arrivedBytes;
	for (NSNumber *bytes in activity.runningBytes.allValues) received += bytes.longLongValue;
	download.receivedBytes = received;

	if (download.stream) {
		download.progress = download.parts.count ? (double)activity.arrived.count / download.parts.count : 0;
	} else if (download.expectedBytes > 0) {
		download.progress = MIN((double)received / download.expectedBytes, 1);
	}
}

- (void)progressDidMoveForDownload:(HozonDownload *)download {
	HozonDownloadActivity *activity = [self activityForDownload:download];
	NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
	NSTimeInterval elapsed = now - activity.lastUpdate;
	if (elapsed < HozonProgressInterval) return;

	[self updateProgressOfDownload:download];

	if (activity.lastUpdate > 0) {
		double speed = MAX(download.receivedBytes - activity.lastBytes, 0) / elapsed;
		download.bytesPerSecond = download.bytesPerSecond > 0 ? download.bytesPerSecond * 0.7 + speed * 0.3 : speed;
	}

	activity.lastUpdate = now;
	activity.lastBytes = download.receivedBytes;
	[NSNotificationCenter.defaultCenter postNotificationName:HozonDownloadDidProgressNotification object:download];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalBytesWritten totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
	NSUInteger index;
	HozonDownload *download = [self downloadForTask:task index:&index];
	if (!download || download.state != HozonDownloadStateDownloading) return;

	BOOL isFirst = download.expectedBytes == 0;
	if (!download.stream && totalBytesExpectedToWrite > 0) download.expectedBytes = totalBytesExpectedToWrite;

	long long freeSpace = isFirst && download.expectedBytes > 0 ? _store.freeSpace : 0;
	if (freeSpace > 0 && download.expectedBytes - totalBytesWritten > freeSpace) {
		[self failDownload:download message:HozonLocalizedString(@"error.no_space", @"There isn't enough space on this device for the video.")];
		return;
	}

	[self activityForDownload:download].runningBytes[@(index)] = @(totalBytesWritten);
	[self progressDidMoveForDownload:download];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
	NSUInteger index;
	HozonDownload *download = [self downloadForTask:task index:&index];
	if (!download || download.state == HozonDownloadStateFinished || download.state == HozonDownloadStateFinishing) return;

	NSInteger status = [task.response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)task.response).statusCode : 200;
	if (status >= 400) return;

	HozonDownloadPart *part = download.parts[index];
	NSURL *destination = [_store partURLForDownload:download index:index];
	NSFileManager *manager = NSFileManager.defaultManager;
	[manager createDirectoryAtURL:destination.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
	[manager removeItemAtURL:destination error:nil];

	if (part.byteLength > 0 && status == 200) {
		// The server ignored the range and sent the whole file.
		NS_VALID_UNTIL_END_OF_SCOPE NSData *whole = [NSData dataWithContentsOfURL:location options:NSDataReadingMappedIfSafe error:nil];
		if ((long long)whole.length - part.byteOffset < part.byteLength) return;

		NSData *range = [NSData dataWithBytesNoCopy:(uint8_t *)whole.bytes + part.byteOffset length:(NSUInteger)part.byteLength freeWhenDone:NO];
		[range writeToURL:destination atomically:YES];
	} else if (![manager moveItemAtURL:location toURL:destination error:nil]) {
		return;
	}

	NSNumber *size;
	if (![destination getResourceValue:&size forKey:NSURLFileSizeKey error:nil]) return;

	HozonDownloadActivity *activity = [self activityForDownload:download];
	if (![activity.arrived containsIndex:index]) activity.arrivedBytes += size.longLongValue;
	[activity.arrived addIndex:index];
	[activity.runningBytes removeObjectForKey:@(index)];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
	NSUInteger index;
	HozonDownload *download = [self downloadForTask:task index:&index];
	if (!download) return;

	HozonDownloadActivity *activity = [self activityForDownload:download];
	NSURLSessionDownloadTask *current = activity.tasks[@(index)];
	if (current && current.taskIdentifier != task.taskIdentifier) return;

	[activity.tasks removeObjectForKey:@(index)];
	if (download.state != HozonDownloadStateDownloading) return;

	if ([activity.arrived containsIndex:index]) {
		[self progressDidMoveForDownload:download];
		[self finishIfComplete:download];
		return;
	}

	[activity.runningBytes removeObjectForKey:@(index)];

	// Also where a download lands after Safari was closed in the app
	// switcher, which cancels everything it had running.
	NSData *resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData];
	if (resumeData && !download.stream) [resumeData writeToURL:[_store resumeDataURLForDownload:download index:index] atomically:YES];

	NSInteger status = [task.response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)task.response).statusCode : 0;
	NSInteger attempts = activity.attempts[@(index)].integerValue + 1;
	activity.attempts[@(index)] = @(attempts);

	BOOL refused = status >= 400 && status < 500 && status != 408 && status != 429;

	if (!refused && attempts < HozonPartMaximumAttempts) {
		NSTimeInterval delay = attempts == 1 ? 0 : attempts * 2;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self continueDownload:download];
		});
		return;
	}

	NSString *message = error.localizedDescription;
	if (status >= 400) message = [NSString stringWithFormat:HozonLocalizedString(@"error.site_refused", @"The site refused the download (error %ld)."), (long)status];
	[self failDownload:download message:message ?: HozonLocalizedString(@"error.unknown", @"Something went wrong with this download.")];
}

- (void)handleBackgroundEventsWithCompletion:(void (^)(void))completion {
	_backgroundEventsCompletion = [completion copy];
	// iOS only reports to a session that exists.
	[self session];
}

- (void)URLSessionDidFinishEventsForBackgroundURLSession:(NSURLSession *)session {
	void (^completion)(void) = _backgroundEventsCompletion;
	_backgroundEventsCompletion = nil;
	if (completion) completion();
}

@end
