#import "HozonMediaFinder.h"

// Runs in every frame, in a content world of its own so the page can't see or
// change it.
static NSString *const HozonFinderScript =
	@"(() => {"
	 "	const players = [];"
	 "	const collect = root => {"
	 "		for (const element of root.querySelectorAll('*')) {"
	 "			if (element instanceof HTMLMediaElement) players.push(element);"
	 "			if (element.shadowRoot) collect(element.shadowRoot);"
	 "		}"
	 "	};"
	 "	collect(document);"
	 "	const streams = performance.getEntriesByType('resource').map(entry => entry.name).filter(name => /\\.m3u8(\\?|#|$)/i.test(name));"
	 "	let best = null;"
	 "	for (const player of players) {"
	 "		const source = player.querySelector('source');"
	 "		const address = player.currentSrc || player.src || (source ? source.src : '');"
	 "		const direct = /^https?:/i.test(address);"
	 "		if (!direct && !streams.length) continue;"
	 "		const mode = player.webkitPresentationMode;"
	 "		const outer = document.fullscreenElement || document.webkitFullscreenElement;"
	 "		const fullscreen = player.webkitDisplayingFullscreen || (mode && mode !== 'inline') || (outer && outer.contains(player));"
	 "		const area = player.clientWidth * player.clientHeight;"
	 "		const playing = !player.paused && !player.ended;"
	 "		const score = (fullscreen ? 1e10 : 0) + (playing ? 1e9 : 0) + area;"
	 "		if (best && best.score >= score) continue;"
	 "		best = { score, addresses: direct ? [address] : streams, page: location.href, agent: navigator.userAgent };"
	 "	}"
	 "	return best;"
	 "})()";

static void HozonCollectWebViews(UIView *view, NSMutableArray<WKWebView *> *webViews) {
	if (view.hidden) return;

	if ([view isKindOfClass:WKWebView.class]) {
		[webViews addObject:(WKWebView *)view];
		return;
	}

	for (UIView *subview in view.subviews) HozonCollectWebViews(subview, webViews);
}

static void HozonCollectFrames(_WKFrameTreeNode *node, NSMutableArray<WKFrameInfo *> *frames) {
	// Before iOS 16 the node is the frame's info itself.
	WKFrameInfo *info = [node respondsToSelector:@selector(info)] ? node.info : (WKFrameInfo *)node;
	if (info) [frames addObject:info];

	for (_WKFrameTreeNode *child in node.childFrames) HozonCollectFrames(child, frames);
}

@implementation HozonMediaFinder

+ (void)findMediaInScene:(UIWindowScene *)scene completion:(void (^)(HozonMedia *, NSError *))completion {
	NSMutableArray<WKWebView *> *webViews = [NSMutableArray array];
	for (UIWindow *window in scene.windows) HozonCollectWebViews(window, webViews);

	dispatch_group_t group = dispatch_group_create();
	__block NSDictionary *best;
	__block WKWebView *bestWebView;

	for (WKWebView *webView in webViews) {
		dispatch_group_enter(group);
		[self searchWebView:webView
				 completion:^(NSDictionary *found) {
					 if ([found[@"score"] doubleValue] > [best[@"score"] doubleValue] || (found && !best)) {
						 best = found;
						 bestWebView = webView;
					 }

					 dispatch_group_leave(group);
				 }];
	}

	dispatch_group_notify(group, dispatch_get_main_queue(), ^{
		if (!best) {
			completion(nil, HozonError(HozonLocalizedString(@"error.no_video", @"There's no video here that Hozon can download.")));
			return;
		}

		[self mediaFromResult:best webView:bestWebView completion:completion];
	});
}

+ (void)searchWebView:(WKWebView *)webView completion:(void (^)(NSDictionary *))completion {
	WKContentWorld *world = [WKContentWorld worldWithName:@"Hozon"];

	void (^search)(NSArray *) = ^(NSArray *frames) {
		dispatch_group_t group = dispatch_group_create();
		__block NSDictionary *best;

		for (id frame in frames) {
			dispatch_group_enter(group);
			[webView evaluateJavaScript:HozonFinderScript
								inFrame:frame == NSNull.null ? nil : frame
						 inContentWorld:world
					  completionHandler:^(id result, NSError *error) {
						  if ([result isKindOfClass:NSDictionary.class] && [result[@"score"] doubleValue] >= [best[@"score"] doubleValue]) best = result;

						  dispatch_group_leave(group);
					  }];
		}

		dispatch_group_notify(group, dispatch_get_main_queue(), ^{
			completion(best);
		});
	};

	if (![webView respondsToSelector:@selector(_frames:)]) {
		search(@[NSNull.null]);
		return;
	}

	[webView _frames:^(_WKFrameTreeNode *mainFrame) {
		NSMutableArray *frames = [NSMutableArray array];
		if (mainFrame) HozonCollectFrames(mainFrame, frames);

		search(frames.count ? frames : @[NSNull.null]);
	}];
}

+ (void)mediaFromResult:(NSDictionary *)result webView:(WKWebView *)webView completion:(void (^)(HozonMedia *, NSError *))completion {
	NSMutableOrderedSet<NSURL *> *URLs = [NSMutableOrderedSet orderedSet];
	for (NSString *address in result[@"addresses"]) {
		NSURL *URL = [address isKindOfClass:NSString.class] ? [NSURL URLWithString:address] : nil;
		if (URL) [URLs addObject:URL];
	}

	HozonMedia *media = [HozonMedia new];
	media.URLs = URLs.array;
	media.title = webView.title.length ? webView.title : webView.URL.host;
	media.pageURL = webView.URL;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	NSURL *framePage = [NSURL URLWithString:result[@"page"] ?: @""];

	if (framePage.host) {
		// What a page's own requests carry to other sites by default.
		NSString *port = framePage.port ? [NSString stringWithFormat:@":%@", framePage.port] : @"";
		headers[@"Referer"] = [NSString stringWithFormat:@"%@://%@%@/", framePage.scheme, framePage.host, port];
	}
	if ([result[@"agent"] length]) headers[@"User-Agent"] = result[@"agent"];
	media.headers = headers;

	[webView.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
		media.cookies = cookies;
		completion(media, nil);
	}];
}

@end
