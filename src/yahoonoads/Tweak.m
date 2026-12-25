// YahooNoAds - blocks the ads in Yahoo Mail for iOS.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Match.h"
#import "Guard.h"

#define YNA_VERSION @"1.0.1"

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

#pragma mark - Network: requests to ad servers go to a closed local port, so they fail like an ordinary lost connection

static NSURL *YNAURL(NSURL *u) {
    if (!u || !yna_blocked(u.host.UTF8String, u.path.UTF8String)) return u;
    YNALogOnce([@"blocked " stringByAppendingString:u.host]);
    return [NSURL URLWithString:@"https://127.0.0.1:1/"];
}

static NSURLRequest *YNARequest(NSURLRequest *r) {
    NSURL *u = r.URL, *to = YNAURL(u);
    if (to == u) return r;
    NSMutableURLRequest *m = [r mutableCopy];
    m.URL = to;
    return m;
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

static void YNAHookSession(Class cls) {
    if (!cls) return;
    for (NSString *name in @[@"dataTaskWithRequest:", @"dataTaskWithURL:"]) {
        SEL sel = NSSelectorFromString(name);
        BOOL url = [name containsString:@"URL"];
        YNAHook(cls, sel, ^id(IMP orig) {
            return ^id(id me, id what) {
                return ((id (*)(id, SEL, id))orig)(me, sel, url ? (id)YNAURL(what) : (id)YNARequest(what));
            };
        });
    }
    for (NSString *name in @[@"dataTaskWithRequest:completionHandler:", @"dataTaskWithURL:completionHandler:",
                             @"uploadTaskWithRequest:fromData:"]) {
        SEL sel = NSSelectorFromString(name);
        BOOL url = [name containsString:@"URL"];
        YNAHook(cls, sel, ^id(IMP orig) {
            return ^id(id me, id what, id second) {
                return ((id (*)(id, SEL, id, id))orig)(me, sel, url ? (id)YNAURL(what) : (id)YNARequest(what), second);
            };
        });
    }
    SEL up = @selector(uploadTaskWithRequest:fromData:completionHandler:);
    YNAHook(cls, up, ^id(IMP orig) {
        return ^id(id me, NSURLRequest *r, id body, id done) {
            return ((id (*)(id, SEL, id, id, id))orig)(me, up, YNARequest(r), body, done);
        };
    });
}

#pragma mark - Crash guard

static NSString *YNAStatePath(void) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@"YahooNoAds-" YNA_VERSION @".plist"];   // a new version starts fresh
}

static void YNASave(yna_guard g) {
    [@{ @"level": @(g.level), @"strikes": @(g.strikes), @"pending": @(g.pending) } writeToFile:YNAStatePath() atomically:YES];
}

static int YNAStartGuard(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:YNAStatePath()];
    __block yna_guard g = { [d[@"level"] intValue], [d[@"strikes"] intValue], [d[@"pending"] intValue] };
    yna_guard_launch(&g);
    YNASave(g);
    void (^ok)(void) = ^{
        if (!g.pending) return;
        yna_guard_ok(&g);
        YNASave(g);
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

__attribute__((constructor)) static void YNAInit(void) {
    @autoreleasepool {
        int level = YNAStartGuard();
        YNALogOnce([NSString stringWithFormat:@"loaded %@ in Yahoo Mail %@, iOS %@, level %d", YNA_VERSION,
                    NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"],
                    NSProcessInfo.processInfo.operatingSystemVersionString, level]);
        if (level >= YNA_OFF) return;

        YNAHookSession(NSClassFromString(@"NSURLSession"));
        YNAHookSession(NSClassFromString(@"__NSURLSessionLocal"));   // the class that apps really get
        if (level >= YNA_NETWORK_ONLY) return;

        SEL move = @selector(didMoveToWindow);
        YNAHook(NSClassFromString(@"UITableViewCell"), move, ^id(IMP orig) {
            return ^(UITableViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                YNACheckCell(me, me.contentView);
            };
        });
        YNAHook(NSClassFromString(@"UICollectionViewCell"), move, ^id(IMP orig) {
            return ^(UICollectionViewCell *me) {
                ((void (*)(id, SEL))orig)(me, move);
                YNACheckCell(me, me.contentView);
            };
        });
    }
}
