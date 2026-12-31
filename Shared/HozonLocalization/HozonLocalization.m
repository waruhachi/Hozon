#import "HozonLocalization.h"

static NSBundle *HozonLocalizationBundle(void) {
	static NSBundle *bundle;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		bundle = [NSBundle bundleWithPath:jbroot(@"/Library/Tweak Support/Hozon/Localization")];
	});

	return bundle;
}

NSString *HozonLocalizedString(NSString *key, NSString *fallback) {
	NSString *localized = [HozonLocalizationBundle() localizedStringForKey:key value:nil table:nil];
	return localized.length && ![localized isEqualToString:key] ? localized : fallback;
}
