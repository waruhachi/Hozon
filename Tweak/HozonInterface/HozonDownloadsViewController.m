#import "HozonDownloadsViewController.h"

static NSString *const HozonCellIdentifier = @"HozonDownloadCell";

@implementation HozonDownloadsNavigationController

- (instancetype)init {
	return [self initWithRootViewController:[[HozonDownloadsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped]];
}

@end

@implementation HozonDownloadsViewController {
	NSArray<HozonDownload *> *_active;
	NSArray<HozonDownload *> *_finished;
	NSCache<NSString *, UIImage *> *_thumbnails;
}

- (HozonDownloadManager *)manager {
	return HozonDownloadManager.sharedManager;
}

- (void)viewDidLoad {
	[super viewDidLoad];

	_thumbnails = [NSCache new];
	self.title = HozonLocalizedString(@"list.title", @"Video Downloads");
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
	[self.tableView registerClass:HozonDownloadCell.class forCellReuseIdentifier:HozonCellIdentifier];

	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:HozonDownloadsDidChangeNotification object:nil];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(downloadDidProgress:) name:HozonDownloadDidProgressNotification object:nil];
	[self reload];
}

- (void)close {
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)reload {
	NSArray<HozonDownload *> *downloads = self.manager.downloads;
	_active = [downloads filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"state != %d", HozonDownloadStateFinished]];
	_finished = [downloads filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"state == %d", HozonDownloadStateFinished]];

	self.tableView.backgroundView = downloads.count ? nil : [self emptyView];
	[self.tableView reloadData];
}

- (UIView *)emptyView {
	UILabel *label = [UILabel new];
	label.text = HozonLocalizedString(@"list.empty", @"Videos you download in Safari show up here.");
	label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
	label.adjustsFontForContentSizeCategory = YES;
	label.textColor = UIColor.secondaryLabelColor;
	label.textAlignment = NSTextAlignmentCenter;
	label.numberOfLines = 0;
	label.translatesAutoresizingMaskIntoConstraints = NO;

	UIView *view = [UIView new];
	[view addSubview:label];
	[NSLayoutConstraint activateConstraints:@[
		[label.centerYAnchor constraintEqualToAnchor:view.centerYAnchor],
		[label.leadingAnchor constraintEqualToAnchor:view.layoutMarginsGuide.leadingAnchor constant:24],
		[label.trailingAnchor constraintEqualToAnchor:view.layoutMarginsGuide.trailingAnchor constant:-24],
	]];

	return view;
}

- (void)downloadDidProgress:(NSNotification *)notification {
	NSUInteger row = [_active indexOfObjectIdenticalTo:notification.object];
	if (row == NSNotFound) return;

	HozonDownloadCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)row inSection:0]];
	[cell updateProgressOfDownload:notification.object];
}

- (NSArray<HozonDownload *> *)downloadsInSection:(NSInteger)section {
	return section == 0 ? _active : _finished;
}

- (HozonDownload *)downloadAtIndexPath:(NSIndexPath *)indexPath {
	NSArray<HozonDownload *> *downloads = [self downloadsInSection:indexPath.section];
	return (NSUInteger)indexPath.row < downloads.count ? downloads[(NSUInteger)indexPath.row] : nil;
}

- (UIImage *)thumbnailOfDownload:(HozonDownload *)download {
	if (download.state != HozonDownloadStateFinished) return nil;

	UIImage *image = [_thumbnails objectForKey:download.identifier];
	if (!image) {
		image = [UIImage imageWithContentsOfFile:[self.manager.store thumbnailURLForDownload:download].path];
		if (image) [_thumbnails setObject:image forKey:download.identifier];
	}

	return image;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[self downloadsInSection:section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (![self downloadsInSection:section].count) return nil;

	return section == 0 ? HozonLocalizedString(@"list.active", @"In Progress") : HozonLocalizedString(@"list.finished", @"Downloaded");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	HozonDownloadCell *cell = [tableView dequeueReusableCellWithIdentifier:HozonCellIdentifier forIndexPath:indexPath];
	HozonDownload *download = [self downloadAtIndexPath:indexPath];
	[cell showDownload:download thumbnail:[self thumbnailOfDownload:download]];

	__weak typeof(self) weakSelf = self;
	cell.buttonAction = ^{
		if (download.state == HozonDownloadStateDownloading) {
			[weakSelf.manager pauseDownload:download];
		} else {
			[weakSelf.manager resumeDownload:download];
		}
	};

	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];

	HozonDownload *download = [self downloadAtIndexPath:indexPath];
	if (download.state == HozonDownloadStateFinished) [self playDownload:download fromIndexPath:indexPath];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
	HozonDownload *download = [self downloadAtIndexPath:indexPath];
	__weak typeof(self) weakSelf = self;

	UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
																		 title:HozonLocalizedString(@"action.delete", @"Delete")
																	   handler:^(UIContextualAction *action, UIView *view, void (^completion)(BOOL)) {
																		   completion(YES);
																		   [weakSelf.manager deleteDownload:download];
																	   }];
	delete.image = [UIImage systemImageNamed:@"trash.fill"];

	return [UISwipeActionsConfiguration configurationWithActions:@[delete]];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
	HozonDownload *download = [self downloadAtIndexPath:indexPath];
	if (!download) return nil;

	return [UIContextMenuConfiguration configurationWithIdentifier:nil
												   previewProvider:nil
													actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
														return [self menuForDownload:download atIndexPath:indexPath];
													}];
}

- (UIMenu *)menuForDownload:(HozonDownload *)download atIndexPath:(NSIndexPath *)indexPath {
	NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];
	NSURL *file = [self.manager.store fileURLForDownload:download];
	__weak typeof(self) weakSelf = self;

	if (download.state == HozonDownloadStateFinished && [self.manager.store hasFileForDownload:download]) {
		[actions addObject:[self actionWithTitle:HozonLocalizedString(@"action.play", @"Play") symbol:@"play" handler:^{
			[weakSelf playDownload:download fromIndexPath:indexPath];
		}]];
		[actions addObject:[self actionWithTitle:HozonLocalizedString(@"action.share", @"Share") symbol:@"square.and.arrow.up" handler:^{
			if ([weakSelf findFileOfDownload:download]) [weakSelf shareFile:file fromIndexPath:indexPath];
		}]];

		if ([HozonPhotosSaver canSaveVideoAtURL:file]) {
			[actions addObject:[self actionWithTitle:HozonLocalizedString(@"action.save_photos", @"Save to Photos") symbol:@"photo.on.rectangle" handler:^{
				if ([weakSelf findFileOfDownload:download]) [weakSelf saveFileToPhotos:file];
			}]];
		}

		[actions addObject:[self actionWithTitle:HozonLocalizedString(@"action.save_files", @"Save to Files") symbol:@"folder" handler:^{
			if ([weakSelf findFileOfDownload:download]) [weakSelf saveFileToFiles:file];
		}]];
	}

	if (download.pageURL) {
		[actions addObject:[self actionWithTitle:HozonLocalizedString(@"action.copy_page", @"Copy Page Link") symbol:@"link" handler:^{
			UIPasteboard.generalPasteboard.URL = download.pageURL;
		}]];
	}

	UIAction *delete = [self actionWithTitle:HozonLocalizedString(@"action.delete", @"Delete") symbol:@"trash" handler:^{
		[weakSelf.manager deleteDownload:download];
	}];
	delete.attributes = UIMenuElementAttributesDestructive;
	[actions addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[delete]]];

	return [UIMenu menuWithTitle:@"" children:actions];
}

- (UIAction *)actionWithTitle:(NSString *)title symbol:(NSString *)symbol handler:(void (^)(void))handler {
	return [UIAction actionWithTitle:title
							   image:[UIImage systemImageNamed:symbol]
						  identifier:nil
							 handler:^(UIAction *action) {
								 handler();
							 }];
}

// Says so when it's gone. Saving a file that isn't there would close Safari.
- (BOOL)findFileOfDownload:(HozonDownload *)download {
	if ([self.manager.store hasFileForDownload:download]) return YES;

	[HozonBanner showInWindow:self.view.window symbol:@"exclamationmark.triangle.fill" title:HozonLocalizedString(@"banner.missing", @"Can't Find This Video") detail:HozonLocalizedString(@"error.missing", @"Its file was renamed, moved or deleted.") busy:NO action:nil];
	return NO;
}

- (void)playDownload:(HozonDownload *)download fromIndexPath:(NSIndexPath *)indexPath {
	if (![self findFileOfDownload:download]) return;

	NSURL *file = [self.manager.store fileURLForDownload:download];
	AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];

	// Other apps may still be able to open it.
	if (!asset.playable) {
		[self shareFile:file fromIndexPath:indexPath];
		return;
	}

	AVPlayerViewController *controller = [AVPlayerViewController new];
	controller.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
	[self presentViewController:controller
					   animated:YES
					 completion:^{
						 [controller.player play];
					 }];
}

- (void)shareFile:(NSURL *)file fromIndexPath:(NSIndexPath *)indexPath {
	UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
	UIView *cell = [self.tableView cellForRowAtIndexPath:indexPath] ?: self.view;
	sheet.popoverPresentationController.sourceView = cell;
	sheet.popoverPresentationController.sourceRect = cell.bounds;

	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)saveFileToFiles:(NSURL *)file {
	UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[file] asCopy:YES];
	[self presentViewController:picker animated:YES completion:nil];
}

- (void)saveFileToPhotos:(NSURL *)file {
	__weak typeof(self) weakSelf = self;
	[HozonPhotosSaver saveVideoAtURL:file
						  completion:^(NSError *error) {
							  NSString *title = error ? HozonLocalizedString(@"banner.photos_failed", @"Couldn't Save to Photos") : HozonLocalizedString(@"banner.photos_saved", @"Saved to Photos");
							  [HozonBanner showInWindow:weakSelf.view.window symbol:error ? @"exclamationmark.triangle.fill" : @"checkmark.circle.fill" title:title detail:error.localizedDescription busy:NO action:nil];
						  }];
}

@end
