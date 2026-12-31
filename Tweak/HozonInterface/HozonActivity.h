#import <UIKit/UIKit.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "HozonPresenter.h"

@interface HozonActivity : UIActivity

+ (NSArray<HozonActivity *> *)activitiesForSheet:(UIViewController *)sheet;

@end
