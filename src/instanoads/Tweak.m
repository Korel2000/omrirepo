/*
 * instanoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// InstaNoAds - removes the ads in Instagram: feed, Explore, Reels and stories.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Match.h"
#import "Guard.h"

#define INA_VERSION @"1.0.0"

#pragma mark - Log (server and class names only, never mail content or full addresses)

static void INALogOnce(NSString *line) {
    static dispatch_queue_t queue;
    static NSMutableSet<NSString *> *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.omri.instanoads.log", DISPATCH_QUEUE_SERIAL);
        seen = [NSMutableSet set];
    });
    dispatch_async(queue, ^{
        if (seen.count > 400 || [seen containsObject:line]) return;
        [seen addObject:line];
        NSLog(@"[InstaNoAds] %@", line);
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *path = [dir stringByAppendingPathComponent:@"InstaNoAds.log"];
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

#pragma mark - Hook helper

static void INAHook(Class cls, SEL sel, id (^make)(IMP original)) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { INALogOnce([@"missing " stringByAppendingString:NSStringFromSelector(sel)]); return; }
    IMP original = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(make(original));
    // Adds an override if the method is only inherited, so that the superclass stays untouched.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(m))) method_setImplementation(m, replacement);
}

#pragma mark - Lists: the feed, Explore and Reels ask a data source for their items; ads are taken out of the answer

static BOOL INABool(id obj, SEL sel) {
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NO;
    char type[8] = {0};
    method_getReturnType(m, type, sizeof type);
    if (type[0] != 'B' && type[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))method_getImplementation(m))(obj, sel);
}

static BOOL INAIsAd(id obj) {
    if (ina_ad_class(class_getName(object_getClass(obj)))) return YES;
    if (INABool(obj, NSSelectorFromString(@"isSponsored")) || INABool(obj, NSSelectorFromString(@"isSponsoredApp"))) return YES;
    // Explore wraps its items.
    static Class grid;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ grid = NSClassFromString(@"IGDiscoveryGridItem"); });
    SEL model = NSSelectorFromString(@"model");
    if (grid && [obj isKindOfClass:grid] && [obj respondsToSelector:model]) {
        id inner = ((id (*)(id, SEL))[obj methodForSelector:model])(obj, model);
        return inner && ina_ad_class(class_getName(object_getClass(inner)));
    }
    return NO;
}

static NSArray *INAFilter(NSArray *items) {
    if (![items isKindOfClass:NSArray.class]) return items;
    NSMutableArray *kept = nil;                      // most lists have no ads: then return them untouched
    for (NSUInteger i = 0; i < items.count; i++) {
        id obj = items[i];
        BOOL ad = INAIsAd(obj);
        INALogOnce([NSString stringWithFormat:@"%@ %s", ad ? @"removed" : @"item", class_getName(object_getClass(obj))]);
        if (ad && !kept) kept = [[items subarrayWithRange:NSMakeRange(0, i)] mutableCopy];
        else if (!ad) [kept addObject:obj];
    }
    return kept ? [kept copy] : items;
}

static void INAHookList(Class cls) {
    static NSMutableSet *done;
    if (!done) done = [NSMutableSet set];
    SEL sel = NSSelectorFromString(@"objectsForListAdapter:");
    if (!cls || [done containsObject:cls] || !class_getInstanceMethod(cls, sel)) return;
    [done addObject:cls];
    INALogOnce([@"list " stringByAppendingString:NSStringFromClass(cls)]);
    INAHook(cls, sel, ^id(IMP orig) {
        return ^NSArray *(id me, id adapter) { return INAFilter(((id (*)(id, SEL, id))orig)(me, sel, adapter)); };
    });
}

static void INAHookLists(void) {
    for (NSString *name in @[@"IGMainFeedListAdapterDataSource", @"IGSundialFeedDataSource", @"IGContextualFeedViewController",
                             @"IGVideoFeedViewController", @"IGChainingFeedViewController", @"IGExploreListKitDataSource",
                             @"IGExploreViewControllerSwift.IGExploreListKitDataSource"])
        INAHookList(NSClassFromString(name));
    // Instagram renames these classes now and then, so also take a feed-like source when it is connected.
    SEL set = @selector(setDataSource:);
    Class adapter = NSClassFromString(@"IGListAdapter");
    if (!adapter || !class_getInstanceMethod(adapter, set)) { INALogOnce(@"no IGListAdapter"); return; }
    INAHook(adapter, set, ^id(IMP orig) {
        return ^(id me, id source) {
            Class cls = [source class];
            NSString *name = cls ? NSStringFromClass(cls) : @"";
            for (NSString *word in @[@"Feed", @"Sundial", @"Explore", @"Clips"])
                if ([name containsString:word]) { INAHookList(cls); break; }
            ((void (*)(id, SEL, id))orig)(me, set, source);
        };
    });
}

#pragma mark - Stories and Reels: ads come from their own loaders, which are left out

static void INAReturnNil(NSString *className, NSString *selector) {
    Class cls = NSClassFromString(className);
    SEL sel = NSSelectorFromString(selector);
    BOOL found = cls && class_getInstanceMethod(cls, sel);
    INALogOnce([NSString stringWithFormat:@"%@ %@", className, found ? @"off" : @"not in this version"]);
    if (found) INAHook(cls, sel, ^id(__unused IMP orig) { return ^id(__unused id me) { return nil; }; });
}

static void INAHookLoaders(void) {
    INAReturnNil(@"IGStoryAdPool", @"initWithUserSession:");
    INAReturnNil(@"IGStoryAdsManager", @"initWithUserSession:storyViewerLoggingContext:storyFullscreenSectionLoggingContext:viewController:");
    INAReturnNil(@"IGStoryAdsFetcher", @"initWithUserSession:delegate:");
    INAReturnNil(@"IGStoryAdsResponseParser", @"parsedObjectFromResponse:");
    INAReturnNil(@"IGSundialAdsResponseParser", @"parsedObjectFromResponse:");
}

#pragma mark - Report: hold two fingers on an ad to copy what it is made of (names and sizes only, never any text)

static void INADump(UIView *v, int depth, NSMutableString *out, int *left) {
    if ((*left)-- <= 0) return;
    CGSize s = v.bounds.size;
    [out appendFormat:@"%*s%s %.0fx%.0f%@%@\n", depth, "", class_getName(object_getClass(v)), s.width, s.height,
        v.layer.contents ? @" image" : @"", v.hidden ? @" hidden" : @""];
    for (UIView *c in v.subviews) INADump(c, depth + 1, out, left);
}

// Names of the app's own classes that have to do with ads.
static void INADumpClasses(NSMutableString *out) {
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
            BOOL sdk = strstr(c, "Sponsored") != NULL;
            BOOL useful = strstr(c, "View") || strstr(c, "Cell") || strstr(c, "Load") || strstr(c, "Fetch") || strstr(c, "Manager") ||
                          strstr(c, "Request") || strstr(c, "Service") || strstr(c, "Provider") || strstr(c, "Placement") || strstr(c, "Unit") ||
                          strstr(c, "Item") || strstr(c, "Pool") || strstr(c, "Parser") || strstr(c, "Model") || strstr(c, "Source");
            if (!(sdk || ina_ad_class(c)) || !useful) continue;
            [out appendFormat:@"%s\n", c];
            left--;
        }
        free(names);
    }
    free(image);
}

@interface INAReporter : NSObject <UIGestureRecognizerDelegate>
@end

@implementation INAReporter
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(__unused UIGestureRecognizer *)b { return YES; }
- (void)held:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIWindow *w = (UIWindow *)g.view;
    UIView *hit = [w hitTest:[g locationInView:w] withEvent:nil];
    NSMutableString *out = [NSMutableString stringWithFormat:@"InstaNoAds %@ report\n\n[path]\n", INA_VERSION];
    UIView *row = hit;
    for (UIView *v = hit; v; v = v.superview) {
        [out appendFormat:@"%s %.0fx%.0f\n", class_getName(object_getClass(v)), v.bounds.size.width, v.bounds.size.height];
        if (v.bounds.size.height < w.bounds.size.height * 0.8) row = v;
    }
    for (UIResponder *x = hit; x; x = x.nextResponder)
        if ([x isKindOfClass:UIViewController.class]) [out appendFormat:@"controller %s\n", class_getName(object_getClass(x))];
    int left = 250;
    [out appendString:@"\n[row]\n"];
    if (row) INADump(row, 0, out, &left);
    [out appendString:@"\n[log]\n"];
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *log = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"InstaNoAds.log"] encoding:NSUTF8StringEncoding error:nil] ?: @"none";
    NSRange last = [log rangeOfString:@"loaded " options:NSBackwardsSearch];     // this launch only
    [out appendString:last.location == NSNotFound ? log : [log substringFromIndex:last.location]];
    [out appendString:@"\n[classes]\n"];
    INADumpClasses(out);
    UIPasteboard.generalPasteboard.string = out;

    BOOL he = [NSLocale.preferredLanguages.firstObject hasPrefix:@"he"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"InstaNoAds"
        message:he ? @"הדוח הועתק. אפשר להדביק אותו עכשיו." : @"Report copied. You can paste it now." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:he ? @"אישור" : @"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = w.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:a animated:YES completion:nil];
}
@end

static void INAStartReporter(void) {
    static INAReporter *reporter;
    static NSHashTable<UIWindow *> *seen;
    reporter = [INAReporter new];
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

static NSString *INAStatePath(void) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@"InstaNoAds-" INA_VERSION @".plist"];   // a new version starts fresh
}

static void INASave(ina_guard g) {
    [@{ @"level": @(g.level), @"strikes": @(g.strikes), @"pending": @(g.pending) } writeToFile:INAStatePath() atomically:YES];
}

static int INAStartGuard(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:INAStatePath()];
    __block ina_guard g = { [d[@"level"] intValue], [d[@"strikes"] intValue], [d[@"pending"] intValue] };
    ina_guard_launch(&g);
    INASave(g);
    void (^ok)(void) = ^{
        if (!g.pending) return;
        ina_guard_ok(&g);
        INASave(g);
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

__attribute__((constructor)) static void INAInit(void) {
    @autoreleasepool {
        int level = INAStartGuard();
        INALogOnce([NSString stringWithFormat:@"loaded %@ in Instagram %@, iOS %@, level %d", INA_VERSION,
                    NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"],
                    NSProcessInfo.processInfo.operatingSystemVersionString, level]);
        INAStartReporter();
        if (level < INA_OFF) INAHookLists();
        if (level == INA_FULL) INAHookLoaders();
    }
}
