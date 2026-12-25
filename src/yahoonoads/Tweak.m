// YahooNoAds - blocks the ads in Yahoo Mail for iOS.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Match.h"

#define YNA_VERSION @"1.0.0"

#pragma mark - Log (server and class names only, never mail content or full addresses)

static void YNALogOnce(NSString *line) {
    static dispatch_queue_t queue;
    static NSMutableSet<NSString *> *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.omri.yahoonoads.log", DISPATCH_QUEUE_SERIAL);
        seen = [NSMutableSet set];
    });
    dispatch_async(queue, ^{
        if (seen.count > 200 || [seen containsObject:line]) return;
        [seen addObject:line];
        NSLog(@"[YahooNoAds] %@", line);
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *path = [dir stringByAppendingPathComponent:@"YahooNoAds.log"];
        if (!path) return;
        NSData *d = [[NSString stringWithFormat:@"%@ %@\n", NSDate.date, line] dataUsingEncoding:NSUTF8StringEncoding];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!h || [h seekToEndOfFile] > 64 * 1024) {
            [h closeFile];
            [d writeToFile:path atomically:YES];
            return;
        }
        [h writeData:d];
        [h closeFile];
    });
}

#pragma mark - Network: requests to ad servers fail at once, as if there were no connection

@interface YNABlockProtocol : NSURLProtocol
@end

@implementation YNABlockProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return yna_blocked(request.URL.host.UTF8String, request.URL.path.UTF8String);
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    YNALogOnce([@"blocked " stringByAppendingString:self.request.URL.host ?: @"?"]);
    [self.client URLProtocol:self didFailWithError:
        [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotConnectToHost userInfo:nil]];
}
- (void)stopLoading {}
@end

static NSURLSessionConfiguration *YNAConfig(NSURLSessionConfiguration *c) {
    if (!c || c.identifier) return c;           // background sessions do not use protocol classes
    NSArray *old = c.protocolClasses ?: @[];
    if ([old containsObject:YNABlockProtocol.class]) return c;
    NSURLSessionConfiguration *copy = [c copy];
    copy.protocolClasses = [@[YNABlockProtocol.class] arrayByAddingObjectsFromArray:old];
    return copy;
}

#pragma mark - Views: blank an ad row that was cached before the tweak was installed

static void YNACheckCell(UIView *cell, UIView *content) {
    if (!cell.window) return;
    const char *name = class_getName(object_getClass(cell));
    if (!yna_ad_class(name)) return;
    content.hidden = YES;
    cell.userInteractionEnabled = NO;
    YNALogOnce([@"hidden cell " stringByAppendingString:@(name)]);
}

#pragma mark - Hooks

static void YNAHook(Class cls, SEL sel, id (^make)(IMP original)) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { YNALogOnce([@"missing " stringByAppendingString:NSStringFromSelector(sel)]); return; }
    IMP original = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(make(original));
    // Adds an override if the method is only inherited, so that the superclass stays untouched.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(m))) method_setImplementation(m, replacement);
}

// The Google ads SDK loads its ads in a web view, which the block above does not see.
// Its loaders report "no ad" instead, the same way they do when Google has nothing to show.
static void YNAHookGoogle(NSString *className, SEL failed) {
    Class cls = NSClassFromString(className);
    SEL load = NSSelectorFromString(@"loadRequest:");
    if (!cls || !class_getInstanceMethod(cls, load)) return;
    YNAHook(cls, load, ^id(__unused IMP orig) {
        return ^(NSObject *me, __unused id request) {
            YNALogOnce([@"no ad for " stringByAppendingString:className]);
            dispatch_async(dispatch_get_main_queue(), ^{
                SEL get = @selector(delegate);
                if (![me respondsToSelector:get]) return;
                NSObject *delegate = ((id (*)(id, SEL))objc_msgSend)(me, get);
                if (![delegate respondsToSelector:failed]) return;
                NSError *none = [NSError errorWithDomain:@"com.google.admob" code:1 userInfo:nil];   // no fill
                ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, failed, me, none);
            });
        };
    });
}

__attribute__((constructor)) static void YNAInit(void) {
    @autoreleasepool {
        [NSURLProtocol registerClass:YNABlockProtocol.class];           // the shared session

        Class session = object_getClass(NSURLSession.class);
        SEL s1 = @selector(sessionWithConfiguration:);
        YNAHook(session, s1, ^id(IMP orig) {
            return ^NSURLSession *(id me, NSURLSessionConfiguration *c) {
                return ((NSURLSession *(*)(id, SEL, id))orig)(me, s1, YNAConfig(c));
            };
        });
        SEL s2 = @selector(sessionWithConfiguration:delegate:delegateQueue:);
        YNAHook(session, s2, ^id(IMP orig) {
            return ^NSURLSession *(id me, NSURLSessionConfiguration *c, id delegate, NSOperationQueue *q) {
                return ((NSURLSession *(*)(id, SEL, id, id, id))orig)(me, s2, YNAConfig(c), delegate, q);
            };
        });

        SEL move = @selector(didMoveToWindow);
        YNAHook(UITableViewCell.class, move, ^id(IMP orig) {
            return ^(UITableViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                YNACheckCell(me, me.contentView);
            };
        });
        YNAHook(UICollectionViewCell.class, move, ^id(IMP orig) {
            return ^(UICollectionViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                YNACheckCell(me, me.contentView);
            };
        });

        YNAHookGoogle(@"GADAdLoader", NSSelectorFromString(@"adLoader:didFailToReceiveAdWithError:"));
        YNAHookGoogle(@"GADBannerView", NSSelectorFromString(@"bannerView:didFailToReceiveAdWithError:"));

        YNALogOnce([NSString stringWithFormat:@"loaded %@ in Yahoo Mail %@", YNA_VERSION,
                    NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]]);
    }
}
