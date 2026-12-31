#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

#import "HozonFragmentSource.h"
#import "HozonMovieWriter.h"
#import "HozonPartReader.h"
#import "HozonStreamSource.h"

// Turns what was downloaded into a file that opens anywhere.
@interface HozonAssembler : NSObject

// The result is in the work folder, named after what's in it. Blocks.
+ (NSURL *)assembleParts:(NSArray<HozonDownloadPart *> *)parts files:(NSArray<NSURL *> *)files stream:(BOOL)stream workFolder:(NSURL *)workFolder error:(NSError **)error;

+ (void)writeThumbnailOfVideo:(NSURL *)video toURL:(NSURL *)URL;

@end
