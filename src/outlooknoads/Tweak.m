// OutlookNoAds - blocks the ads in Outlook for iOS.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Match.h"

#define ONA_VERSION @"1.0.0"

#pragma mark - Log (server and class names only, never mail content or full addresses)

static void ONALogOnce(NSString *line) {
    static dispatch_queue_t queue;
    static NSMutableSet<NSString *> *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.omri.outlooknoads.log", DISPATCH_QUEUE_SERIAL);
        seen = [NSMutableSet set];
    });
    dispatch_async(queue, ^{
        if (seen.count > 200 || [seen containsObject:line]) return;
        [seen addObject:line];
        NSLog(@"[OutlookNoAds] %@", line);
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *path = [dir stringByAppendingPathComponent:@"OutlookNoAds.log"];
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

@interface ONABlockProtocol : NSURLProtocol
@end

@implementation ONABlockProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return ona_blocked_host(request.URL.host.UTF8String);
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    ONALogOnce([@"blocked " stringByAppendingString:self.request.URL.host ?: @"?"]);
    [self.client URLProtocol:self didFailWithError:
        [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotConnectToHost userInfo:nil]];
}
- (void)stopLoading {}
@end

static NSURLSessionConfiguration *ONAConfig(NSURLSessionConfiguration *c) {
    if (!c || c.identifier) return c;           // background sessions do not use protocol classes
    NSArray *old = c.protocolClasses ?: @[];
    if ([old containsObject:ONABlockProtocol.class]) return c;
    NSURLSessionConfiguration *copy = [c copy];
    copy.protocolClasses = [@[ONABlockProtocol.class] arrayByAddingObjectsFromArray:old];
    return copy;
}

#pragma mark - Views: blank an ad row that was cached before the tweak was installed

static void ONACheckCell(UIView *cell, UIView *content) {
    if (!cell.window) return;
    const char *name = class_getName(object_getClass(cell));
    if (!ona_ad_class(name)) return;
    content.hidden = YES;
    cell.userInteractionEnabled = NO;
    ONALogOnce([@"hidden cell " stringByAppendingString:@(name)]);
}

#pragma mark - Hooks

static void ONAHook(Class cls, SEL sel, id (^make)(IMP original)) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { ONALogOnce([@"missing " stringByAppendingString:NSStringFromSelector(sel)]); return; }
    IMP original = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(make(original));
    // Adds an override if the method is only inherited, so that the superclass stays untouched.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(m))) method_setImplementation(m, replacement);
}

__attribute__((constructor)) static void ONAInit(void) {
    @autoreleasepool {
        [NSURLProtocol registerClass:ONABlockProtocol.class];           // the shared session

        Class session = object_getClass(NSURLSession.class);
        SEL s1 = @selector(sessionWithConfiguration:);
        ONAHook(session, s1, ^id(IMP orig) {
            return ^NSURLSession *(id me, NSURLSessionConfiguration *c) {
                return ((NSURLSession *(*)(id, SEL, id))orig)(me, s1, ONAConfig(c));
            };
        });
        SEL s2 = @selector(sessionWithConfiguration:delegate:delegateQueue:);
        ONAHook(session, s2, ^id(IMP orig) {
            return ^NSURLSession *(id me, NSURLSessionConfiguration *c, id delegate, NSOperationQueue *q) {
                return ((NSURLSession *(*)(id, SEL, id, id, id))orig)(me, s2, ONAConfig(c), delegate, q);
            };
        });

        SEL move = @selector(didMoveToWindow);
        ONAHook(UITableViewCell.class, move, ^id(IMP orig) {
            return ^(UITableViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                ONACheckCell(me, me.contentView);
            };
        });
        ONAHook(UICollectionViewCell.class, move, ^id(IMP orig) {
            return ^(UICollectionViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                ONACheckCell(me, me.contentView);
            };
        });

        ONALogOnce([NSString stringWithFormat:@"loaded %@ in Outlook %@", ONA_VERSION,
                    NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]]);
    }
}
