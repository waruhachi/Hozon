#import "HozonMedia.h"

NSErrorDomain const HozonErrorDomain = @"moe.waru.hozon";

NSError *HozonError(NSString *message) {
	return [NSError errorWithDomain:HozonErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

BOOL HozonIsWebURL(NSURL *URL) {
	NSString *scheme = URL.scheme.lowercaseString;
	return [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
}

static BOOL HozonCookieMatchesURL(NSHTTPCookie *cookie, NSURL *URL) {
	NSString *host = URL.host.lowercaseString;
	NSString *domain = cookie.domain.lowercaseString;
	if (!host.length || !domain.length) return NO;

	if ([domain hasPrefix:@"."]) {
		if (![host isEqualToString:[domain substringFromIndex:1]] && ![host hasSuffix:domain]) return NO;
	} else if (![host isEqualToString:domain]) {
		return NO;
	}

	if (cookie.secure && ![URL.scheme.lowercaseString isEqualToString:@"https"]) return NO;

	NSString *cookiePath = cookie.path.length ? cookie.path : @"/";
	NSString *path = URL.path.length ? URL.path : @"/";
	if (![path hasPrefix:cookiePath]) return NO;

	return [cookiePath hasSuffix:@"/"] || path.length == cookiePath.length || [path characterAtIndex:cookiePath.length] == '/';
}

@implementation HozonMedia

- (NSDictionary<NSString *, NSString *> *)headersForURL:(NSURL *)URL {
	NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:self.headers ?: @{}];

	NSMutableArray *cookies = [NSMutableArray array];
	for (NSHTTPCookie *cookie in self.cookies) {
		if (HozonCookieMatchesURL(cookie, URL)) [cookies addObject:cookie];
	}

	if (cookies.count) [headers addEntriesFromDictionary:[NSHTTPCookie requestHeaderFieldsWithCookies:cookies]];

	return headers;
}

@end
