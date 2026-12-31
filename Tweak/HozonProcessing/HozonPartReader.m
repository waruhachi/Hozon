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

- (NSData *)dataAtIndex:(NSUInteger)index error:(NSError **)error {
	HozonDownloadPart *part = _parts[index];
	NSData *data = [NSData dataWithContentsOfURL:_files[index] options:NSDataReadingMappedIfSafe error:error];
	if (!data || !part.key) return data;

	NSMutableData *decrypted = [NSMutableData dataWithLength:data.length + kCCBlockSizeAES128];
	size_t length = 0;
	CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES128, kCCOptionPKCS7Padding, part.key.bytes, part.key.length, part.initializationVector.bytes, data.bytes, data.length, decrypted.mutableBytes, decrypted.length, &length);

	if (status != kCCSuccess) {
		if (error) *error = HozonError(HozonLocalizedString(@"error.decrypt", @"Part of the video couldn't be decrypted."));
		return nil;
	}

	decrypted.length = length;
	return decrypted;
}

- (HozonContainer)containerWithError:(NSError **)error {
	for (NSUInteger index = 0; index < self.count; index++) {
		if (_parts[index].initialization) return HozonContainerFragments;

		NSData *data = [self dataAtIndex:index error:error];
		if (!data) return HozonContainerUnknown;

		HozonContainer container = HozonContainerOfData(data);
		if (container != HozonContainerUnknown) return container;
	}

	return HozonContainerUnknown;
}

@end
