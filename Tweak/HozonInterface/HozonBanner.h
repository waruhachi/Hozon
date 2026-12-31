#import <UIKit/UIKit.h>

@interface HozonBanner : UIView

// Takes the place of the one already showing. Stays until replaced when it's
// for something still going on.
+ (void)showInWindow:(UIWindow *)window symbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail busy:(BOOL)busy action:(void (^)(void))action;
+ (void)dismiss;

@end
