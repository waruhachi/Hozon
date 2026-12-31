#import <Foundation/Foundation.h>

#import "HozonDownload.h"

// Where everything lives in Safari's own container: finished videos in
// Documents/Hozon, and what a download needs until then in Library.
@interface HozonDownloadStore : NSObject

- (NSArray<HozonDownload *> *)loadDownloads;
- (void)saveDownload:(HozonDownload *)download;
// Also deletes the finished video.
- (void)deleteDownload:(HozonDownload *)download;
- (void)deletePartsOfDownload:(HozonDownload *)download;

- (NSURL *)folderForDownload:(HozonDownload *)download;
- (NSURL *)partURLForDownload:(HozonDownload *)download index:(NSUInteger)index;
- (NSURL *)resumeDataURLForDownload:(HozonDownload *)download index:(NSUInteger)index;
- (NSURL *)thumbnailURLForDownload:(HozonDownload *)download;

- (NSURL *)fileURLForDownload:(HozonDownload *)download;
// NO once it was renamed, moved or deleted from outside.
- (BOOL)hasFileForDownload:(HozonDownload *)download;
// A name nothing in the downloads folder has yet, made from the title.
- (NSString *)fileNameForDownload:(HozonDownload *)download extension:(NSString *)extension;
- (NSURL *)downloadsFolder;

- (long long)freeSpace;

@end
