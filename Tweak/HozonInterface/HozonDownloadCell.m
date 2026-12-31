#import "HozonDownloadCell.h"

static CGFloat const HozonThumbnailWidth = 88;
static CGFloat const HozonThumbnailHeight = 50;

static NSString *HozonSizeString(long long bytes) {
	return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

@implementation HozonDownloadCell {
	UIImageView *_thumbnail;
	UIImageView *_placeholder;
	UILabel *_title;
	UILabel *_detail;
	UIProgressView *_progress;
	UIButton *_button;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
		_thumbnail = [UIImageView new];
		_thumbnail.translatesAutoresizingMaskIntoConstraints = NO;
		_thumbnail.contentMode = UIViewContentModeScaleAspectFill;
		_thumbnail.clipsToBounds = YES;
		_thumbnail.backgroundColor = UIColor.tertiarySystemFillColor;
		_thumbnail.layer.cornerRadius = 8;
		_thumbnail.layer.cornerCurve = kCACornerCurveContinuous;

		_placeholder = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"film"]];
		_placeholder.translatesAutoresizingMaskIntoConstraints = NO;
		_placeholder.tintColor = UIColor.tertiaryLabelColor;
		[_thumbnail addSubview:_placeholder];

		_title = [UILabel new];
		_title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
		_title.adjustsFontForContentSizeCategory = YES;
		_title.numberOfLines = 2;

		_detail = [UILabel new];
		_detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
		_detail.adjustsFontForContentSizeCategory = YES;
		_detail.textColor = UIColor.secondaryLabelColor;
		_detail.numberOfLines = 0;

		_progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];

		_button = [UIButton buttonWithType:UIButtonTypeSystem];
		_button.frame = CGRectMake(0, 0, 44, 44);
		[_button addTarget:self action:@selector(buttonTapped) forControlEvents:UIControlEventTouchUpInside];

		UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[_title, _progress, _detail]];
		texts.axis = UILayoutConstraintAxisVertical;
		texts.spacing = 4;

		UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[_thumbnail, texts]];
		content.translatesAutoresizingMaskIntoConstraints = NO;
		content.alignment = UIStackViewAlignmentCenter;
		content.spacing = 12;
		[self.contentView addSubview:content];

		UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
		[NSLayoutConstraint activateConstraints:@[
			[_thumbnail.widthAnchor constraintEqualToConstant:HozonThumbnailWidth],
			[_thumbnail.heightAnchor constraintEqualToConstant:HozonThumbnailHeight],
			[_placeholder.centerXAnchor constraintEqualToAnchor:_thumbnail.centerXAnchor],
			[_placeholder.centerYAnchor constraintEqualToAnchor:_thumbnail.centerYAnchor],
			[content.topAnchor constraintEqualToAnchor:margins.topAnchor],
			[content.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor],
			[content.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
			[content.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
		]];
	}

	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.buttonAction = nil;
}

- (void)buttonTapped {
	if (self.buttonAction) self.buttonAction();
}

- (void)showDownload:(HozonDownload *)download thumbnail:(UIImage *)thumbnail {
	_title.text = download.title;
	_thumbnail.image = thumbnail;
	_placeholder.hidden = thumbnail != nil;

	BOOL opens = download.state == HozonDownloadStateFinished;
	self.selectionStyle = opens ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
	self.accessibilityTraits = opens ? UIAccessibilityTraitButton : UIAccessibilityTraitNone;

	NSString *symbol;
	NSString *label;
	switch (download.state) {
		case HozonDownloadStateDownloading:
			symbol = @"pause.circle.fill";
			label = HozonLocalizedString(@"action.pause", @"Pause");
			break;
		case HozonDownloadStatePaused:
			symbol = @"play.circle.fill";
			label = HozonLocalizedString(@"action.resume", @"Resume");
			break;
		case HozonDownloadStateFailed:
			symbol = @"arrow.clockwise.circle.fill";
			label = HozonLocalizedString(@"action.retry", @"Try Again");
			break;
		default:
			break;
	}

	UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:26];
	[_button setImage:symbol ? [UIImage systemImageNamed:symbol withConfiguration:configuration] : nil forState:UIControlStateNormal];
	_button.accessibilityLabel = label;
	self.accessoryView = symbol ? _button : nil;

	[self updateProgressOfDownload:download];
}

- (void)updateProgressOfDownload:(HozonDownload *)download {
	BOOL showsProgress = download.state == HozonDownloadStateDownloading || download.state == HozonDownloadStatePaused;
	_progress.hidden = !showsProgress;
	_progress.progress = (float)download.progress;
	_detail.text = [self detailOfDownload:download];
	_detail.textColor = download.state == HozonDownloadStateFailed ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
}

- (NSString *)detailOfDownload:(HozonDownload *)download {
	NSMutableArray<NSString *> *details = [NSMutableArray array];

	switch (download.state) {
		case HozonDownloadStateFailed:
			return download.errorMessage ?: HozonLocalizedString(@"error.unknown", @"Something went wrong with this download.");
		case HozonDownloadStateFinishing:
			return HozonLocalizedString(@"state.finishing", @"Finishing");
		case HozonDownloadStateFinished:
			if (download.quality) [details addObject:download.quality];
			[details addObject:HozonSizeString(download.fileSize)];
			[details addObject:[NSDateFormatter localizedStringFromDate:download.created dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle]];
			break;
		case HozonDownloadStatePaused:
			[details addObject:HozonLocalizedString(@"state.paused", @"Paused")];
			[details addObject:HozonSizeString(download.receivedBytes)];
			break;
		case HozonDownloadStateDownloading:
			if (download.receivedBytes == 0) return HozonLocalizedString(@"state.waiting", @"Waiting");

			if (download.expectedBytes > 0) {
				[details addObject:[NSString stringWithFormat:HozonLocalizedString(@"state.size_of_size", @"%1$@ of %2$@"), HozonSizeString(download.receivedBytes), HozonSizeString(download.expectedBytes)]];
			} else {
				[details addObject:HozonSizeString(download.receivedBytes)];
			}
			if (download.bytesPerSecond > 0) [details addObject:[NSString stringWithFormat:HozonLocalizedString(@"state.per_second", @"%@/s"), HozonSizeString((long long)download.bytesPerSecond)]];
			break;
	}

	return [details componentsJoinedByString:@" · "];
}

@end
