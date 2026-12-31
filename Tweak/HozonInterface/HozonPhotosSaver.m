#import "HozonPhotosSaver.h"

@implementation HozonPhotosSaver

+ (BOOL)canSaveVideoAtURL:(NSURL *)URL {
	return URL.path && UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(URL.path);
}

+ (void)saveVideoAtURL:(NSURL *)URL completion:(void (^)(NSError *))completion {
	if (![self canSaveVideoAtURL:URL]) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) completion(HozonError(HozonLocalizedString(@"error.photos_format", @"Photos can't open this kind of video.")));
		});
		return;
	}

	UISaveVideoAtPathToSavedPhotosAlbum(URL.path, self, @selector(video:didFinishSavingWithError:contextInfo:), completion ? (void *)CFBridgingRetain([completion copy]) : NULL);
}

+ (void)video:(NSString *)path didFinishSavingWithError:(NSError *)error contextInfo:(void *)context {
	void (^completion)(NSError *) = context ? CFBridgingRelease(context) : nil;
	if (!completion) return;

	dispatch_async(dispatch_get_main_queue(), ^{
		completion(error);
	});
}

@end
