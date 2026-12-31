#import <Foundation/Foundation.h>
#import <roothide.h>

#import "../../Shared/HozonSettings.h"

// What's set in the Settings app, read fresh each time so changes apply
// without reopening Safari.
@interface HozonPreferences : NSObject
@property (class, nonatomic, readonly) BOOL enabled;
@property (class, nonatomic, readonly) NSString *quality;
@property (class, nonatomic, readonly) BOOL savesToPhotos;
@property (class, nonatomic, readonly) BOOL allowsMobileData;
@end
