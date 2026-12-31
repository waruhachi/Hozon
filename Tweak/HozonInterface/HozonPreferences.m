#import "HozonPreferences.h"

static NSDictionary *HozonLoadPreferences(void) {
	NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", HozonSettingsDomain];

	// Some rootless jailbreaks keep tweak settings with their own files.
	return [NSDictionary dictionaryWithContentsOfFile:jbroot(path)] ?: [NSDictionary dictionaryWithContentsOfFile:path];
}

static BOOL HozonBoolPreference(NSString *key, BOOL fallback) {
	id value = HozonLoadPreferences()[key];
	return [value isKindOfClass:NSNumber.class] ? [value boolValue] : fallback;
}

@implementation HozonPreferences

+ (BOOL)enabled {
	return HozonBoolPreference(HozonSettingEnabled, YES);
}

+ (NSString *)quality {
	id value = HozonLoadPreferences()[HozonSettingQuality];
	return [value isKindOfClass:NSString.class] ? value : HozonQualityAsk;
}

+ (BOOL)savesToPhotos {
	return HozonBoolPreference(HozonSettingSaveToPhotos, NO);
}

+ (BOOL)allowsMobileData {
	return HozonBoolPreference(HozonSettingMobileData, YES);
}

@end
