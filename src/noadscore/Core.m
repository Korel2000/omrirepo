/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// Shared by XNoAds, FacebookNoAds and ThreadsNoAds: hooks, crash guard and report.
// by Omri Guez
#import <UIKit/UIKit.h>
#import "Core.h"
#import "Match.h"
#import "Guard.h"

#pragma mark - Log (class names only, never content or addresses)

void NALog(NSString *line) {
    static dispatch_queue_t queue;
    static NSMutableSet<NSString *> *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create(NA_NAME ".log", DISPATCH_QUEUE_SERIAL);
        seen = [NSMutableSet set];
    });
    dispatch_async(queue, ^{
        if (seen.count > 400 || [seen containsObject:line]) return;
        [seen addObject:line];
        NSLog(@"[" NA_NAME "] %@", line);
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *path = [dir stringByAppendingPathComponent:@NA_NAME ".log"];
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

#pragma mark - Hooks

BOOL NAHook(NSString *className, NSString *selector, const char *types, id (^make)(IMP, SEL)) {
    static NSMutableSet *done;
    if (!done) done = [NSMutableSet set];
    NSString *key = [NSString stringWithFormat:@"%@ %@", className, selector];
    if ([done containsObject:key]) return YES;
    Class cls = NSClassFromString(className);
    SEL sel = NSSelectorFromString(selector);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) { NALog([@"not here: " stringByAppendingString:key]); return NO; }
    int count = (int)method_getNumberOfArguments(m) - 1;                // the return type and the arguments, without self and _cmd
    if (types) {
        char *have[16];
        if (count > 16) return NO;
        have[0] = method_copyReturnType(m);
        for (int i = 1; i < count; i++) have[i] = method_copyArgumentType(m, i + 1);
        bool same = na_types_match(types, (const char *const *)have, count);
        for (int i = 0; i < count; i++) free(have[i]);
        if (!same) { NALog([NSString stringWithFormat:@"other types: %@ %s", key, method_getTypeEncoding(m)]); return NO; }
    }
    [done addObject:key];
    IMP original = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(make(original, sel));
    // Adds an override if the method is only inherited, so that the superclass stays untouched.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(m))) method_setImplementation(m, replacement);
    NALog([@"hooked: " stringByAppendingString:key]);
    return YES;
}

static char NAReturnType(Class cls, NSString *selector) {
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(selector));
    if (!m) return 0;
    char type[8] = {0};
    method_getReturnType(m, type, sizeof type);
    return type[0];
}

void NADrop(NSString *className, NSString *selector) {
    Class cls = NSClassFromString(className);
    char type = cls ? NAReturnType(cls, selector) : 0;
    if (type && type != 'v') { NALog([NSString stringWithFormat:@"other types: %@ %@", className, selector]); return; }
    NSString *line = [NSString stringWithFormat:@"blocked: %@ %@", className, selector];
    NAHook(className, selector, NULL, ^id(__unused IMP orig, __unused SEL sel) { return ^(__unused id me) { NALog(line); }; });
}

void NABool(NSString *className, NSString *selector, BOOL value) {
    NAHook(className, selector, "B", ^id(__unused IMP orig, __unused SEL sel) { return ^BOOL(__unused id me) { return value; }; });
}

BOOL NAAsk(id obj, NSString *selector) {
    SEL sel = NSSelectorFromString(selector);
    if (![obj respondsToSelector:sel]) return NO;
    char type = NAReturnType(object_getClass(obj), selector);
    return (type == 'B' || type == 'c') && ((BOOL (*)(id, SEL))[obj methodForSelector:sel])(obj, sel);
}

id NAGet(id obj, NSString *selector) {
    SEL sel = NSSelectorFromString(selector);
    if (![obj respondsToSelector:sel] || NAReturnType(object_getClass(obj), selector) != '@') return nil;
    return ((id (*)(id, SEL))[obj methodForSelector:sel])(obj, sel);
}

NSArray<NSString *> *NAAppClasses(BOOL (^match)(const char *)) {
    NSMutableArray *found = [NSMutableArray array];
    unsigned images = 0;
    const char **image = objc_copyImageNames(&images);
    NSString *app = [NSBundle.mainBundle.bundlePath.lastPathComponent stringByAppendingString:@"/"];
    for (unsigned i = 0; i < images; i++) {
        if (!strstr(image[i], app.UTF8String)) continue;
        unsigned n = 0;
        const char **names = objc_copyClassNamesForImage(image[i], &n);
        for (unsigned k = 0; k < n; k++) if (match(names[k])) [found addObject:@(names[k])];
        free(names);
    }
    free(image);
    return found;
}

#pragma mark - Report: hold two fingers on an ad to copy what it is made of (names and sizes only, never any text)

static void NADump(UIView *v, int depth, NSMutableString *out, int *left) {
    if ((*left)-- <= 0) return;
    CGSize s = v.bounds.size;
    [out appendFormat:@"%*s%s %.0fx%.0f%@%@\n", depth, "", class_getName(object_getClass(v)), s.width, s.height,
        v.layer.contents ? @" image" : @"", v.hidden ? @" hidden" : @""];
    for (UIView *c in v.subviews) NADump(c, depth + 1, out, left);
}

// Names of the app's own classes that have to do with ads.
static void NADumpClasses(NSMutableString *out) {
    __block int left = 500;
    for (NSString *name in NAAppClasses(^BOOL(const char *c) {
        if (left <= 0 || !(strstr(c, "Sponsored") || strstr(c, "Promoted") || na_ad_class(c))) return NO;
        for (const char **w = (const char *[]){"View", "Cell", "Load", "Fetch", "Manager", "Request", "Service", "Provider", "Placement",
                                               "Unit", "Item", "Pool", "Parser", "Model", "Source", "Insert", "Controller", NULL}; *w; w++)
            if (strstr(c, *w)) { left--; return YES; }
        return NO;
    })) [out appendFormat:@"%@\n", name];
}

@interface NAReporter : NSObject <UIGestureRecognizerDelegate>
@end

@implementation NAReporter
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(__unused UIGestureRecognizer *)b { return YES; }
- (void)held:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIWindow *w = (UIWindow *)g.view;
    UIView *hit = [w hitTest:[g locationInView:w] withEvent:nil];
    NSMutableString *out = [NSMutableString stringWithFormat:@NA_NAME " " NA_VERSION " report\n\n[path]\n"];
    UIView *row = hit;
    for (UIView *v = hit; v; v = v.superview) {
        [out appendFormat:@"%s %.0fx%.0f\n", class_getName(object_getClass(v)), v.bounds.size.width, v.bounds.size.height];
        if (v.bounds.size.height < w.bounds.size.height * 0.8) row = v;
    }
    for (UIResponder *x = hit; x; x = x.nextResponder)
        if ([x isKindOfClass:UIViewController.class]) [out appendFormat:@"controller %s\n", class_getName(object_getClass(x))];
    int left = 250;
    [out appendString:@"\n[row]\n"];
    if (row) NADump(row, 0, out, &left);
    [out appendString:@"\n[log]\n"];
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *log = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@NA_NAME ".log"] encoding:NSUTF8StringEncoding error:nil] ?: @"none";
    NSRange last = [log rangeOfString:@"loaded " options:NSBackwardsSearch];     // this launch only
    [out appendString:last.location == NSNotFound ? log : [log substringFromIndex:last.location]];
    [out appendString:@"\n[classes]\n"];
    NADumpClasses(out);
    UIPasteboard.generalPasteboard.string = out;

    BOOL he = [NSLocale.preferredLanguages.firstObject hasPrefix:@"he"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@NA_NAME
        message:he ? @"הדוח הועתק. אפשר להדביק אותו עכשיו." : @"Report copied. You can paste it now." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:he ? @"אישור" : @"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = w.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:a animated:YES completion:nil];
}
@end

static void NAStartReporter(void) {
    static NAReporter *reporter;
    static NSHashTable<UIWindow *> *seen;
    reporter = [NAReporter new];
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

static NSString *NAStatePath(void) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@NA_NAME "-" NA_VERSION ".plist"];   // a new version starts fresh
}

static void NASave(na_guard g) {
    [@{ @"level": @(g.level), @"strikes": @(g.strikes), @"pending": @(g.pending) } writeToFile:NAStatePath() atomically:YES];
}

static int NAStartGuard(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:NAStatePath()];
    __block na_guard g = { [d[@"level"] intValue], [d[@"strikes"] intValue], [d[@"pending"] intValue] };
    na_guard_launch(&g);
    NASave(g);
    void (^ok)(void) = ^{
        if (!g.pending) return;
        na_guard_ok(&g);
        NASave(g);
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

__attribute__((constructor)) static void NAInit(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) return;   // not in the app's extensions
        int level = NAStartGuard();
        NALog([NSString stringWithFormat:@"loaded " NA_VERSION " in app %@, iOS %@, level %d",
               NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"],
               NSProcessInfo.processInfo.operatingSystemVersionString, level]);
        NAStartReporter();
        if (level >= NA_OFF) return;
        NAInstall(level);
        // Again for parts of the app that are loaded later.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
                                                    usingBlock:^(__unused NSNotification *n) { NAInstall(level); }];
    }
}
