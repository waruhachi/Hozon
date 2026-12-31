#import "HozonPartReader.h"

static NSUInteger const HozonTransportPacketLength = 188;

HozonContainer HozonContainerOfData(NSData *data) {
	const uint8_t *bytes = data.bytes;
	if (data.length < 12) return HozonContainerUnknown;

	if (memcmp(bytes, "ID3", 3) == 0 || (bytes[0] == 0xFF && (bytes[1] & 0xF6) == 0xF0)) return HozonContainerAudioFrames;

	static const char *const boxes[] = {"ftyp", "styp", "moof", "sidx", "moov", "emsg", "prft"};
	for (size_t index = 0; index < sizeof(boxes) / sizeof(*boxes); index++) {
		if (memcmp(bytes + 4, boxes[index], 4) == 0) return HozonContainerFragments;
	}

	// Some sites put a small picture in front to disguise the video.
	NSUInteger limit = MIN(data.length, (NSUInteger)4096);
	for (NSUInteger start = 0; start < limit; start++) {
		BOOL matches = bytes[start] == 0x47;
		for (NSUInteger packet = 1; matches && packet < 4; packet++) {
			NSUInteger position = start + packet * HozonTransportPacketLength;
			matches = position < data.length ? bytes[position] == 0x47 : packet > 1;
		}

		if (matches) return HozonContainerTransportStream;
	}

	return HozonContainerUnknown;
}

@implementation HozonPartReader {
	NSMutableArray<HozonDownloadPart *> *_parts;
	NSMutableArray<NSURL *> *_files;
}

- (instancetype)initWithParts:(NSArray<HozonDownloadPart *> *)parts files:(NSArray<NSURL *> *)files track:(HozonTrack)track {
	if ((self = [super init])) {
		_parts = [NSMutableArray array];
		_files = [NSMutableArray array];

		[parts enumerateObjectsUsingBlock:^(HozonDownloadPart *part, NSUInteger index, BOOL *stop) {
			if (part.track != track) return;

			[self->_parts addObject:part];
			[self->_files addObject:files[index]];
		}];
	}

	return self;
}

- (NSUInteger)count {
	return _parts.count;
}

- (HozonDownloadPart *)partAtIndex:(NSUInteger)index {
	return _parts[index];
}

- (HozonPartStream *)streamAtIndex:(NSUInteger)index {
	return [[HozonPartStream alloc] initWithPart:_parts[index] file:_files[index]];
}

- (NSData *)dataAtIndex:(NSUInteger)index error:(NSError **)error {
	HozonPartStream *stream = [self streamAtIndex:index];
	NSMutableData *whole = [NSMutableData data];
	NSData *data;

	while ((data = [stream nextData])) [whole appendData:data];

	if (stream.error) {
		if (error) *error = stream.error;
		return nil;
	}

	return whole;
}

- (HozonContainer)containerWithError:(NSError **)error {
	for (NSUInteger index = 0; index < self.count; index++) {
		if (_parts[index].initialization) return HozonContainerFragments;

		HozonPartStream *stream = [self streamAtIndex:index];
		HozonContainer container = HozonContainerOfData([stream nextData]);
		if (container != HozonContainerUnknown) return container;

		// A wrong key only shows at the end.
		BOOL hasMore = YES;
		while (hasMore) {
			@autoreleasepool {
				hasMore = [stream nextData] != nil;
			}
		}

		if (stream.error) {
			if (error) *error = stream.error;
			return HozonContainerUnknown;
		}
	}

	return HozonContainerUnknown;
}

@end
