/*
 * nometaupdatealert — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// NoMetaUpdateAlert - closes Meta's "Security alert: Update your iPhone" screen.
// by Omri Guez
#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import "Match.h"

#define kSignalWindow 6.0   // s between the prompt's text being laid out and its screen appearing
#define kMaxScans     8     // view scans per screen when there is no text signal

#define NMU_VERSION @"1.2.0"

static void NMUScheduleChecks(void);

#pragma mark - Log (class names and outcome only, never on-screen text)

static void NMUWriteLog(NSString *line) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = [dir stringByAppendingPathComponent:@"NoMetaUpdateAlert.log"];
    if (!path) return;
    NSData *d = [[NSString stringWithFormat:@"%@ %@\n", [NSDate date], line] dataUsingEncoding:NSUTF8StringEncoding];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!h || [h seekToEndOfFile] > 64 * 1024) {
        [h closeFile];
        [d writeToFile:path atomically:YES];
        return;
    }
    [h writeData:d];
    [h closeFile];
}

static void NMULog(NSString *line) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.omri.nometaupdatealert.log", DISPATCH_QUEUE_SERIAL); });
    NSLog(@"[NoMetaUpdateAlert] %@", line);
    dispatch_async(queue, ^{ NMUWriteLog(line); });
}

#pragma mark - Text signal: Meta draws most text itself, so UILabel alone is not enough

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static uint64_t gMask;
static CFTimeInterval gMaskTime, gSignalTime;   // gSignalTime == 0: no signal

static uint64_t NMUClassify(CFStringRef s) {
    if (!s) return 0;
    CFIndex len = CFStringGetLength(s);
    if (len < NMU_MIN_LEN || len > NMU_MAX_LEN) return 0;
    UniChar buf[NMU_MAX_LEN];
    CFStringGetCharacters(s, CFRangeMake(0, len), buf);
    return nmu_classify(buf, (size_t)len);
}

static void NMUNote(CFStringRef s) {            // any thread
    uint64_t bits = NMUClassify(s);
    if (!bits) return;
    CFTimeInterval now = CACurrentMediaTime();
    BOOL fire = NO;
    os_unfair_lock_lock(&gLock);
    if (now - gMaskTime > kSignalWindow) gMask = 0;
    gMask |= bits;
    gMaskTime = now;
    if (nmu_is_prompt(gMask)) { gSignalTime = now; gMask = 0; fire = YES; }
    os_unfair_lock_unlock(&gLock);
    if (fire) dispatch_async(dispatch_get_main_queue(), ^{ NMUScheduleChecks(); });
}

static CFTimeInterval NMUSignalTime(void) {
    os_unfair_lock_lock(&gLock);
    CFTimeInterval t = gSignalTime;
    os_unfair_lock_unlock(&gLock);
    return t;
}

static void NMUClearSignal(void) {
    os_unfair_lock_lock(&gLock);
    gSignalTime = 0; gMask = 0;
    os_unfair_lock_unlock(&gLock);
}

#pragma mark - Finding the screen

static const void *kAppearKey = &kAppearKey;
static const void *kScanKey = &kScanKey;

static uint64_t NMUScan(UIView *root) {
    uint64_t mask = 0;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 1500; i++) {
        UIView *v = queue[i];
        if (i && (v.hidden || v.alpha < 0.01)) continue;   // the root may be hidden by us
        if ([v isKindOfClass:[UILabel class]]) mask |= NMUClassify((__bridge CFStringRef)((UILabel *)v).text);
        else if ([v isKindOfClass:[UITextView class]]) mask |= NMUClassify((__bridge CFStringRef)((UITextView *)v).text);
        id label = v.accessibilityLabel;
        if ([label isKindOfClass:[NSString class]]) mask |= NMUClassify((__bridge CFStringRef)label);
        if (nmu_is_prompt(mask)) break;
        [queue addObjectsFromArray:v.subviews];
    }
    return mask;
}

static UIViewController *NMUTop(UIViewController *vc) {
    while (vc) {
        UIViewController *next = nil;
        if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) next = vc.presentedViewController;
        else if ([vc isKindOfClass:[UINavigationController class]]) next = ((UINavigationController *)vc).topViewController;
        else if ([vc isKindOfClass:[UITabBarController class]]) next = ((UITabBarController *)vc).selectedViewController;
        else for (UIViewController *c in vc.childViewControllers.reverseObjectEnumerator) {
            if (c.viewIfLoaded.window && !c.view.hidden &&
                c.view.bounds.size.height >= vc.view.bounds.size.height * 0.9 &&
                c.view.bounds.size.width >= vc.view.bounds.size.width * 0.9) { next = c; break; }
        }
        if (!next) return vc;
        vc = next;
    }
    return nil;
}

static UIViewController *NMUModalRoot(UIViewController *vc) {
    while (vc.parentViewController) vc = vc.parentViewController;
    return vc.presentingViewController ? vc : nil;
}

// The navigation controller to pop, if the screen was pushed on top of others.
static UINavigationController *NMUPushedIn(UIViewController *vc) {
    for (UIViewController *p = vc; p; p = p.parentViewController)
        if ([p isKindOfClass:[UINavigationController class]] && ((UINavigationController *)p).viewControllers.count > 1)
            return (UINavigationController *)p;
    return nil;
}

static UIControl *NMUCloseButton(UIView *root) {
    NSSet *names = [NSSet setWithObjects:@"close", @"dismiss", @"סגור", @"סגירה", nil];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 1500; i++) {
        UIView *v = queue[i];
        id label = v.accessibilityLabel;
        if ([v isKindOfClass:[UIControl class]] && [label isKindOfClass:[NSString class]] &&
            [names containsObject:[label lowercaseString]]) return (UIControl *)v;
        [queue addObjectsFromArray:v.subviews];
    }
    return nil;
}

static BOOL NMUAppearedNear(UIViewController *vc, CFTimeInterval t) {
    NSNumber *n = vc ? objc_getAssociatedObject(vc, kAppearKey) : nil;
    return n && fabs(n.doubleValue - t) < kSignalWindow;
}

#pragma mark - Closing it

static BOOL gStopped;          // it kept coming back: leave it on screen until the app restarts
static __weak UIView *gVeiled;

static void NMUUnveil(void) {
    gVeiled.alpha = 1;
    gVeiled = nil;
}

// Keeps the prompt invisible while it is being presented, so it does not flash.
static void NMUVeil(UIViewController *vc) {
    CFTimeInterval sig = NMUSignalTime();
    if (gStopped || !sig || CACurrentMediaTime() - sig > kSignalWindow) return;
    UIViewController *modal = NMUModalRoot(vc);
    if (!modal.isBeingPresented || !modal.viewIfLoaded || modal.view == gVeiled || modal.view.alpha < 1) return;
    NMUUnveil();
    gVeiled = modal.view;
    modal.view.alpha = 0;
    __weak UIView *v = modal.view;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (v && v == gVeiled) NMUUnveil();     // never leave a screen invisible
    });
}

// Hiding a window is safe only if another one with content stays visible.
static BOOL NMUCanHide(UIWindow *w) {
    if (w.windowLevel > UIWindowLevelNormal) return YES;
    for (UIWindow *o in w.windowScene.windows)
        if (o != w && !o.hidden && o.rootViewController && o.windowLevel == UIWindowLevelNormal &&
            CGRectEqualToRect(o.bounds, w.bounds)) return !w.isKeyWindow;
    return NO;
}

static NSString *NMUAppVersion(void) {
    return NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
}

// Once per app, so it is clear that the tweak works. Never again after that.
static void NMUShowNoticeOnce(UIWindow *w) {
    static NSString *const key = @"NoMetaUpdateAlertNoticeShown";
    if (!w || w.hidden || [NSUserDefaults.standardUserDefaults boolForKey:key]) return;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:key];
    BOOL he = [NSLocale.preferredLanguages.firstObject hasPrefix:@"he"];
    UILabel *l = [UILabel new];
    l.text = he ? @"NoMetaUpdateAlert סגר את אזהרת העדכון" : @"NoMetaUpdateAlert closed the update alert";
    l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    l.textColor = UIColor.whiteColor;
    l.backgroundColor = [UIColor colorWithRed:0.09 green:0.13 blue:0.23 alpha:0.96];
    l.textAlignment = NSTextAlignmentCenter;
    l.adjustsFontSizeToFitWidth = YES;
    l.layer.cornerRadius = 22;
    l.clipsToBounds = YES;
    CGFloat width = MIN(w.bounds.size.width - 32, [l sizeThatFits:CGSizeMake(CGFLOAT_MAX, 44)].width + 40);
    l.frame = CGRectMake((w.bounds.size.width - width) / 2, w.safeAreaInsets.top + 8, width, 44);
    [w addSubview:l];                           // user interaction is off for labels: touches pass through
    [UIView animateWithDuration:0.3 delay:3 options:0 animations:^{ l.alpha = 0; } completion:^(__unused BOOL done) { [l removeFromSuperview]; }];
}

// Did it really go away? If not, show it again and give the next check a chance.
static void NMUVerifyClosed(UIView *closed, UIWindow *w, NSString *how) {
    __weak UIView *view = closed;
    __weak UIWindow *window = w;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (view.window && !view.window.hidden) {
            NMULog([@"STILL VISIBLE after " stringByAppendingString:how]);
            NMUUnveil();
            return;
        }
        NMULog(@"closed OK");
        UIWindow *target = window.hidden ? nil : window;
        NMUShowNoticeOnce(target);
    });
}

// YES when something was done or logged for this window.
static BOOL NMUCheckWindow(UIWindow *w) {
    UIViewController *top = NMUTop(w.rootViewController);
    if (!top.viewIfLoaded.window) return NO;
    UIViewController *modal = NMUModalRoot(top);
    UINavigationController *nav = NMUPushedIn(top);
    if (modal.isBeingPresented || modal.isBeingDismissed || top.transitionCoordinator) return NO;  // next check

    CFTimeInterval recent = NMUSignalTime();
    BOOL signalled = recent && CACurrentMediaTime() - recent <= kSignalWindow;
    if (!signalled) {
        // Keep ordinary browsing cheap: only opened screens, a few times each.
        int scans = [objc_getAssociatedObject(top, kScanKey) intValue];
        if ((!modal && !nav) || scans >= kMaxScans) return NO;
        objc_setAssociatedObject(top, kScanKey, @(scans + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL seen = nmu_is_prompt(NMUScan(modal ? modal.view : top.view));
    if (!seen) {
        // Custom-drawn text: trust the signal only for a screen that opened together with it.
        CFTimeInterval sig = NMUSignalTime();
        if (!sig || CACurrentMediaTime() - sig > kSignalWindow) return NO;
        if (!modal && !nav) return NO;
        if (!NMUAppearedNear(nav ? nav.topViewController : modal, sig)) return NO;
    }

    if (!nmu_allow_close(CACurrentMediaTime())) {
        gStopped = YES;
        NMUUnveil();
        NMULog(@"STOPPED: the screen keeps coming back, probably mandatory");
        return YES;
    }

    NSString *how;
    UIControl *close = nil;
    UIView *closing = top.view;
    if (nav) {
        how = @"pop";
        [nav popViewControllerAnimated:NO];
    } else if (modal) {
        how = @"dismiss";
        [modal.presentingViewController dismissViewControllerAnimated:NO completion:nil];
    } else if ((close = NMUCloseButton(top.view))) {
        how = @"close button";
        [close sendActionsForControlEvents:UIControlEventTouchUpInside];
    } else if (NMUCanHide(w)) {
        how = @"hide window";
        w.hidden = YES;
    } else {
        how = @"NOT CLOSED";
        NMUUnveil();
    }
    NMULog([NSString stringWithFormat:@"%@ via %@ | top=%@ modal=%@ nav=%@ window=%@ iOS=%@ app=%@",
            how, seen ? @"view text" : @"text signal",
            NSStringFromClass(top.class), NSStringFromClass(modal.class), NSStringFromClass(nav.class),
            NSStringFromClass(w.class), UIDevice.currentDevice.systemVersion,
            NMUAppVersion()]);
    NMUVerifyClosed(closing, w, how);
    NMUClearSignal();
    return YES;
}

static void NMUCheck(void) {
    if (gStopped) return;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows.reverseObjectEnumerator)
            if (!w.hidden && w.rootViewController && NMUCheckWindow(w)) return;
    }
}

static void NMUScheduleChecks(void) {           // main thread
    if (gStopped) return;
    static NSUInteger generation;
    NSUInteger mine = ++generation;
    const double delays[] = { 0, 0.1, 0.3, 0.7, 1.5, 3.0 };
    for (size_t i = 0; i < sizeof delays / sizeof *delays; i++)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (mine == generation) NMUCheck();
        });
}

#pragma mark - Hooks

%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NMUVeil(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, kAppearKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NMUScheduleChecks();
}
%end

%hook NSLayoutManager
- (void)drawGlyphsForGlyphRange:(NSRange)range atPoint:(CGPoint)origin {
    NMUNote((__bridge CFStringRef)self.textStorage.string);
    %orig;
}
%end

%hookf(CTLineRef, CTLineCreateWithAttributedString, CFAttributedStringRef s) {
    if (s) NMUNote(CFAttributedStringGetString(s));
    return %orig;
}

%hookf(CTFramesetterRef, CTFramesetterCreateWithAttributedString, CFAttributedStringRef s) {
    if (s) NMUNote(CFAttributedStringGetString(s));
    return %orig;
}

%hookf(CTTypesetterRef, CTTypesetterCreateWithAttributedStringAndOptions, CFAttributedStringRef s, CFDictionaryRef o) {
    if (s) NMUNote(CFAttributedStringGetString(s));
    return %orig;
}

%ctor {
    %init;
    // One line per launch: no log file at all means that the tweak is not being loaded.
    NMULog([NSString stringWithFormat:@"loaded %@ in %@ %@", NMU_VERSION, NSBundle.mainBundle.bundleIdentifier, NMUAppVersion()]);
}
