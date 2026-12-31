#import "HozonDownload.h"

static NSString *HozonStringValue(id value) {
	return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSURL *HozonURLValue(id value) {
	NSString *string = HozonStringValue(value);
	return string ? [NSURL URLWithString:string] : nil;
}

@implementation HozonDownloadPart

- (instancetype)initWithDictionary:(NSDictionary *)dictionary headers:(NSArray<NSDictionary *> *)headers {
	if ((self = [super init])) {
		NSUInteger headersIndex = [dictionary[@"headers"] unsignedIntegerValue];
		_headers = headersIndex < headers.count ? headers[headersIndex] : nil;
		_URL = HozonURLValue(dictionary[@"url"]);
		_track = [dictionary[@"track"] integerValue];
		_duration = [dictionary[@"duration"] doubleValue];
		_byteOffset = [dictionary[@"offset"] longLongValue];
		_byteLength = [dictionary[@"length"] longLongValue];
		_key = dictionary[@"key"];
		_initializationVector = dictionary[@"vector"];
		_initialization = [dictionary[@"initialization"] boolValue];
		_group = [dictionary[@"group"] integerValue];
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
	NSString *identifier = HozonStringValue(dictionary[@"identifier"]);
	if (!identifier.length) return nil;

	if ((self = [super init])) {
		_identifier = identifier;
		_title = HozonStringValue(dictionary[@"title"]);
		_quality = HozonStringValue(dictionary[@"quality"]);
		_sourceURL = HozonURLValue(dictionary[@"source"]);
		_pageURL = HozonURLValue(dictionary[@"page"]);
		_created = [dictionary[@"created"] isKindOfClass:NSDate.class] ? dictionary[@"created"] : NSDate.date;
		_stream = [dictionary[@"stream"] boolValue];
		_allowsMobileData = [dictionary[@"mobileData"] boolValue];
		_state = [dictionary[@"state"] integerValue];
		_errorMessage = HozonStringValue(dictionary[@"error"]);
		_fileName = HozonStringValue(dictionary[@"file"]);
		_fileSize = [dictionary[@"size"] longLongValue];

		NSMutableArray *parts = [NSMutableArray array];
		for (NSDictionary *part in dictionary[@"parts"]) [parts addObject:[[HozonDownloadPart alloc] initWithDictionary:part headers:dictionary[@"headers"]]];
		_parts = parts;
	}

	return self;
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
