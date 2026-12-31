#import "HozonRootListController.h"

@implementation HozonRootListController

- (NSArray *)specifiers {
	if (!_specifiers) {
		_specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
		HozonLocalizeSpecifiers(_specifiers);
	}

	return _specifiers;
}

@end
