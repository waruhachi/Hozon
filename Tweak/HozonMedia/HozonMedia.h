#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSErrorDomain const HozonErrorDomain;

FOUNDATION_EXPORT NSError *HozonError(NSString *message);
// Downloads that go on in the background can't be from anywhere else.
FOUNDATION_EXPORT BOOL HozonIsWebURL(NSURL *URL);

// A video on a page, and what its site expects a request for it to carry.
@interface HozonMedia : NSObject

// Several when the page only shows a blob: address and the streams it loaded
// have to be tried in turn.
@property (nonatomic, copy) NSArray<NSURL *> *URLs;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSURL *pageURL;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy) NSArray<NSHTTPCookie *> *cookies;

// Adds the headers and only the cookies meant for that address.
- (NSDictionary<NSString *, NSString *> *)headersForURL:(NSURL *)URL;

@end
