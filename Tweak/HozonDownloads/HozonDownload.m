#import "HozonDownload.h"

static NSUInteger const HozonKeyLength = 16;

// A value of the wrong kind would otherwise close Safari each time it opens.
static id HozonValue(NSDictionary *dictionary, NSString *name, Class kind) {
	id value = dictionary[name];
	return [value isKindOfClass:kind] ? value : nil;
}

static NSURL *HozonURLValue(NSDictionary *dictionary, NSString *name) {
	NSString *string = HozonValue(dictionary, name, NSString.class);
	return string ? [NSURL URLWithString:string] : nil;
}

static BOOL HozonIsHeaders(id value) {
	if (![value isKindOfClass:NSDictionary.class]) return NO;

	for (id name in value) {
		if (![name isKindOfClass:NSString.class] || ![value[name] isKindOfClass:NSString.class]) return NO;
	}

	return YES;
}

@implementation HozonDownloadPart

// Nil when it couldn't be downloaded or read with what's there.
- (instancetype)initWithDictionary:(NSDictionary *)dictionary headers:(NSArray *)headers {
	if (![dictionary isKindOfClass:NSDictionary.class]) return nil;

	if ((self = [super init])) {
		NSUInteger headersIndex = [HozonValue(dictionary, @"headers", NSNumber.class) unsignedIntegerValue];
		_headers = headersIndex < headers.count && HozonIsHeaders(headers[headersIndex]) ? headers[headersIndex] : nil;
		_URL = HozonURLValue(dictionary, @"url");
		_track = [HozonValue(dictionary, @"track", NSNumber.class) integerValue];
		_duration = [HozonValue(dictionary, @"duration", NSNumber.class) doubleValue];
		_byteOffset = [HozonValue(dictionary, @"offset", NSNumber.class) longLongValue];
		_byteLength = [HozonValue(dictionary, @"length", NSNumber.class) longLongValue];
		_key = HozonValue(dictionary, @"key", NSData.class);
		_initializationVector = HozonValue(dictionary, @"vector", NSData.class);
		_initialization = [HozonValue(dictionary, @"initialization", NSNumber.class) boolValue];
		_group = [HozonValue(dictionary, @"group", NSNumber.class) integerValue];

		BOOL isEncrypted = dictionary[@"key"] != nil;
		if (isEncrypted && (_key.length != HozonKeyLength || _initializationVector.length != HozonKeyLength)) return nil;
		if (!HozonIsWebURL(_URL) || _byteOffset < 0 || _byteLength < 0) return nil;
	}

	return self;
}

// Pieces share their headers, and so save only which ones are theirs.
- (NSDictionary *)dictionaryWithHeaders:(NSMutableArray<NSDictionary *> *)headers {
	NSUInteger headersIndex = self.headers ? [headers indexOfObject:self.headers] : 0;
	if (headersIndex == NSNotFound) {
		headersIndex = headers.count;
		[headers addObject:self.headers];
	}

	NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
	dictionary[@"url"] = self.URL.absoluteString;
	dictionary[@"headers"] = @(headersIndex);
	dictionary[@"track"] = @(self.track);
	dictionary[@"duration"] = @(self.duration);
	dictionary[@"offset"] = @(self.byteOffset);
	dictionary[@"length"] = @(self.byteLength);
	dictionary[@"key"] = self.key;
	dictionary[@"vector"] = self.initializationVector;
	dictionary[@"initialization"] = @(self.initialization);
	dictionary[@"group"] = @(self.group);

	return dictionary;
}

@end

@implementation HozonDownload

- (instancetype)init {
	if ((self = [super init])) {
		_identifier = NSUUID.UUID.UUIDString;
		_created = NSDate.date;
		_allowsMobileData = YES;
	}

	return self;
}

- (instancetype)initWithDictionary:(NSDictionary *)dictionary {
	NSString *identifier = HozonValue(dictionary, @"identifier", NSString.class);
	if (!identifier.length) return nil;

	if ((self = [super init])) {
		_identifier = identifier;
		_title = HozonValue(dictionary, @"title", NSString.class);
		_quality = HozonValue(dictionary, @"quality", NSString.class);
		_sourceURL = HozonURLValue(dictionary, @"source");
		_pageURL = HozonURLValue(dictionary, @"page");
		_created = HozonValue(dictionary, @"created", NSDate.class) ?: NSDate.date;
		_stream = [HozonValue(dictionary, @"stream", NSNumber.class) boolValue];
		_allowsMobileData = [HozonValue(dictionary, @"mobileData", NSNumber.class) boolValue];
		_state = [HozonValue(dictionary, @"state", NSNumber.class) integerValue];
		_errorMessage = HozonValue(dictionary, @"error", NSString.class);
		_finishAttempts = [HozonValue(dictionary, @"attempts", NSNumber.class) integerValue];
		_fileName = HozonValue(dictionary, @"file", NSString.class);
		_fileSize = [HozonValue(dictionary, @"size", NSNumber.class) longLongValue];
		_parts = [self partsFromDictionary:dictionary];

		// Listed as failed, so that it can still be deleted.
		BOOL isKnownState = _state >= HozonDownloadStateDownloading && _state <= HozonDownloadStateFailed;
		if (!isKnownState || (!_parts.count && _state != HozonDownloadStateFinished)) _state = HozonDownloadStateFailed;
	}

	return self;
}

// Without all of its pieces a video can't be put together, so it's all or none.
- (NSArray<HozonDownloadPart *> *)partsFromDictionary:(NSDictionary *)dictionary {
	NSArray *headers = HozonValue(dictionary, @"headers", NSArray.class);
	NSMutableArray<HozonDownloadPart *> *parts = [NSMutableArray array];

	for (NSDictionary *saved in HozonValue(dictionary, @"parts", NSArray.class)) {
		HozonDownloadPart *part = [[HozonDownloadPart alloc] initWithDictionary:saved headers:headers];
		if (!part) return @[];

		[parts addObject:part];
	}

	return parts;
}

- (NSDictionary *)dictionary {
	NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
	dictionary[@"identifier"] = self.identifier;
	dictionary[@"title"] = self.title;
	dictionary[@"quality"] = self.quality;
	dictionary[@"source"] = self.sourceURL.absoluteString;
	dictionary[@"page"] = self.pageURL.absoluteString;
	dictionary[@"created"] = self.created;
	dictionary[@"stream"] = @(self.stream);
	dictionary[@"mobileData"] = @(self.allowsMobileData);
	dictionary[@"state"] = @(self.state);
	dictionary[@"error"] = self.errorMessage;
	dictionary[@"attempts"] = @(self.finishAttempts);
	dictionary[@"file"] = self.fileName;
	dictionary[@"size"] = @(self.fileSize);
	NSMutableArray<NSDictionary *> *headers = [NSMutableArray array];
	NSMutableArray<NSDictionary *> *parts = [NSMutableArray array];
	for (HozonDownloadPart *part in self.parts) [parts addObject:[part dictionaryWithHeaders:headers]];
	dictionary[@"headers"] = headers;
	dictionary[@"parts"] = parts;

	return dictionary;
}

@end
