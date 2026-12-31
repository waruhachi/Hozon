#import "HozonActivity.h"

@implementation HozonActivity {
	NSString *_type;
	NSString *_title;
	NSString *_symbol;
	void (^_handler)(UIWindowScene *scene);
	__weak UIViewController *_sheet;
	__weak UIWindowScene *_scene;
}

+ (NSArray<HozonActivity *> *)activitiesForSheet:(UIViewController *)sheet {
	HozonActivity *download = [[self alloc] initWithType:@"moe.waru.hozon.download" title:HozonLocalizedString(@"share.download", @"Download Video") symbol:@"arrow.down.circle" sheet:sheet];
	download->_handler = ^(UIWindowScene *scene) {
		[HozonPresenter downloadVideoInScene:scene];
	};

	HozonActivity *downloads = [[self alloc] initWithType:@"moe.waru.hozon.downloads" title:HozonLocalizedString(@"share.downloads", @"Video Downloads") symbol:@"list.and.film" sheet:sheet];
	downloads->_handler = ^(UIWindowScene *scene) {
		[HozonPresenter showDownloadsInScene:scene];
	};

	return @[download, downloads];
}

- (instancetype)initWithType:(NSString *)type title:(NSString *)title symbol:(NSString *)symbol sheet:(UIViewController *)sheet {
	if ((self = [super init])) {
		_type = type;
		_title = title;
		_symbol = symbol;
		_sheet = sheet;
	}

	return self;
}

+ (UIActivityCategory)activityCategory {
	return UIActivityCategoryAction;
}

- (UIActivityType)activityType {
	return _type;
}

- (NSString *)activityTitle {
	return _title;
}

- (UIImage *)activityImage {
	UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleBody scale:UIImageSymbolScaleLarge];
	return [UIImage systemImageNamed:_symbol withConfiguration:configuration];
}

- (BOOL)canPerformWithActivityItems:(NSArray *)activityItems {
	return YES;
}

// The sheet may be off the screen by the time this is performed.
- (void)prepareWithActivityItems:(NSArray *)activityItems {
	_scene = _sheet.viewIfLoaded.window.windowScene;
}

- (void)performActivity {
	[self activityDidFinish:YES];

	if (_handler) _handler(_scene);
}

@end
