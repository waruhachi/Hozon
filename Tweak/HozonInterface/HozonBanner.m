#import "HozonBanner.h"

static NSTimeInterval const HozonBannerDuration = 3.5;
static CGFloat const HozonBannerMaximumWidth = 420;

@implementation HozonBanner {
	void (^_action)(void);
	NSLayoutConstraint *_hiddenConstraint;
	NSLayoutConstraint *_shownConstraint;
}

static __weak HozonBanner *HozonCurrentBanner;

+ (void)showInWindow:(UIWindow *)window symbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail busy:(BOOL)busy action:(void (^)(void))action {
	[self dismiss];
	if (!window) return;

	HozonBanner *banner = [[HozonBanner alloc] initWithSymbol:symbol title:title detail:detail busy:busy action:action];
	HozonCurrentBanner = banner;
	[banner presentInWindow:window];

	NSString *announcement = detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title;
	UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, announcement);

	if (busy) return;

	__weak HozonBanner *weakBanner = banner;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(HozonBannerDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		[weakBanner hide];
	});
}

+ (void)dismiss {
	[HozonCurrentBanner hide];
	HozonCurrentBanner = nil;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail busy:(BOOL)busy action:(void (^)(void))action {
	if ((self = [super initWithFrame:CGRectZero])) {
		_action = [action copy];
		self.translatesAutoresizingMaskIntoConstraints = NO;
		self.layer.shadowOpacity = 0.15;
		self.layer.shadowRadius = 12;
		self.layer.shadowOffset = CGSizeMake(0, 4);

		UIVisualEffectView *background = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
		background.translatesAutoresizingMaskIntoConstraints = NO;
		background.clipsToBounds = YES;
		background.layer.cornerRadius = 18;
		background.layer.cornerCurve = kCACornerCurveContinuous;
		[self addSubview:background];

		UIStackView *labels = [[UIStackView alloc] initWithArrangedSubviews:@[[self labelWithText:title style:UIFontTextStyleSubheadline weight:UIFontWeightSemibold color:UIColor.labelColor]]];
		labels.axis = UILayoutConstraintAxisVertical;
		if (detail.length) [labels addArrangedSubview:[self labelWithText:detail style:UIFontTextStyleFootnote weight:UIFontWeightRegular color:UIColor.secondaryLabelColor]];

		UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[[self iconWithSymbol:symbol busy:busy], labels]];
		content.translatesAutoresizingMaskIntoConstraints = NO;
		content.alignment = UIStackViewAlignmentCenter;
		content.spacing = 12;
		[background.contentView addSubview:content];

		[NSLayoutConstraint activateConstraints:@[
			[background.topAnchor constraintEqualToAnchor:self.topAnchor],
			[background.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
			[background.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
			[background.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
			[content.topAnchor constraintEqualToAnchor:background.contentView.topAnchor constant:12],
			[content.bottomAnchor constraintEqualToAnchor:background.contentView.bottomAnchor constant:-12],
			[content.leadingAnchor constraintEqualToAnchor:background.contentView.leadingAnchor constant:16],
			[content.trailingAnchor constraintEqualToAnchor:background.contentView.trailingAnchor constant:-20],
		]];

		[self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
		UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(hide)];
		swipe.direction = UISwipeGestureRecognizerDirectionUp;
		[self addGestureRecognizer:swipe];

		self.isAccessibilityElement = YES;
		self.accessibilityLabel = detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title;
		self.accessibilityTraits = action ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
	}

	return self;
}

- (UILabel *)labelWithText:(NSString *)text style:(UIFontTextStyle)style weight:(UIFontWeight)weight color:(UIColor *)color {
	UILabel *label = [UILabel new];
	UIFont *font = [UIFont systemFontOfSize:[UIFont preferredFontForTextStyle:style].pointSize weight:weight];
	label.font = font;
	label.text = text;
	label.textColor = color;
	label.numberOfLines = 2;
	label.lineBreakMode = NSLineBreakByTruncatingTail;

	return label;
}

- (UIView *)iconWithSymbol:(NSString *)symbol busy:(BOOL)busy {
	UIView *icon;

	if (busy) {
		UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
		[spinner startAnimating];
		icon = spinner;
	} else {
		UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold];
		icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:configuration]];
	}

	[icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
	[icon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

	return icon;
}

- (void)presentInWindow:(UIWindow *)window {
	[window addSubview:self];

	_hiddenConstraint = [self.bottomAnchor constraintEqualToAnchor:window.topAnchor constant:-20];
	_shownConstraint = [self.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:8];
	_hiddenConstraint.active = YES;

	NSLayoutConstraint *width = [self.widthAnchor constraintLessThanOrEqualToConstant:HozonBannerMaximumWidth];
	[NSLayoutConstraint activateConstraints:@[
		width,
		[self.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
		[self.leadingAnchor constraintGreaterThanOrEqualToAnchor:window.safeAreaLayoutGuide.leadingAnchor constant:16],
	]];
	[window layoutIfNeeded];

	_hiddenConstraint.active = NO;
	_shownConstraint.active = YES;
	[self animate:^{
		[window layoutIfNeeded];
	}
		completion:nil];
}

- (void)hide {
	if (!self.superview || !_shownConstraint.active) return;

	UIView *window = self.superview;
	_shownConstraint.active = NO;
	_hiddenConstraint.active = YES;
	[self animate:^{
		[window layoutIfNeeded];
	}
		completion:^{
			[self removeFromSuperview];
		}];
}

- (void)animate:(void (^)(void))animations completion:(void (^)(void))completion {
	[UIView animateWithDuration:0.45
						  delay:0
		 usingSpringWithDamping:0.85
		  initialSpringVelocity:0
						options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
					 animations:animations
					 completion:^(BOOL finished) {
						 if (completion) completion();
					 }];
}

- (void)tapped {
	[self hide];
	if (_action) _action();
}

@end
