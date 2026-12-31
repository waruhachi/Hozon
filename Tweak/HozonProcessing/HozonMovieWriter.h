#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>

#import "../../Shared/HozonLocalization/HozonLocalization.h"
#import "../HozonMedia/HozonMedia.h"
#import "HozonSampleTrack.h"

@interface HozonMovieWriter : NSObject

// Puts the tracks in one file as they are, without converting anything.
+ (BOOL)writeTracks:(NSArray<id<HozonSampleTrack>> *)tracks toURL:(NSURL *)URL error:(NSError **)error;

@end
