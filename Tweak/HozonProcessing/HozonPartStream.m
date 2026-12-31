#import "HozonPartStream.h"

static NSUInteger const HozonPartStreamLength = 1024 * 1024;

@implementation HozonPartStream {
	HozonDownloadPart *_part;
	NSFileHandle *_handle;
	CCCryptorRef _cryptor;
	BOOL _ended;
}

- (instancetype)initWithPart:(HozonDownloadPart *)part file:(NSURL *)file {
	if ((self = [super init])) {
		_part = part;

		NSError *error;
		_handle = [NSFileHandle fileHandleForReadingFromURL:file error:&error];
		if (!_handle) [self endWithError:error];

		if (_handle && part.key && CCCryptorCreate(kCCDecrypt, kCCAlgorithmAES128, kCCOptionPKCS7Padding, part.key.bytes, part.key.length, part.initializationVector.bytes, &_cryptor) != kCCSuccess) [self endWithDecryptionError];
	}

	return self;
}

- (void)dealloc {
	[_handle closeFile];
	if (_cryptor) CCCryptorRelease(_cryptor);
}

- (void)endWithError:(NSError *)error {
	_ended = YES;
	_error = error;
}

- (void)endWithDecryptionError {
	[self endWithError:HozonError(HozonLocalizedString(@"error.decrypt", @"Part of the video couldn't be decrypted."))];
}

- (NSData *)nextData {
	if (_ended) return nil;

	NSError *error;
	NSData *data = [_handle readDataUpToLength:HozonPartStreamLength error:&error];
	if (!data) {
		[self endWithError:error];
		return nil;
	}

	if (!data.length) _ended = YES;
	if (_part.key) data = [self decryptedData:data];

	return data.length ? data : nil;
}

- (NSData *)decryptedData:(NSData *)data {
	NSMutableData *decrypted = [NSMutableData dataWithLength:data.length + kCCBlockSizeAES128];
	size_t length = 0;

	CCCryptorStatus status = data.length ? CCCryptorUpdate(_cryptor, data.bytes, data.length, decrypted.mutableBytes, decrypted.length, &length) : CCCryptorFinal(_cryptor, decrypted.mutableBytes, decrypted.length, &length);
	if (status != kCCSuccess) {
		[self endWithDecryptionError];
		return nil;
	}

	decrypted.length = length;
	return decrypted;
}

@end
