#import "HozonDownloadStore.h"

static NSUInteger const HozonFileNameMaximumLength = 100;

@implementation HozonDownloadStore {
	NSURL *_records;
	NSURL *_downloads;
}

- (instancetype)init {
	if ((self = [super init])) {
		NSFileManager *manager = NSFileManager.defaultManager;
		NSURL *home = [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];

		_records = [home URLByAppendingPathComponent:@"Library/Application Support/Hozon" isDirectory:YES];
		_downloads = [home URLByAppendingPathComponent:@"Documents/Hozon" isDirectory:YES];

		[manager createDirectoryAtURL:_records withIntermediateDirectories:YES attributes:nil error:nil];
		[manager createDirectoryAtURL:_downloads withIntermediateDirectories:YES attributes:nil error:nil];

		// Videos are big and can be downloaded again.
		[_records setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
		[_downloads setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
	}

	return self;
}

- (NSURL *)downloadsFolder {
	return _downloads;
}

- (NSArray<HozonDownload *> *)loadDownloads {
	NSArray<NSURL *> *folders = [NSFileManager.defaultManager contentsOfDirectoryAtURL:_records includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
	NSMutableArray<HozonDownload *> *downloads = [NSMutableArray array];

	for (NSURL *folder in folders) {
		NSDictionary *dictionary = [NSDictionary dictionaryWithContentsOfURL:[folder URLByAppendingPathComponent:@"download.plist"] error:nil];
		HozonDownload *download = dictionary ? [[HozonDownload alloc] initWithDictionary:dictionary] : nil;
		if (!download || ![folder.lastPathComponent isEqualToString:download.identifier]) continue;

		[downloads addObject:download];
	}

	return [downloads sortedArrayUsingComparator:^NSComparisonResult(HozonDownload *first, HozonDownload *second) {
		return [second.created compare:first.created];
	}];
}

- (void)saveDownload:(HozonDownload *)download {
	NSURL *folder = [self folderForDownload:download];
	[NSFileManager.defaultManager createDirectoryAtURL:[folder URLByAppendingPathComponent:@"parts" isDirectory:YES] withIntermediateDirectories:YES attributes:nil error:nil];

	NSData *data = [NSPropertyListSerialization dataWithPropertyList:download.dictionary format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
	// Readable with the phone locked, since background downloads finish then.
	[data writeToURL:[folder URLByAppendingPathComponent:@"download.plist"] options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
}

- (void)deleteDownload:(HozonDownload *)download {
	NSURL *file = [self fileURLForDownload:download];
	if (file) [NSFileManager.defaultManager removeItemAtURL:file error:nil];

	[NSFileManager.defaultManager removeItemAtURL:[self folderForDownload:download] error:nil];
}

- (void)deletePartsOfDownload:(HozonDownload *)download {
	[NSFileManager.defaultManager removeItemAtURL:[[self folderForDownload:download] URLByAppendingPathComponent:@"parts" isDirectory:YES] error:nil];
}

- (NSURL *)folderForDownload:(HozonDownload *)download {
	return [_records URLByAppendingPathComponent:download.identifier isDirectory:YES];
}

- (NSURL *)partURLForDownload:(HozonDownload *)download index:(NSUInteger)index {
	return [[self folderForDownload:download] URLByAppendingPathComponent:[NSString stringWithFormat:@"parts/%lu", (unsigned long)index]];
}

- (NSURL *)resumeDataURLForDownload:(HozonDownload *)download index:(NSUInteger)index {
	return [[self partURLForDownload:download index:index] URLByAppendingPathExtension:@"resume"];
}

- (NSURL *)thumbnailURLForDownload:(HozonDownload *)download {
	return [[self folderForDownload:download] URLByAppendingPathComponent:@"thumbnail.jpg"];
}

- (NSURL *)fileURLForDownload:(HozonDownload *)download {
	return download.fileName.length ? [_downloads URLByAppendingPathComponent:download.fileName] : nil;
}

- (BOOL)hasFileForDownload:(HozonDownload *)download {
	NSString *path = [self fileURLForDownload:download].path;
	return path && [NSFileManager.defaultManager fileExistsAtPath:path];
}

- (NSString *)fileNameForDownload:(HozonDownload *)download extension:(NSString *)extension {
	NSMutableCharacterSet *unwanted = [NSMutableCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|"];
	[unwanted formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];
	[unwanted formUnionWithCharacterSet:NSCharacterSet.newlineCharacterSet];

	NSString *name = [[download.title componentsSeparatedByCharactersInSet:unwanted] componentsJoinedByString:@" "];
	name = [name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
	if (!name.length) name = @"Video";
	if (name.length > HozonFileNameMaximumLength) name = [name substringWithRange:[name rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, HozonFileNameMaximumLength)]];

	NSString *candidate = [name stringByAppendingPathExtension:extension];
	for (NSUInteger number = 2; [NSFileManager.defaultManager fileExistsAtPath:[_downloads URLByAppendingPathComponent:candidate].path]; number++) {
		candidate = [[NSString stringWithFormat:@"%@ %lu", name, (unsigned long)number] stringByAppendingPathExtension:extension];
	}

	return candidate;
}

- (long long)freeSpace {
	NSNumber *space;
	[_downloads getResourceValue:&space forKey:NSURLVolumeAvailableCapacityForImportantUsageKey error:nil];

	return space.longLongValue;
}

@end
