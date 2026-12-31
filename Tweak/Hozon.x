#import "Hozon.h"

static AVControlItem *HozonDownloadItem(AVPlayerViewController *player) {
	__weak AVPlayerViewController *weakPlayer = player;

	AVControlItem *item = [[%c(AVControlItem) alloc] initWithTitle:HozonLocalizedString(@"player.download", @"Download") type:0];
	item.image = [UIImage systemImageNamed:@"arrow.down.circle"];
	item.action = ^{
		[HozonPresenter downloadVideoInScene:weakPlayer.viewIfLoaded.window.windowScene];
	};

	return item;
}

// Safari's sandbox keeps it away from the settings otherwise.
static void HozonAllowReadingSettings(void) {
	void *library = dlopen(jbroot(@"/usr/lib/libsandy.dylib").fileSystemRepresentation, RTLD_LAZY);
	int (*applyProfile)(const char *) = library ? (int (*)(const char *))dlsym(library, "libSandy_applyProfile") : NULL;

	if (applyProfile) applyProfile("Hozon");
}

%group Player

%hook AVPlayerViewController

// Only web pages' videos are made this way.
- (id)initWithPlayerLayerView:(id)view {
	AVPlayerViewController *player = %orig;
	if (player && HozonPreferences.enabled) player.customControlItems = @[HozonDownloadItem(player)];

	return player;
}

%end

%end

%group ShareSheet

%hook _SFActivityViewController

- (id)initWithActivityItemProviderCollection:(id)collection applicationActivities:(NSArray *)activities sharingURL:(NSURL *)sharingURL sourceURL:(NSURL *)sourceURL {
	// Sheets for links and pictures aren't about the page.
	if (![self isKindOfClass:%c(ActionPanel)] || !HozonPreferences.enabled) return %orig;

	NSArray *added = [HozonActivity activitiesForSheet:self];
	return %orig(collection, [added arrayByAddingObjectsFromArray:activities ?: @[]], sharingURL, sourceURL);
}

%end

%end

%group BackgroundEvents

%hook Application

- (void)application:(UIApplication *)application handleEventsForBackgroundURLSession:(NSString *)identifier completionHandler:(void (^)(void))completion {
	if (![identifier isEqualToString:HozonBackgroundSessionIdentifier]) {
		%orig;
		return;
	}

	[HozonDownloadManager.sharedManager handleBackgroundEventsWithCompletion:completion];
}

%end

%end

%group AddedBackgroundEvents

%hook Application

%new(v@:@@@?)
- (void)application:(UIApplication *)application handleEventsForBackgroundURLSession:(NSString *)identifier completionHandler:(void (^)(void))completion {
	if ([identifier isEqualToString:HozonBackgroundSessionIdentifier]) {
		[HozonDownloadManager.sharedManager handleBackgroundEventsWithCompletion:completion];
	} else {
		completion();
	}
}

%end

%end

%ctor {
	HozonAllowReadingSettings();

	if ([%c(AVPlayerViewController) instancesRespondToSelector:@selector(initWithPlayerLayerView:)]) %init(Player);
	%init(ShareSheet);

	if ([%c(Application) instancesRespondToSelector:@selector(application:handleEventsForBackgroundURLSession:completionHandler:)]) {
		%init(BackgroundEvents);
	} else {
		%init(AddedBackgroundEvents);
	}

	// Picks up downloads that went on while Safari was closed.
	[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
													object:nil
													 queue:NSOperationQueue.mainQueue
												usingBlock:^(NSNotification *notification) {
													[HozonPresenter start];
													[HozonDownloadManager sharedManager];
												}];
}
