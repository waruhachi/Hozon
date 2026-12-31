#import <UIKit/UIKit.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "../HozonMedia/HozonMedia.h"

@interface HozonPhotosSaver : NSObject

+ (BOOL)canSaveVideoAtURL:(NSURL *)URL;
+ (void)saveVideoAtURL:(NSURL *)URL completion:(void (^)(NSError *error))completion;

@end
