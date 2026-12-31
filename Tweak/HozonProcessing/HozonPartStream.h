#import <CommonCrypto/CommonCryptor.h>
#import <Foundation/Foundation.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "../HozonDownloads/HozonDownload.h"
#import "../HozonMedia/HozonMedia.h"

// Reads and decrypts one downloaded piece a bit at a time, because some sites
// send a whole film as one.
@interface HozonPartStream : NSObject

@property (nonatomic, readonly) NSError *error;

- (instancetype)initWithPart:(HozonDownloadPart *)part file:(NSURL *)file;
// Nil at the end, and when there's an error.
- (NSData *)nextData;

@end
