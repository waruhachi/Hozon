#import "HozonMediaResolver.h"

// Playlists of the longest films stay well under this.
static NSUInteger const HozonPlaylistMaximumLength = 16 * 1024 * 1024;

@implementation HozonMediaOption

- (NSString *)name {
	return self.height > 0 ? [NSString stringWithFormat:@"%ldp", (long)self.height] : nil;
}

@end

// Reads what's at an address, stopping early when it's a video file.
@interface HozonMediaRequest : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, copy) void (^completion)(NSData *data, NSURLResponse *response, NSError *error);
@property (nonatomic) BOOL readsEverything;
@end

@implementation HozonMediaRequest {
	NSMutableData *_data;
	NSURLResponse *_response;
	BOOL _stopped;
}

- (void)startWithURL:(NSURL *)URL headers:(NSDictionary *)headers {
	_data = [NSMutableData data];

	NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
	configuration.timeoutIntervalForRequest = 20;
	configuration.HTTPShouldSetCookies = NO;

	NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:URL];
	[headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
		[request setValue:value forHTTPHeaderField:name];
	}];

	NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:NSOperationQueue.mainQueue];
	[[session dataTaskWithRequest:request] resume];
	[session finishTasksAndInvalidate];
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
	_response = response;
	NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 200;

	if (status >= 400) {
		_stopped = YES;
		NSString *message = [NSString stringWithFormat:HozonLocalizedString(@"error.site_refused", @"The site refused the download (error %ld)."), (long)status];
		completionHandler(NSURLSessionResponseCancel);
		[self finishWithError:HozonError(message)];
		return;
	}

	completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
	if (_stopped) return;

	[_data appendData:data];
	if (_data.length < 7 || (self.readsEverything && _data.length < HozonPlaylistMaximumLength)) return;

	NSUInteger start = [_data rangeOfData:[@"#EXTM3U" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, MIN(_data.length, 64))].location;
	if (start != NSNotFound && _data.length < HozonPlaylistMaximumLength) return;

	_stopped = YES;
	[task cancel];
	[self finishWithError:nil];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
	if (_stopped) return;

	_stopped = YES;
	[self finishWithError:error];
}

- (void)finishWithError:(NSError *)error {
	void (^completion)(NSData *, NSURLResponse *, NSError *) = self.completion;
	self.completion = nil;
	if (completion) completion(error ? nil : _data, _response, error);
}

@end

@implementation HozonMediaResolver

+ (void)optionsForMedia:(HozonMedia *)media completion:(void (^)(NSArray<HozonMediaOption *> *, NSError *))completion {
	[self tryURLAtIndex:0 media:media single:nil error:nil completion:completion];
}

// A page that only shows a blob: address may have loaded several playlists.
// The one listing the qualities wins; "single" is what to use without one.
+ (void)tryURLAtIndex:(NSUInteger)index media:(HozonMedia *)media single:(HozonMediaOption *)single error:(NSError *)lastError completion:(void (^)(NSArray<HozonMediaOption *> *, NSError *))completion {
	if (index >= MIN(media.URLs.count, (NSUInteger)8)) {
		if (single) {
			completion(@[single], nil);
		} else {
			completion(nil, lastError ?: HozonError(HozonLocalizedString(@"error.no_video", @"There's no video here that Hozon can download.")));
		}
		return;
	}

	HozonMediaRequest *request = [HozonMediaRequest new];
	request.completion = ^(NSData *data, NSURLResponse *response, NSError *error) {
		if (error) {
			[self tryURLAtIndex:index + 1 media:media single:single error:error completion:completion];
			return;
		}

		NSURL *URL = response.URL ?: media.URLs[index];
		NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
		HozonPlaylist *playlist = text ? [[HozonPlaylist alloc] initWithString:text baseURL:URL] : nil;

		if (!playlist) {
			if ([response.MIMEType hasPrefix:@"text/html"]) {
				NSError *webPage = HozonError(HozonLocalizedString(@"error.web_page", @"The site sent a web page instead of the video."));
				[self tryURLAtIndex:index + 1 media:media single:single error:webPage completion:completion];
				return;
			}

			HozonMediaOption *option = [HozonMediaOption new];
			option.URL = media.URLs[index];
			completion(@[option], nil);
			return;
		}

		NSMutableArray<HozonMediaOption *> *options = [NSMutableArray array];
		for (HozonPlaylistVariant *variant in playlist.qualities) {
			HozonMediaOption *option = [HozonMediaOption new];
			option.URL = variant.URL;
			option.audioURL = variant.audioURL;
			option.stream = YES;
			option.height = variant.height;
			option.bandwidth = variant.bandwidth;
			[options addObject:option];
		}

		if (options.count) {
			completion(options, nil);
			return;
		}

		HozonMediaOption *option = [HozonMediaOption new];
		option.URL = URL;
		option.stream = YES;
		[self tryURLAtIndex:index + 1 media:media single:single ?: option error:lastError completion:completion];
	};
	[request startWithURL:media.URLs[index] headers:[media headersForURL:media.URLs[index]]];
}

+ (void)loadURL:(NSURL *)URL media:(HozonMedia *)media completion:(void (^)(NSData *, NSURL *, NSError *))completion {
	HozonMediaRequest *request = [HozonMediaRequest new];
	request.readsEverything = YES;
	request.completion = ^(NSData *data, NSURLResponse *response, NSError *error) {
		completion(data, response.URL ?: URL, error);
	};
	[request startWithURL:URL headers:[media headersForURL:URL]];
}

@end
