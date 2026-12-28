/*
 * yahoonoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// YahooNoAds - blocks the ads in Yahoo Mail for iOS.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Match.h"
#import "Guard.h"

#ifdef YNA_DEBUG
#define YNA_VERSION @"1.1.0-debug"
#else
#define YNA_VERSION @"1.1.0"
#endif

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
        if (seen.count > 400 || [seen containsObject:line]) return;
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

#pragma mark - Hook helper

static void YNAHook(Class cls, SEL sel, id (^make)(IMP original)) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { YNALogOnce([@"missing " stringByAppendingString:NSStringFromSelector(sel)]); return; }
    IMP original = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(make(original));
    // Adds an override if the method is only inherited, so that the superclass stays untouched.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(m))) method_setImplementation(m, replacement);
}

#pragma mark - Views: ad rows in the message list

static const void *kHiddenKey = &kHiddenKey;

static BOOL YNAIsLabel(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length || text.length > 40) return NO;
    unichar buf[40];
    [text getCharacters:buf range:NSMakeRange(0, text.length)];
    return yna_ad_label(buf, text.length);
}

// An ad row has a view of an ad SDK, or both an ad label and a large picture. A label alone is not
// enough: it could be the subject of a real message.
static BOOL YNAIsAdRow(UIView *cell) {
    const char *name = class_getName(object_getClass(cell));
    if (yna_ad_class(name)) return YES;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:cell];
    BOOL label = NO, picture = NO;
    const char *labelClass = "";
    for (NSUInteger i = 0; i < queue.count && i < 200; i++) {
        UIView *v = queue[i];
        const char *c = class_getName(object_getClass(v));
        if (i && (!strncmp(c, "GADNative", 9) || !strncmp(c, "GADUnified", 10) || !strncmp(c, "DFPBanner", 9) || !strncmp(c, "GADMedia", 8) || !strncmp(c, "GADBanner", 9) || !strncmp(c, "GAMBanner", 9) || !strncmp(c, "SMAd", 4))) {
            YNALogOnce([NSString stringWithFormat:@"ad view %s in %s", c, name]);
            return YES;
        }
        if (!label && (YNAIsLabel(v.accessibilityLabel) || ([v isKindOfClass:UILabel.class] && YNAIsLabel(((UILabel *)v).text)))) {
            label = YES;
            labelClass = c;
        }
        CGSize s = v.bounds.size;
        if (!picture && s.height >= 100 && s.width >= cell.bounds.size.width * 0.6 &&
            ([v isKindOfClass:UIImageView.class] || v.layer.contents)) picture = YES;
        [queue addObjectsFromArray:v.subviews];
    }
    if (label) YNALogOnce([NSString stringWithFormat:@"ad label %s in %s, picture %d", labelClass, name, picture]);
    return label && picture;
}

// The list asks its delegate for row heights by position, so remember where the ads are. An ad row gets 1 pt
// and not 0: the table still makes its cell, so a message that moves to that position is noticed and shown.
@interface YNARows : NSObject
@property (nonatomic) NSMutableSet<NSIndexPath *> *ads;
@property (nonatomic) NSInteger count;
@property (nonatomic) BOOL refreshing;
@end
@implementation YNARows
@end

static const void *kRowsKey = &kRowsKey;

static NSInteger YNARowCount(UITableView *t) {
    NSInteger n = 0, sections = t.numberOfSections;
    for (NSInteger i = 0; i < sections; i++) n += [t numberOfRowsInSection:i];
    return n;
}

static void YNAHookHeights(id delegate) {
    static NSMutableSet *done;
    if (!done) done = [NSMutableSet set];
    Class cls = [delegate class];
    if (!cls || [done containsObject:cls]) return;
    [done addObject:cls];
    for (NSString *name in @[@"tableView:heightForRowAtIndexPath:", @"tableView:estimatedHeightForRowAtIndexPath:"]) {
        SEL sel = NSSelectorFromString(name);
        BOOL has = class_getInstanceMethod(cls, sel) != NULL;
        YNALogOnce([NSString stringWithFormat:@"%@ %@ %d", NSStringFromClass(cls), name, has]);
        if (!has) continue;
        YNAHook(cls, sel, ^id(IMP orig) {
            return ^CGFloat(id me, UITableView *t, NSIndexPath *path) {
                YNARows *rows = objc_getAssociatedObject(t, kRowsKey);
                if (path && [rows.ads containsObject:path]) return 1;
                return ((CGFloat (*)(id, SEL, id, id))orig)(me, sel, t, path);
            };
        });
    }
}

static void YNARefreshHeights(UITableView *t, YNARows *rows) {
    if (rows.refreshing) return;
    rows.refreshing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        rows.refreshing = NO;
        if (!t.window) { [t reloadData]; return; }      // never leave a message at an old ad height
        [UIView performWithoutAnimation:^{
            @try { [t beginUpdates]; [t endUpdates]; }
            @catch (NSException *e) { YNALogOnce([@"heights: " stringByAppendingString:e.name]); [t reloadData]; }
        }];
    });
}

static void YNACollapse(UIView *cell, BOOL ad) {
    if (![cell isKindOfClass:UITableViewCell.class]) return;
    UIView *v = cell.superview;
    while (v && ![v isKindOfClass:UITableView.class]) v = v.superview;
    UITableView *t = (UITableView *)v;
    YNARows *rows = t ? objc_getAssociatedObject(t, kRowsKey) : nil;
    if (!t || (!ad && !rows.ads.count)) return;
    NSIndexPath *path = [t indexPathForCell:(UITableViewCell *)cell];
    if (!path) return;
    if (!rows) {
        rows = [YNARows new];
        rows.ads = [NSMutableSet set];
        rows.count = YNARowCount(t);
        objc_setAssociatedObject(t, kRowsKey, rows, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        YNAHookHeights(t.delegate);
    }
    NSInteger count = YNARowCount(t);
    if (count != rows.count) {                      // rows were added or removed: the positions are stale
        rows.count = count;
        BOOL any = rows.ads.count > 0;
        [rows.ads removeAllObjects];
        if (any && !ad) { YNARefreshHeights(t, rows); return; }
    }
    if (ad == [rows.ads containsObject:path]) return;
    if (ad) [rows.ads addObject:path]; else [rows.ads removeObject:path];
    YNARefreshHeights(t, rows);
}

static void YNACheckCell(UIView *cell, UIView *content) {
    if (!cell.window) return;
    const char *name = class_getName(object_getClass(cell));
    YNALogOnce([@"cell " stringByAppendingString:@(name)]);
    BOOL ad = YNAIsAdRow(cell), was = objc_getAssociatedObject(cell, kHiddenKey) != nil;
    YNACollapse(cell, ad);
    if (ad == was) return;
    // Cells are reused for real messages, so undo everything when the row stops being an ad.
    content.hidden = ad;
    cell.userInteractionEnabled = !ad;
    cell.clipsToBounds = ad;
    objc_setAssociatedObject(cell, kHiddenKey, ad ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (ad) YNALogOnce([@"hidden cell " stringByAppendingString:@(name)]);
}

// Everything else that loads from an ad server, whatever way the task was made.
static void YNAHookResume(Class cls) {
    SEL sel = @selector(resume);
    if (!cls) return;
    YNAHook(cls, sel, ^id(IMP orig) {
        return ^(NSURLSessionTask *me) {
            NSURL *u = me.originalRequest.URL;
            if (u.host) YNALogOnce([@"server " stringByAppendingString:u.host]);
            if (u && yna_blocked(u.host.UTF8String, u.path.UTF8String)) {
                YNALogOnce([@"cancelled " stringByAppendingString:u.host]);
                [me cancel];
            }
            ((void (*)(id, SEL))orig)(me, sel);
        };
    });
}

// The Google ads SDK loads inside a web view, which the hooks above do not see.
// Its loaders report "no ad" instead, the way they do when Google has nothing to show.
// `older` is what the same answer was called in older versions of the SDK, inside older versions of the app.
static void YNAHookGoogle(NSString *className, SEL failed, SEL older) {
    Class cls = NSClassFromString(className);
    SEL load = NSSelectorFromString(@"loadRequest:");
    YNALogOnce([NSString stringWithFormat:@"%@ %@", className, cls ? @"found" : @"not in this app"]);
    if (!cls || !class_getInstanceMethod(cls, load)) return;
    YNAHook(cls, load, ^id(__unused IMP orig) {
        return ^(NSObject *me, __unused id request) {
            YNALogOnce([@"no ad for " stringByAppendingString:className]);
            // A real answer takes a moment too; an instant one could make the app ask again at once.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                SEL get = @selector(delegate);
                if (![me respondsToSelector:get]) return;
                NSObject *delegate = ((id (*)(id, SEL))objc_msgSend)(me, get);
                SEL tell = [delegate respondsToSelector:failed] ? failed : older;
                if (!tell || ![delegate respondsToSelector:tell]) return;
                NSError *none = [NSError errorWithDomain:@"com.google.admob" code:1 userInfo:nil];   // no fill
                ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, tell, me, none);
            });
        };
    });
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

#pragma mark - Report: hold two fingers on an ad to copy what it is made of (names and sizes only, never any text)

static void YNADump(UIView *v, int depth, NSMutableString *out, int *left) {
    if ((*left)-- <= 0) return;
    CGSize s = v.bounds.size;
    BOOL label = YNAIsLabel(v.accessibilityLabel) || ([v isKindOfClass:UILabel.class] && YNAIsLabel(((UILabel *)v).text));
    [out appendFormat:@"%*s%s %.0fx%.0f%@%@%@\n", depth, "", class_getName(object_getClass(v)), s.width, s.height,
        label ? @" AD-LABEL" : @"", v.layer.contents ? @" image" : @"", v.hidden ? @" hidden" : @""];
    for (UIView *c in v.subviews) YNADump(c, depth + 1, out, left);
}

// Names of the app's own classes that have to do with ads.
static void YNADumpClasses(NSMutableString *out) {
    unsigned images = 0;
    const char **image = objc_copyImageNames(&images);
    NSString *app = NSBundle.mainBundle.bundlePath.lastPathComponent;
    int left = 500;
    for (unsigned i = 0; i < images; i++) {
        if (![@(image[i]) containsString:app]) continue;
        unsigned n = 0;
        const char **names = objc_copyClassNamesForImage(image[i], &n);
        for (unsigned k = 0; k < n && left > 0; k++) {
            const char *c = names[k];
            BOOL sdk = !strncmp(c, "GAD", 3) || !strncmp(c, "GAM", 3) || !strncmp(c, "TBL", 3) || strstr(c, "Taboola") || strstr(c, "Prebid");
            BOOL useful = strstr(c, "View") || strstr(c, "Cell") || strstr(c, "Load") || strstr(c, "Fetch") || strstr(c, "Manager") ||
                          strstr(c, "Request") || strstr(c, "Service") || strstr(c, "Provider") || strstr(c, "Placement") || strstr(c, "Unit");
            if (!(sdk || yna_ad_class(c)) || !useful) continue;
            [out appendFormat:@"%s\n", c];
            left--;
        }
        free(names);
    }
    free(image);
}

@interface YNAReporter : NSObject <UIGestureRecognizerDelegate>
@end

@implementation YNAReporter
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(__unused UIGestureRecognizer *)b { return YES; }
- (void)held:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIWindow *w = (UIWindow *)g.view;
    UIView *hit = [w hitTest:[g locationInView:w] withEvent:nil];
    NSMutableString *out = [NSMutableString stringWithFormat:@"YahooNoAds %@ report\n\n[path]\n", YNA_VERSION];
    UIView *row = hit;
    for (UIView *v = hit; v; v = v.superview) {
        [out appendFormat:@"%s %.0fx%.0f\n", class_getName(object_getClass(v)), v.bounds.size.width, v.bounds.size.height];
        if (v.bounds.size.height < w.bounds.size.height * 0.8) row = v;
    }
    for (UIResponder *x = hit; x; x = x.nextResponder)
        if ([x isKindOfClass:UIViewController.class]) [out appendFormat:@"controller %s\n", class_getName(object_getClass(x))];
    int left = 250;
    [out appendString:@"\n[row]\n"];
    if (row) YNADump(row, 0, out, &left);
    [out appendString:@"\n[log]\n"];
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *log = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"YahooNoAds.log"] encoding:NSUTF8StringEncoding error:nil] ?: @"none";
    NSRange last = [log rangeOfString:@"loaded " options:NSBackwardsSearch];     // this launch only
    [out appendString:last.location == NSNotFound ? log : [log substringFromIndex:last.location]];
    [out appendString:@"\n[classes]\n"];
    YNADumpClasses(out);
    UIPasteboard.generalPasteboard.string = out;

    BOOL he = [NSLocale.preferredLanguages.firstObject hasPrefix:@"he"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"YahooNoAds"
        message:he ? @"הדוח הועתק. אפשר להדביק אותו עכשיו." : @"Report copied. You can paste it now." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:he ? @"אישור" : @"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = w.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:a animated:YES completion:nil];
}
@end

#ifdef YNA_DEBUG
// Diagnostic build only: a visible button that shares the report as a file.
@interface YNADebugButton : UIButton
@end
@implementation YNADebugButton
- (void)tapped {
    UIWindow *w = self.window;
    NSMutableString *out = [NSMutableString stringWithFormat:@"YahooNoAds %@ report\n\n[log]\n", YNA_VERSION];
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    [out appendString:[NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"YahooNoAds.log"] encoding:NSUTF8StringEncoding error:nil] ?: @"none"];
    for (UIWindow *x in w.windowScene.windows) {
        int left = 1500;
        [out appendFormat:@"\n[window %s root %s]\n", class_getName(object_getClass(x)), class_getName(object_getClass(x.rootViewController))];
        if (!x.hidden) YNADump(x, 0, out, &left);
    }
    [out appendString:@"\n[classes]\n"];
    YNADumpClasses(out);
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"YahooNoAds-report.txt"]];
    BOOL saved = [out writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    UIPasteboard.generalPasteboard.string = out;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[saved ? file : out] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self;
    UIViewController *top = w.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:share animated:YES completion:nil];
    [self setTitle:@"\u05D4\u05D5\u05E2\u05EA\u05E7" forState:UIControlStateNormal];     // "copied"
}
@end

static void YNAStartDebugButton(void) {
    static YNADebugButton *button;
    [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(__unused NSTimer *t) {
        UIWindow *target = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows)
                if (!w.hidden && w.rootViewController && w.windowLevel == UIWindowLevelNormal && (w.isKeyWindow || !target)) target = w;
        }
        if (!target) return;
        if (!button) {
            button = [YNADebugButton buttonWithType:UIButtonTypeCustom];
            [button setTitle:@"\u05D3\u05D5\u05D7" forState:UIControlStateNormal];     // "report"
            button.titleLabel.font = [UIFont boldSystemFontOfSize:17];
            button.backgroundColor = UIColor.systemRedColor;
            button.layer.cornerRadius = 32;
            [button addTarget:button action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
        }
        button.frame = CGRectMake(target.bounds.size.width - 76, target.bounds.size.height * 0.62, 64, 64);
        if (button.superview != target) [target addSubview:button];
        [target bringSubviewToFront:button];
    }];
}
#endif

static void YNAStartReporter(void) {
#ifdef YNA_DEBUG
    YNAStartDebugButton();
#endif
    static YNAReporter *reporter;
    static NSHashTable<UIWindow *> *seen;
    reporter = [YNAReporter new];
    seen = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        UIWindow *w = n.object;
        if (![w isKindOfClass:UIWindow.class] || [seen containsObject:w]) return;
        [seen addObject:w];
        UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:reporter action:@selector(held:)];
        g.numberOfTouchesRequired = 2;
        g.minimumPressDuration = 1;
        g.allowableMovement = 40;
        g.cancelsTouchesInView = NO;
        g.delegate = reporter;
        [w addGestureRecognizer:g];
    }];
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
        YNAStartReporter();
        if (level >= YNA_OFF) return;

        YNAHookSession(NSClassFromString(@"NSURLSession"));
        YNAHookSession(NSClassFromString(@"__NSURLSessionLocal"));   // the class that apps really get
        YNAHookResume(NSClassFromString(@"__NSCFLocalSessionTask") ?: NSClassFromString(@"NSURLSessionTask"));
        if (level >= YNA_NETWORK_ONLY) return;

        YNAHookGoogle(@"GADAdLoader", NSSelectorFromString(@"adLoader:didFailToReceiveAdWithError:"), NULL);
        YNAHookGoogle(@"GADBannerView", NSSelectorFromString(@"bannerView:didFailToReceiveAdWithError:"),
                      NSSelectorFromString(@"adView:didFailToReceiveAdWithError:"));

        Class table = NSClassFromString(@"UITableViewCell"), grid = NSClassFromString(@"UICollectionViewCell");
        for (Class cls in @[table, grid])
            for (NSString *name in @[@"didMoveToWindow", @"layoutSubviews"]) {
                SEL sel = NSSelectorFromString(name);
                YNAHook(cls, sel, ^id(IMP orig) {
                    return ^(UITableViewCell *me) {             // contentView exists in both classes
                        ((void (*)(id, SEL))orig)(me, sel);
                        YNACheckCell(me, me.contentView);
                    };
                });
            }

        // Rows that measure themselves also lose their height, so that no gap is left.
        SEL fit = @selector(preferredLayoutAttributesFittingAttributes:);
        YNAHook(grid, fit, ^id(IMP orig) {
            return ^UICollectionViewLayoutAttributes *(UICollectionViewCell *me, UICollectionViewLayoutAttributes *a) {
                UICollectionViewLayoutAttributes *x = ((id (*)(id, SEL, id))orig)(me, fit, a);
                if (!x || !YNAIsAdRow(me)) return x;
                x = [x copy];
                x.size = CGSizeMake(x.size.width, 1);
                return x;
            };
        });
        SEL size = @selector(systemLayoutSizeFittingSize:withHorizontalFittingPriority:verticalFittingPriority:);
        // Yahoo's own ad rows may measure themselves in their own class.
        for (NSString *name in @[@"MailTine.YMUItemListLargeAdCell", @"MailTine.YMUItemListSmallAdCell", @"MailTine.GamepadInlineAdCell",
                                 @"MailTine.TOMPremiumAdCellOrbit", @"MailTine.TopOfMessageSmallAdCell",
                                 @"MailTine.TopOfMessageSponsoredEventAdCell", @"YMUAdViewCell"]) {
            Class cls = NSClassFromString(name);
            if (![cls isSubclassOfClass:table]) continue;
            YNAHook(cls, size, ^id(__unused IMP orig) {
                return ^CGSize(__unused id me, CGSize target, __unused float h, __unused float v) { return CGSizeMake(target.width, 1); };
            });
        }
        YNAHook(table, size, ^id(IMP orig) {
            return ^CGSize(UITableViewCell *me, CGSize target, float h, float v) {
                CGSize x = ((CGSize (*)(id, SEL, CGSize, float, float))orig)(me, size, target, h, v);
                if (YNAIsAdRow(me)) x.height = 1;
                return x;
            };
        });
    }
}
