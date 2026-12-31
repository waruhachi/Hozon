#import "HozonPresenter.h"

static NSTimeInterval const HozonDismissalInterval = 0.1;
static NSInteger const HozonDismissalMaximumChecks = 20;

@implementation HozonPresenter

+ (void)start {
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(downloadDidEnd:) name:HozonDownloadDidEndNotification object:nil];
}

+ (UIWindowScene *)frontScene {
	for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
		if ([scene isKindOfClass:UIWindowScene.class] && scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
	}

	return nil;
}

// The window the user is looking at: fullscreen video has one of its own.
+ (UIWindow *)frontWindowInScene:(UIWindowScene *)scene {
	UIWindow *front;

	for (UIWindow *window in scene.windows) {
		// The keyboard's windows are always there and have nothing to present on.
		BOOL isKeyboard = [window isKindOfClass:NSClassFromString(@"UITextEffectsWindow")] || [window isKindOfClass:NSClassFromString(@"UIRemoteKeyboardWindow")];
		if (window.hidden || window.alpha == 0 || !window.rootViewController || isKeyboard) continue;

		if (!front || window.windowLevel >= front.windowLevel) front = window;
	}

	return front;
}

// Waits for the share sheet to be gone when that's where this began.
+ (void)withFrontControllerInScene:(UIWindowScene *)scene checks:(NSInteger)checks perform:(void (^)(UIViewController *controller))perform {
	UIViewController *controller = [self frontWindowInScene:scene].rootViewController;
	while (controller.presentedViewController) controller = controller.presentedViewController;
	if (!controller) return;

	BOOL isLeaving = controller.beingDismissed || [controller isKindOfClass:UIActivityViewController.class];
	if (isLeaving && checks > 0) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(HozonDismissalInterval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self withFrontControllerInScene:scene checks:checks - 1 perform:perform];
		});
		return;
	}

	perform(controller);
}

+ (void)showBannerInScene:(UIWindowScene *)scene symbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail opensDownloads:(BOOL)opensDownloads {
	void (^action)(void) = ^{
		[self showDownloadsInScene:scene];
	};

	[HozonBanner showInWindow:[self frontWindowInScene:scene] symbol:symbol title:title detail:detail busy:NO action:opensDownloads ? action : nil];
}

+ (void)showError:(NSError *)error inScene:(UIWindowScene *)scene {
	[UINotificationFeedbackGenerator.new notificationOccurred:UINotificationFeedbackTypeError];
	[self showBannerInScene:scene symbol:@"exclamationmark.triangle.fill" title:HozonLocalizedString(@"banner.cant_download", @"Can't Download This Video") detail:error.localizedDescription opensDownloads:NO];
}

+ (void)downloadVideoInScene:(UIWindowScene *)scene {
	scene = scene ?: [self frontScene];
	[HozonBanner showInWindow:[self frontWindowInScene:scene] symbol:nil title:HozonLocalizedString(@"banner.looking", @"Looking for the Video") detail:nil busy:YES action:nil];

	[HozonMediaFinder findMediaInScene:scene
							completion:^(HozonMedia *media, NSError *error) {
								if (error) {
									[self showError:error inScene:scene];
									return;
								}

								[HozonMediaResolver optionsForMedia:media
														 completion:^(NSArray<HozonMediaOption *> *options, NSError *optionsError) {
															 if (optionsError) {
																 [self showError:optionsError inScene:scene];
																 return;
															 }

															 [self chooseFromOptions:options media:media scene:scene];
														 }];
							}];
}

+ (void)chooseFromOptions:(NSArray<HozonMediaOption *> *)options media:(HozonMedia *)media scene:(UIWindowScene *)scene {
	NSString *quality = HozonPreferences.quality;

	if (options.count == 1 || [quality isEqualToString:HozonQualityBest]) {
		[self startOption:options.firstObject media:media scene:scene];
		return;
	}
	if ([quality isEqualToString:HozonQualitySmallest]) {
		[self startOption:options.lastObject media:media scene:scene];
		return;
	}

	[HozonBanner dismiss];
	[self withFrontControllerInScene:scene
							  checks:HozonDismissalMaximumChecks
							 perform:^(UIViewController *controller) {
								 UIAlertController *sheet = [UIAlertController alertControllerWithTitle:HozonLocalizedString(@"quality.title", @"Choose a Quality") message:nil preferredStyle:UIAlertControllerStyleActionSheet];

								 for (HozonMediaOption *option in options) {
									 [sheet addAction:[UIAlertAction actionWithTitle:option.name ?: HozonLocalizedString(@"quality.unknown", @"Unknown") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
										 [self startOption:option media:media scene:scene];
									 }]];
								 }
								 [sheet addAction:[UIAlertAction actionWithTitle:HozonLocalizedString(@"action.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];

								 // iPad shows it as a popover, which needs a place to be.
								 UIPopoverPresentationController *popover = sheet.popoverPresentationController;
								 CGRect bounds = controller.view.bounds;
								 popover.sourceView = controller.view;
								 popover.sourceRect = CGRectMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds), 0, 0);
								 popover.permittedArrowDirections = 0;

								 [controller presentViewController:sheet animated:YES completion:nil];
							 }];
}

+ (void)startOption:(HozonMediaOption *)option media:(HozonMedia *)media scene:(UIWindowScene *)scene {
	HozonDownloadManager *manager = HozonDownloadManager.sharedManager;

	HozonDownload *running = [manager activeDownloadForURL:option.URL];
	if (running) {
		[self showBannerInScene:scene symbol:@"arrow.down.circle.fill" title:HozonLocalizedString(@"banner.already", @"Already Downloading") detail:running.title opensDownloads:YES];
		return;
	}

	[manager startOption:option
				   media:media
		allowsMobileData:HozonPreferences.allowsMobileData
			  completion:^(HozonDownload *download, NSError *error) {
				  if (error) {
					  [self showError:error inScene:scene];
					  return;
				  }

				  [UINotificationFeedbackGenerator.new notificationOccurred:UINotificationFeedbackTypeSuccess];
				  [self showBannerInScene:scene symbol:@"arrow.down.circle.fill" title:HozonLocalizedString(@"banner.started", @"Downloading") detail:download.title opensDownloads:YES];
			  }];
}

+ (void)showDownloadsInScene:(UIWindowScene *)scene {
	scene = scene ?: [self frontScene];
	[self withFrontControllerInScene:scene
							  checks:HozonDismissalMaximumChecks
							 perform:^(UIViewController *controller) {
								 if ([controller isKindOfClass:HozonDownloadsNavigationController.class]) return;

								 [controller presentViewController:[HozonDownloadsNavigationController new] animated:YES completion:nil];
							 }];
}

+ (void)downloadDidEnd:(NSNotification *)notification {
	HozonDownload *download = notification.object;
	UIWindowScene *scene = [self frontScene];
	BOOL failed = download.state == HozonDownloadStateFailed;

	if (!failed && HozonPreferences.savesToPhotos) {
		[HozonPhotosSaver saveVideoAtURL:[HozonDownloadManager.sharedManager.store fileURLForDownload:download]
							  completion:^(NSError *error) {
								  if (error) [self showBannerInScene:[self frontScene] symbol:@"exclamationmark.triangle.fill" title:HozonLocalizedString(@"banner.photos_failed", @"Couldn't Save to Photos") detail:error.localizedDescription opensDownloads:YES];
							  }];
	}

	// The downloads list shows it already.
	UIViewController *controller = [self frontWindowInScene:scene].rootViewController;
	while (controller.presentedViewController) controller = controller.presentedViewController;
	if ([controller isKindOfClass:HozonDownloadsNavigationController.class]) return;

	if (failed) {
		[self showBannerInScene:scene symbol:@"exclamationmark.triangle.fill" title:HozonLocalizedString(@"banner.failed", @"Download Failed") detail:download.errorMessage opensDownloads:YES];
	} else {
		[self showBannerInScene:scene symbol:@"checkmark.circle.fill" title:HozonLocalizedString(@"banner.finished", @"Download Finished") detail:download.title opensDownloads:YES];
	}
}

@end
