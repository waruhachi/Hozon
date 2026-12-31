#import "HozonLocalizeSpecifiers.h"

static NSString *HozonLocalizedProperty(PSSpecifier *specifier, NSString *property) {
	NSString *text = [specifier propertyForKey:property];
	NSString *key = [specifier propertyForKey:[property stringByAppendingString:@"Key"]];
	if (![text isKindOfClass:NSString.class] || ![key isKindOfClass:NSString.class]) return nil;

	return HozonLocalizedString(key, text);
}

void HozonLocalizeSpecifiers(NSArray<PSSpecifier *> *specifiers) {
	for (PSSpecifier *specifier in specifiers) {
		NSString *label = HozonLocalizedProperty(specifier, @"label");

		if (label) {
			specifier.name = label;
			[specifier setProperty:label forKey:@"label"];
		}

		NSArray *titles = [specifier propertyForKey:@"validTitles"];
		NSArray *keys = [specifier propertyForKey:@"validTitlesKeys"];

		if ([titles isKindOfClass:NSArray.class] && [keys isKindOfClass:NSArray.class] && titles.count == keys.count && specifier.titleDictionary) {
			NSMutableDictionary *localized = [NSMutableDictionary dictionary];
			[specifier.titleDictionary enumerateKeysAndObjectsUsingBlock:^(id value, NSString *title, BOOL *stop) {
				NSUInteger index = [titles indexOfObject:title];
				localized[value] = index == NSNotFound ? title : HozonLocalizedString(keys[index], title);
			}];

			specifier.titleDictionary = localized;
		}
	}
}
