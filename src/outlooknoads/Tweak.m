// OutlookNoAds - blocks the ads in Outlook for iOS.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Match.h"
#import "Guard.h"

#define ONA_VERSION @"1.0.2"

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

#pragma mark - Network: requests to ad servers go to a closed local port, so they fail like an ordinary lost connection

static NSURL *ONAURL(NSURL *u) {
    if (!u || !ona_blocked_host(u.host.UTF8String)) return u;
    ONALogOnce([@"blocked " stringByAppendingString:u.host]);
    return [NSURL URLWithString:@"https://127.0.0.1:1/"];
}

static NSURLRequest *ONARequest(NSURLRequest *r) {
    NSURL *u = r.URL, *to = ONAURL(u);
    if (to == u) return r;
    NSMutableURLRequest *m = [r mutableCopy];
    m.URL = to;
    return m;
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

static void ONAHookSession(Class cls) {
    if (!cls) return;
    for (NSString *name in @[@"dataTaskWithRequest:", @"dataTaskWithURL:"]) {
        SEL sel = NSSelectorFromString(name);
        BOOL url = [name containsString:@"URL"];
        ONAHook(cls, sel, ^id(IMP orig) {
            return ^id(id me, id what) {
                return ((id (*)(id, SEL, id))orig)(me, sel, url ? (id)ONAURL(what) : (id)ONARequest(what));
            };
        });
    }
    for (NSString *name in @[@"dataTaskWithRequest:completionHandler:", @"dataTaskWithURL:completionHandler:",
                             @"uploadTaskWithRequest:fromData:"]) {
        SEL sel = NSSelectorFromString(name);
        BOOL url = [name containsString:@"URL"];
        ONAHook(cls, sel, ^id(IMP orig) {
            return ^id(id me, id what, id second) {
                return ((id (*)(id, SEL, id, id))orig)(me, sel, url ? (id)ONAURL(what) : (id)ONARequest(what), second);
            };
        });
    }
    SEL up = @selector(uploadTaskWithRequest:fromData:completionHandler:);
    ONAHook(cls, up, ^id(IMP orig) {
        return ^id(id me, NSURLRequest *r, id body, id done) {
            return ((id (*)(id, SEL, id, id, id))orig)(me, up, ONARequest(r), body, done);
        };
    });
}

#pragma mark - Crash guard

static NSString *ONAStatePath(void) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@"OutlookNoAds-" ONA_VERSION @".plist"];   // a new version starts fresh
}

static void ONASave(ona_guard g) {
    [@{ @"level": @(g.level), @"strikes": @(g.strikes), @"pending": @(g.pending) } writeToFile:ONAStatePath() atomically:YES];
}

static int ONAStartGuard(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:ONAStatePath()];
    __block ona_guard g = { [d[@"level"] intValue], [d[@"strikes"] intValue], [d[@"pending"] intValue] };
    ona_guard_launch(&g);
    ONASave(g);
    void (^ok)(void) = ^{
        if (!g.pending) return;
        ona_guard_ok(&g);
        ONASave(g);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ok);
    // Leaving the app, or a launch in the background, is not a crash.
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n) { ok(); }];
    [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n) { ok(); }];
    [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n) {
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) ok();
    }];
    return g.level;
}

__attribute__((constructor)) static void ONAInit(void) {
    @autoreleasepool {
        int level = ONAStartGuard();
        ONALogOnce([NSString stringWithFormat:@"loaded %@ in Outlook %@, iOS %@, level %d", ONA_VERSION,
                    NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"],
                    NSProcessInfo.processInfo.operatingSystemVersionString, level]);
        if (level >= ONA_OFF) return;

        ONAHookSession(NSClassFromString(@"NSURLSession"));
        ONAHookSession(NSClassFromString(@"__NSURLSessionLocal"));   // the class that apps really get
        if (level >= ONA_NETWORK_ONLY) return;

        SEL move = @selector(didMoveToWindow);
        ONAHook(NSClassFromString(@"UITableViewCell"), move, ^id(IMP orig) {
            return ^(UITableViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                ONACheckCell(me, me.contentView);
            };
        });
        ONAHook(NSClassFromString(@"UICollectionViewCell"), move, ^id(IMP orig) {
            return ^(UICollectionViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                ONACheckCell(me, me.contentView);
            };
        });
    }
}
