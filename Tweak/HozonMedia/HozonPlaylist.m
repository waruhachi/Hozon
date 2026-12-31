#import "HozonPlaylist.h"

@implementation HozonPlaylistVariant
@end

@implementation HozonPlaylistSegment
@end

// NAME=value,NAME="value, with commas"
static NSDictionary<NSString *, NSString *> *HozonPlaylistAttributes(NSString *line) {
	NSRange colon = [line rangeOfString:@":"];
	if (colon.location == NSNotFound) return @{};

	static NSRegularExpression *expression;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		expression = [NSRegularExpression regularExpressionWithPattern:@"([A-Z0-9-]+)=(?:\"([^\"]*)\"|([^,]*))" options:0 error:nil];
	});

	NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
	NSRange rest = NSMakeRange(NSMaxRange(colon), line.length - NSMaxRange(colon));

	[expression enumerateMatchesInString:line
								 options:0
								   range:rest
							  usingBlock:^(NSTextCheckingResult *match, NSMatchingFlags flags, BOOL *stop) {
								  NSRange value = [match rangeAtIndex:2].location != NSNotFound ? [match rangeAtIndex:2] : [match rangeAtIndex:3];
								  attributes[[line substringWithRange:[match rangeAtIndex:1]]] = [line substringWithRange:value];
							  }];

	return attributes;
}

static NSString *HozonPlaylistValue(NSString *line) {
	NSRange colon = [line rangeOfString:@":"];
	return colon.location == NSNotFound ? @"" : [line substringFromIndex:NSMaxRange(colon)];
}

static NSData *HozonDataFromHex(NSString *hex) {
	if ([hex.lowercaseString hasPrefix:@"0x"]) hex = [hex substringFromIndex:2];
	while (hex.length < 32) hex = [@"0" stringByAppendingString:hex];

	NSMutableData *data = [NSMutableData dataWithCapacity:16];
	for (NSUInteger index = 0; index + 2 <= 32; index += 2) {
		uint8_t byte = (uint8_t)strtoul([hex substringWithRange:NSMakeRange(index, 2)].UTF8String, NULL, 16);
		[data appendBytes:&byte length:1];
	}

	return data;
}

static NSData *HozonVectorForSequence(uint64_t sequence) {
	uint8_t vector[16] = {0};
	for (int index = 0; index < 8; index++) vector[15 - index] = (uint8_t)(sequence >> (8 * index));

	return [NSData dataWithBytes:vector length:sizeof(vector)];
}

// "length" or "length@offset". Without an offset it follows the last range of
// the same file.
static void HozonApplyByteRange(NSString *range, HozonPlaylistSegment *segment, NSMutableDictionary<NSURL *, NSNumber *> *ends) {
	NSArray<NSString *> *parts = [range componentsSeparatedByString:@"@"];
	segment.byteLength = MAX(parts.firstObject.longLongValue, 0);
	segment.byteOffset = MAX(parts.count > 1 ? parts[1].longLongValue : ends[segment.URL].longLongValue, 0);
	ends[segment.URL] = @(segment.byteOffset + segment.byteLength);
}

static NSInteger HozonCodecRank(HozonPlaylistVariant *variant) {
	NSString *codecs = variant.codecs.lowercaseString;
	if (!codecs.length || [codecs containsString:@"avc1"]) return 2;

	return [codecs containsString:@"hvc1"] || [codecs containsString:@"hev1"] ? 1 : 0;
}

@implementation HozonPlaylist

- (instancetype)initWithString:(NSString *)string baseURL:(NSURL *)baseURL {
	NSString *trimmed = [string stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\uFEFF \t\r\n"]];
	if (![trimmed hasPrefix:@"#EXTM3U"]) return nil;

	if ((self = [super init])) {
		NSArray *lines = [trimmed componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];

		if ([trimmed containsString:@"#EXT-X-STREAM-INF"]) {
			[self parseVariants:lines baseURL:baseURL];
		} else {
			[self parseSegments:lines baseURL:baseURL];
		}
	}

	return self;
}

- (void)parseVariants:(NSArray<NSString *> *)lines baseURL:(NSURL *)baseURL {
	NSMutableArray<HozonPlaylistVariant *> *variants = [NSMutableArray array];
	NSMutableDictionary<NSString *, NSURL *> *audio = [NSMutableDictionary dictionary];
	NSMutableDictionary<NSString *, NSString *> *variantGroups = [NSMutableDictionary dictionary];
	NSDictionary *pending;

	for (NSString *rawLine in lines) {
		NSString *line = [rawLine stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
		if (!line.length) continue;

		if ([line hasPrefix:@"#EXT-X-MEDIA:"]) {
			NSDictionary *attributes = HozonPlaylistAttributes(line);
			NSString *group = attributes[@"GROUP-ID"];
			if (![attributes[@"TYPE"] isEqualToString:@"AUDIO"] || !group || !attributes[@"URI"]) continue;

			BOOL isDefault = [attributes[@"DEFAULT"] isEqualToString:@"YES"];
			if (isDefault || !audio[group]) audio[group] = [NSURL URLWithString:attributes[@"URI"] relativeToURL:baseURL].absoluteURL;
		} else if ([line hasPrefix:@"#EXT-X-STREAM-INF:"]) {
			pending = HozonPlaylistAttributes(line);
		} else if (![line hasPrefix:@"#"] && pending) {
			HozonPlaylistVariant *variant = [HozonPlaylistVariant new];
			variant.URL = [NSURL URLWithString:line relativeToURL:baseURL].absoluteURL;
			variant.bandwidth = [pending[@"BANDWIDTH"] integerValue];
			variant.height = [[pending[@"RESOLUTION"] componentsSeparatedByString:@"x"].lastObject integerValue];
			variant.codecs = pending[@"CODECS"];

			if (variant.URL) {
				if (pending[@"AUDIO"]) variantGroups[@(variants.count).stringValue] = pending[@"AUDIO"];
				[variants addObject:variant];
			}

			pending = nil;
		}
	}

	// The audio lines may come after the qualities that use them.
	[variants enumerateObjectsUsingBlock:^(HozonPlaylistVariant *variant, NSUInteger index, BOOL *stop) {
		NSString *group = variantGroups[@(index).stringValue];
		NSURL *URL = group ? audio[group] : nil;
		if (![URL isEqual:variant.URL]) variant.audioURL = URL;
	}];

	_variants = variants;
}

- (void)parseSegments:(NSArray<NSString *> *)lines baseURL:(NSURL *)baseURL {
	NSMutableArray<HozonPlaylistSegment *> *segments = [NSMutableArray array];
	NSMutableDictionary<NSURL *, NSNumber *> *ends = [NSMutableDictionary dictionary];
	uint64_t sequence = 0;
	NSTimeInterval duration = 0;
	NSString *byteRange;
	NSURL *keyURL;
	NSData *vector;
	NSInteger group = 0;

	for (NSString *rawLine in lines) {
		NSString *line = [rawLine stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
		if (!line.length) continue;

		if ([line hasPrefix:@"#EXTINF:"]) {
			duration = HozonPlaylistValue(line).doubleValue;
		} else if ([line hasPrefix:@"#EXT-X-MEDIA-SEQUENCE:"]) {
			sequence = strtoull(HozonPlaylistValue(line).UTF8String, NULL, 10);
		} else if ([line hasPrefix:@"#EXT-X-BYTERANGE:"]) {
			byteRange = HozonPlaylistValue(line);
		} else if ([line isEqualToString:@"#EXT-X-DISCONTINUITY"]) {
			group++;
		} else if ([line isEqualToString:@"#EXT-X-ENDLIST"] || [line isEqualToString:@"#EXT-X-PLAYLIST-TYPE:VOD"]) {
			_ended = YES;
		} else if ([line hasPrefix:@"#EXT-X-KEY:"]) {
			NSDictionary *attributes = HozonPlaylistAttributes(line);
			NSString *method = attributes[@"METHOD"];
			NSString *format = attributes[@"KEYFORMAT"];
			keyURL = nil;
			vector = nil;

			if ([method isEqualToString:@"AES-128"] && (!format.length || [format isEqualToString:@"identity"])) {
				keyURL = [NSURL URLWithString:attributes[@"URI"] ?: @"" relativeToURL:baseURL].absoluteURL;
				if (attributes[@"IV"]) vector = HozonDataFromHex(attributes[@"IV"]);
			} else if (method && ![method isEqualToString:@"NONE"]) {
				_copyProtected = YES;
			}
		} else if ([line hasPrefix:@"#EXT-X-MAP:"]) {
			NSDictionary *attributes = HozonPlaylistAttributes(line);
			HozonPlaylistSegment *segment = [HozonPlaylistSegment new];
			segment.URL = [NSURL URLWithString:attributes[@"URI"] ?: @"" relativeToURL:baseURL].absoluteURL;
			segment.initialization = YES;
			segment.group = group;

			if (attributes[@"BYTERANGE"]) HozonApplyByteRange(attributes[@"BYTERANGE"], segment, ends);
			if (keyURL && vector) {
				segment.keyURL = keyURL;
				segment.initializationVector = vector;
			}

			if (segment.URL) [segments addObject:segment];
		} else if (![line hasPrefix:@"#"]) {
			HozonPlaylistSegment *segment = [HozonPlaylistSegment new];
			segment.URL = [NSURL URLWithString:line relativeToURL:baseURL].absoluteURL;
			segment.duration = duration;
			segment.group = group;

			if (byteRange) HozonApplyByteRange(byteRange, segment, ends);
			if (keyURL) {
				segment.keyURL = keyURL;
				segment.initializationVector = vector ?: HozonVectorForSequence(sequence);
			}

			if (segment.URL) [segments addObject:segment];

			sequence++;
			byteRange = nil;
			duration = 0;
		}
	}

	for (HozonPlaylistSegment *segment in segments) {
		if (!HozonIsWebURL(segment.URL)) return;
	}

	_segments = segments;
}

- (NSArray<HozonPlaylistVariant *> *)qualities {
	NSMutableDictionary<NSNumber *, HozonPlaylistVariant *> *byHeight = [NSMutableDictionary dictionary];

	for (HozonPlaylistVariant *variant in self.variants) {
		HozonPlaylistVariant *current = byHeight[@(variant.height)];
		NSInteger rank = HozonCodecRank(variant);
		NSInteger currentRank = current ? HozonCodecRank(current) : -1;

		if (rank > currentRank || (rank == currentRank && variant.bandwidth > current.bandwidth)) byHeight[@(variant.height)] = variant;
	}

	// Without a height it's the sound on its own, unless nothing has one.
	if (byHeight.count > 1) [byHeight removeObjectForKey:@0];

	return [byHeight.allValues sortedArrayUsingComparator:^NSComparisonResult(HozonPlaylistVariant *first, HozonPlaylistVariant *second) {
		return [@(second.height) compare:@(first.height)];
	}];
}

@end
