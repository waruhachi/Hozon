#import "HozonTransportStream.h"

static NSUInteger const HozonPacketLength = 188;
static uint8_t const HozonSyncByte = 0x47;

@interface HozonElementaryStream : NSObject
@property (nonatomic) HozonStreamType type;
@property (nonatomic) NSMutableData *packet;
@property (nonatomic) BOOL randomAccess;
@end

@implementation HozonElementaryStream
@end

static BOOL HozonIsVideoType(uint8_t type) {
	switch (type) {
		case 0x01:
		case 0x02:
		case 0x10:
		case HozonStreamTypeH264:
		case HozonStreamTypeHEVC:
		// H.264 encrypted sample by sample.
		case 0xDB:
			return YES;
		default:
			return NO;
	}
}

static BOOL HozonIsAudioType(uint8_t type) {
	switch (type) {
		case 0x03:
		case 0x04:
		case HozonStreamTypeAAC:
		case 0x11:
		case 0x81:
		case 0x87:
		// AAC, AC-3 and E-AC-3 encrypted sample by sample.
		case 0xCF:
		case 0xC1:
		case 0xC2:
			return YES;
		default:
			return NO;
	}
}

static int64_t HozonReadTimestamp(const uint8_t *bytes) {
	return ((int64_t)(bytes[0] & 0x0E) << 29) | ((int64_t)bytes[1] << 22) | ((int64_t)(bytes[2] & 0xFE) << 14) | ((int64_t)bytes[3] << 7) | (bytes[4] >> 1);
}

@implementation HozonTransportStream {
	NSMutableDictionary<NSNumber *, HozonElementaryStream *> *_streams;
	NSMutableData *_leftover;
	NSInteger _mapIdentifier;
}

- (instancetype)init {
	if ((self = [super init])) {
		_streams = [NSMutableDictionary dictionary];
		_leftover = [NSMutableData data];
		_mapIdentifier = -1;
	}

	return self;
}

- (void)appendData:(NSData *)data {
	if (_leftover.length) {
		[_leftover appendData:data];
		data = _leftover;
		_leftover = [NSMutableData data];
	}

	const uint8_t *bytes = data.bytes;
	NSUInteger position = 0;

	while (position + HozonPacketLength <= data.length) {
		BOOL aligned = bytes[position] == HozonSyncByte && (position + HozonPacketLength >= data.length || bytes[position + HozonPacketLength] == HozonSyncByte);
		if (!aligned) {
			position++;
			continue;
		}

		[self readPacket:bytes + position];
		position += HozonPacketLength;
	}

	if (position < data.length && bytes[position] == HozonSyncByte) [_leftover appendBytes:bytes + position length:data.length - position];
}

- (void)readPacket:(const uint8_t *)packet {
	BOOL starts = (packet[1] & 0x40) != 0;
	uint16_t identifier = (uint16_t)((packet[1] & 0x1F) << 8 | packet[2]);
	uint8_t control = (packet[3] >> 4) & 3;
	NSUInteger position = 4;
	BOOL randomAccess = NO;

	if (control & 2) {
		uint8_t length = packet[4];
		if (length > 0) randomAccess = (packet[5] & 0x40) != 0;
		position += 1 + length;
	}

	if (!(control & 1) || position >= HozonPacketLength) return;

	const uint8_t *payload = packet + position;
	NSUInteger length = HozonPacketLength - position;

	if (identifier == 0) {
		if (starts) [self readProgramList:payload length:length];
		return;
	}
	if (identifier == _mapIdentifier) {
		if (starts) [self readProgramMap:payload length:length];
		return;
	}

	HozonElementaryStream *stream = _streams[@(identifier)];
	if (!stream) return;

	if (starts) {
		[self finishPacketOfStream:stream];
		stream.packet = [NSMutableData dataWithCapacity:stream.type == HozonStreamTypeAAC ? 4096 : 65536];
		stream.randomAccess = randomAccess;
	}

	[stream.packet appendBytes:payload length:length];
}

- (void)readProgramList:(const uint8_t *)payload length:(NSUInteger)length {
	NSUInteger table = 1 + payload[0];
	if (table + 12 > length || payload[table] != 0) return;

	NSUInteger sectionLength = (NSUInteger)((payload[table + 1] & 0x0F) << 8 | payload[table + 2]);
	NSUInteger end = MIN(table + 3 + sectionLength, length);

	// The last four bytes are a checksum.
	for (NSUInteger entry = table + 8; entry + 8 <= end; entry += 4) {
		uint16_t program = (uint16_t)(payload[entry] << 8 | payload[entry + 1]);
		if (program == 0) continue;

		_mapIdentifier = (payload[entry + 2] & 0x1F) << 8 | payload[entry + 3];
		return;
	}
}

- (void)readProgramMap:(const uint8_t *)payload length:(NSUInteger)length {
	NSUInteger table = 1 + payload[0];
	if (table + 12 > length || payload[table] != 2) return;

	NSUInteger sectionLength = (NSUInteger)((payload[table + 1] & 0x0F) << 8 | payload[table + 2]);
	NSUInteger end = MIN(table + 3 + sectionLength, length);
	NSUInteger entry = table + 12 + ((payload[table + 10] & 0x0F) << 8 | payload[table + 11]);

	NSNumber *video;
	NSNumber *audio;
	BOOL listsVideo = NO;
	BOOL listsAudio = NO;

	for (; entry + 9 <= end; entry += 5 + ((payload[entry + 3] & 0x0F) << 8 | payload[entry + 4])) {
		uint8_t type = payload[entry];
		NSNumber *identifier = @((payload[entry + 1] & 0x1F) << 8 | payload[entry + 2]);
		listsVideo = listsVideo || HozonIsVideoType(type);
		listsAudio = listsAudio || HozonIsAudioType(type);

		BOOL usableVideo = type == HozonStreamTypeH264 || type == HozonStreamTypeHEVC;
		BOOL usableAudio = type == HozonStreamTypeAAC;
		if ((usableVideo && video) || (usableAudio && audio) || (!usableVideo && !usableAudio)) continue;

		if (usableVideo) video = identifier;
		if (usableAudio) audio = identifier;

		if (_streams[identifier].type != type) {
			HozonElementaryStream *stream = [HozonElementaryStream new];
			stream.type = type;
			_streams[identifier] = stream;
		}
	}

	_hasVideo = _hasVideo || video;
	_hasAudio = _hasAudio || audio;
	_unsupported = _unsupported || (listsVideo && !video) || (listsAudio && !audio);

	for (NSNumber *identifier in _streams.allKeys) {
		if ([identifier isEqual:video] || [identifier isEqual:audio]) continue;

		[self finishPacketOfStream:_streams[identifier]];
		[_streams removeObjectForKey:identifier];
	}
}

- (void)finishPacketOfStream:(HozonElementaryStream *)stream {
	NSData *packet = stream.packet;
	stream.packet = nil;

	const uint8_t *bytes = packet.bytes;
	if (packet.length < 9 || bytes[0] != 0 || bytes[1] != 0 || bytes[2] != 1) return;

	NSUInteger start = 9 + bytes[8];
	NSUInteger end = packet.length;
	NSUInteger declared = (NSUInteger)(bytes[4] << 8 | bytes[5]);
	if (declared > 0) end = MIN(end, 6 + declared);
	if (start >= end) return;

	int64_t presentationTime = HozonNoTime;
	int64_t decodeTime = HozonNoTime;
	if ((bytes[7] & 0x80) && bytes[8] >= 5) presentationTime = decodeTime = HozonReadTimestamp(bytes + 9);
	if ((bytes[7] & 0x40) && bytes[8] >= 10) decodeTime = HozonReadTimestamp(bytes + 14);

	[self.delegate transportStream:self
					 didReadPacket:[packet subdataWithRange:NSMakeRange(start, end - start)]
							  type:stream.type
				  presentationTime:presentationTime
						decodeTime:decodeTime
					  randomAccess:stream.randomAccess];
}

- (void)flush {
	for (HozonElementaryStream *stream in _streams.allValues) [self finishPacketOfStream:stream];

	[_streams removeAllObjects];
	_leftover = [NSMutableData data];
	_mapIdentifier = -1;
}

@end
