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
#import <StoreKit/StoreKit.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import "Match.h"

#define kSignalWindow 6.0   // s between the prompt's text being laid out and its screen appearing
#define kMaxScans     8     // view scans per screen when there is no text signal

#define NMU_VERSION @"2.0.0"

static void NMUScheduleChecks(void);

#pragma mark - Settings, kept by each app for itself

static NSString *const kCloseAlert   = @"NoMetaUpdateAlertClose";       // default on
static NSString *const kBlockRating  = @"NoMetaUpdateAlertRating";      // default off
static NSString *const kLearned      = @"NoMetaUpdateAlertLearned";     // [{c: class, h: [hash]}]
static NSString *const kCount        = @"NoMetaUpdateAlertCount";
static NSString *const kLast         = @"NoMetaUpdateAlertLast";

static NSUserDefaults *NMUDefaults(void) { return NSUserDefaults.standardUserDefaults; }
static BOOL NMUOn(NSString *key, BOOL fallback) {
    id v = [NMUDefaults() objectForKey:key];
    return [v isKindOfClass:[NSNumber class]] ? [v boolValue] : fallback;
}
static NSArray *NMULearned(void) { return [NMUDefaults() arrayForKey:kLearned] ?: @[]; }
static NSString *NMUText(NSString *he, NSString *en) {
    return [NSLocale.preferredLanguages.firstObject hasPrefix:@"he"] ? he : en;
}

#pragma mark - Log (class names and outcome only, never on-screen text)

static NSString *NMULogPath(void) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@"NoMetaUpdateAlert.log"];
}

static void NMUWriteLog(NSString *line) {
    NSString *path = NMULogPath();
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

// Hashes of the lines drawn lately, in memory only: lets a blocked screen be recognised
// even when its text is not in labels.
#define kRing 512
static struct { uint64_t hash; CFTimeInterval time; } gRing[kRing];
static unsigned gRingNext;

static uint64_t NMUHash(CFStringRef s) {
    CFIndex len = s ? CFStringGetLength(s) : 0;
    if (len < 4 || len > 120) return 0;
    UniChar buf[120];
    CFStringGetCharacters(s, CFRangeMake(0, len), buf);
    return nmu_hash(buf, (size_t)len);
}

static NSSet<NSNumber *> *NMUDrawnBetween(CFTimeInterval from, CFTimeInterval to) {
    NSMutableSet *set = [NSMutableSet set];
    os_unfair_lock_lock(&gLock);
    for (unsigned i = 0; i < kRing; i++)
        if (gRing[i].hash && gRing[i].time >= from && gRing[i].time <= to) [set addObject:@(gRing[i].hash)];
    os_unfair_lock_unlock(&gLock);
    return set;
}

static void NMUNote(CFStringRef s) {            // any thread
    uint64_t hash = NMUHash(s);
    if (hash) {
        CFTimeInterval t = CACurrentMediaTime();
        os_unfair_lock_lock(&gLock);
        gRing[gRingNext].hash = hash;
        gRing[gRingNext].time = t;
        gRingNext = (gRingNext + 1) % kRing;
        os_unfair_lock_unlock(&gLock);
    }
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
    if (gStopped || !NMUOn(kCloseAlert, YES) || !sig || CACurrentMediaTime() - sig > kSignalWindow) return;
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

static void NMUToast(UIWindow *w, NSString *text) {
    if (!w || w.hidden) return;
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    l.textColor = UIColor.whiteColor;
    l.backgroundColor = [UIColor colorWithRed:0.09 green:0.13 blue:0.23 alpha:0.96];
    l.textAlignment = NSTextAlignmentCenter;
    l.numberOfLines = 2;
    l.layer.cornerRadius = 22;
    l.clipsToBounds = YES;
    CGFloat max = w.bounds.size.width - 32;
    CGSize fit = [l sizeThatFits:CGSizeMake(max - 40, CGFLOAT_MAX)];
    CGFloat width = MIN(max, fit.width + 40), height = MAX(44, fit.height + 20);
    l.frame = CGRectMake((w.bounds.size.width - width) / 2, w.safeAreaInsets.top + 8, width, height);
    [w addSubview:l];                           // user interaction is off for labels: touches pass through
    [UIView animateWithDuration:0.3 delay:4 options:0 animations:^{ l.alpha = 0; } completion:^(__unused BOOL done) { [l removeFromSuperview]; }];
}

// Once per app, so it is clear that the tweak works. Never again after that.
static void NMUShowNoticeOnce(UIWindow *w) {
    static NSString *const key = @"NoMetaUpdateAlertNoticeShown";
    if (!w || w.hidden || [NMUDefaults() boolForKey:key]) return;
    [NMUDefaults() setBool:YES forKey:key];
    NMUToast(w, NMUText(@"NoMetaUpdateAlert סגר את המסך. להגדרות: לחיצה ארוכה עם 3 אצבעות",
                        @"NoMetaUpdateAlert closed a screen. For settings, press and hold with 3 fingers"));
}

// Did it really go away? If not, show it again and give the next check a chance.
static void NMUVerifyClosed(UIView *closed, UIWindow *w, NSString *how, BOOL test) {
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
        if (test) {
            NMUToast(target, NMUText(@"הבדיקה הצליחה: המסך זוהה ונסגר", @"Test passed: the screen was detected and closed"));
            return;
        }
        [NMUDefaults() setInteger:[NMUDefaults() integerForKey:kCount] + 1 forKey:kCount];
        [NMUDefaults() setObject:[NSDate date] forKey:kLast];
        NMUShowNoticeOnce(target);
    });
}

#pragma mark - Built-in test: a sample of the prompt, drawn with Core Text like custom-drawn app text

@interface NMUTestView : UIView
@end
@implementation NMUTestView
- (void)drawRect:(__unused CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSetTextMatrix(c, CGAffineTransformMakeScale(1, -1));
    NSArray *lines = @[@"Security alert: Update your iPhone", @"What you need to do", @"Open your iPhone Settings",
                       @"Go to General, then Software Update", @"Tap Update Now to install the latest version"];
    CGFloat y = 200;
    for (NSString *text in lines) {
        NSAttributedString *a = [[NSAttributedString alloc] initWithString:text attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:17], NSForegroundColorAttributeName: UIColor.whiteColor }];
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a);
        CGContextSetTextPosition(c, 24, y);
        CTLineDraw(line, c);
        CFRelease(line);
        y += 44;
    }
}
@end

@interface NMUTestController : UIViewController
@end
@implementation NMUTestController
- (void)loadView {
    NMUTestView *v = [NMUTestView new];
    v.backgroundColor = [UIColor colorWithRed:0.04 green:0.06 blue:0.08 alpha:1];
    self.view = v;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Still here after all the checks: the test failed, so leave by ourselves.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIWindow *w = self.viewIfLoaded.window;
        if (!w) return;
        NMULog(@"TEST FAILED: the sample screen was not closed");
        [self.presentingViewController dismissViewControllerAnimated:YES completion:^{
            NMUToast(w, NMUText(@"הבדיקה נכשלה: המסך לא נסגר. אפשר להעתיק את היומן מהתפריט",
                                @"Test failed: the screen was not closed. You can copy the log from the menu"));
        }];
    });
}
@end

#pragma mark - Screens the user chose to block

static UIViewController *NMUPiece(UIViewController *top, UIViewController *modal, UINavigationController *nav) {
    return nav ? nav.topViewController : modal ?: top;
}

static void NMUCollect(UIView *root, NSMutableSet<NSNumber *> *labels, BOOL *secure) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 1500; i++) {
        UIView *v = queue[i];
        if (i && (v.hidden || v.alpha < 0.01)) continue;
        if ([v conformsToProtocol:@protocol(UITextInputTraits)] && [v respondsToSelector:@selector(isSecureTextEntry)] &&
            [(id<UITextInputTraits>)v isSecureTextEntry]) *secure = YES;
        uint64_t h = [v isKindOfClass:[UILabel class]] ? NMUHash((__bridge CFStringRef)((UILabel *)v).text) : 0;
        if (h) [labels addObject:@(h)];
        id label = v.accessibilityLabel;
        h = [label isKindOfClass:[NSString class]] ? NMUHash((__bridge CFStringRef)label) : 0;
        if (h) [labels addObject:@(h)];
        [queue addObjectsFromArray:v.subviews];
    }
}

// The lines that belong to this screen: its labels, or what was drawn while it opened.
static NSSet<NSNumber *> *NMULines(UIViewController *piece, BOOL *secure) {
    NSMutableSet *lines = [NSMutableSet set];
    NMUCollect(piece.view, lines, secure);
    if (lines.count >= 3) return lines;
    NSNumber *t = objc_getAssociatedObject(piece, kAppearKey);
    if (t) [lines unionSet:NMUDrawnBetween(t.doubleValue - 1.0, t.doubleValue + 2.0)];
    return lines;
}

// Same kind of screen, and at least 3 lines and 70% of the remembered ones.
static BOOL NMUIsLearned(UIViewController *piece) {
    NSArray *learned = NMULearned();
    if (!learned.count || [piece isKindOfClass:[UIAlertController class]]) return NO;
    NSString *name = NSStringFromClass(piece.class);
    NSSet *lines = nil;
    for (NSDictionary *d in learned) {
        if (![d isKindOfClass:[NSDictionary class]] || ![d[@"c"] isEqual:name]) continue;
        BOOL secure = NO;
        if (!lines) lines = NMULines(piece, &secure);
        if (secure) return NO;                  // never close a login screen
        NSArray *want = d[@"h"];
        NSUInteger hit = 0;
        for (NSNumber *h in want) hit += [lines containsObject:h];
        if (hit >= 3 && hit * 10 >= want.count * 7) return YES;
    }
    return NO;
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
    BOOL test = [modal isKindOfClass:[NMUTestController class]];
    BOOL learned = !test && (modal || nav) && NMUIsLearned(NMUPiece(top, modal, nav));
    if (!learned && !test && !NMUOn(kCloseAlert, YES)) return NO;
    BOOL seen = learned || nmu_is_prompt(NMUScan(modal ? modal.view : top.view));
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
            how, test ? @"TEST" : learned ? @"blocked screen" : seen ? @"view text" : @"text signal",
            NSStringFromClass(top.class), NSStringFromClass(modal.class), NSStringFromClass(nav.class),
            NSStringFromClass(w.class), UIDevice.currentDevice.systemVersion,
            NMUAppVersion()]);
    NMUVerifyClosed(closing, w, how, test);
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

#pragma mark - Menu: press and hold with three fingers

@interface NMUMenu : NSObject <UIGestureRecognizerDelegate>
@end
@implementation NMUMenu
+ (instancetype)shared {
    static NMUMenu *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [NMUMenu new]; });
    return m;
}

- (void)attach:(UIWindow *)w {
    static const void *key = &key;
    if (objc_getAssociatedObject(w, key)) return;
    objc_setAssociatedObject(w, key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pressed:)];
    g.numberOfTouchesRequired = 3;
    g.minimumPressDuration = 0.8;
    g.allowableMovement = 30;
    g.cancelsTouchesInView = NO;
    g.delegate = self;
    [w addGestureRecognizer:g];
}
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(__unused UIGestureRecognizer *)b { return YES; }

- (void)pressed:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) [self openIn:(UIWindow *)g.view];
}

- (void)openIn:(UIWindow *)w {
    UIViewController *top = NMUTop(w.rootViewController);
    if (!top.viewIfLoaded.window || [top isKindOfClass:[UIAlertController class]] || top.transitionCoordinator) return;
    NSDate *last = [NMUDefaults() objectForKey:kLast];
    NSString *when = [last isKindOfClass:[NSDate class]] ?
        [NSDateFormatter localizedStringFromDate:last dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle] : @"-";
    NSString *info = [NSString stringWithFormat:NMUText(@"מסכים שנסגרו באפליקציה הזו: %ld\nהפעם האחרונה: %@", @"Screens closed in this app: %ld\nLast time: %@"),
                      (long)[NMUDefaults() integerForKey:kCount], when];
    if (gStopped) info = [info stringByAppendingString:NMUText(@"\nהסגירה נעצרה עד לפתיחה מחדש, כי המסך חזר שוב ושוב", @"\nPaused until you reopen the app, because the screen kept coming back")];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[@"NoMetaUpdateAlert " stringByAppendingString:NMU_VERSION]
                                                               message:info preferredStyle:UIAlertControllerStyleAlert];
    __weak UIWindow *window = w;
    void (^add)(NSString *, UIAlertActionStyle, void (^)(void)) = ^(NSString *title, UIAlertActionStyle style, void (^run)(void)) {
        [a addAction:[UIAlertAction actionWithTitle:title style:style handler:^(__unused UIAlertAction *x) { if (run) run(); }]];
    };
    NSString *on = NMUText(@"פועל", @"on"), *off = NMUText(@"כבוי", @"off");

    add(NMUText(@"בדיקה עם מסך לדוגמה", @"Test with a sample screen"), UIAlertActionStyleDefault, ^{ [self testIn:window]; });
    BOOL closing = NMUOn(kCloseAlert, YES), rating = NMUOn(kBlockRating, NO);
    add([NSString stringWithFormat:@"%@: %@", NMUText(@"סגירת אזהרת העדכון", @"Close the update alert"), closing ? on : off], UIAlertActionStyleDefault, ^{
        [NMUDefaults() setBool:!closing forKey:kCloseAlert];
        [self reopenIn:window];
    });
    add([NSString stringWithFormat:@"%@: %@", NMUText(@"חסימת בקשות דירוג", @"Block rating requests"), rating ? on : off], UIAlertActionStyleDefault, ^{
        [NMUDefaults() setBool:!rating forKey:kBlockRating];
        [self reopenIn:window];
    });
    UIViewController *modal = NMUModalRoot(top);
    UINavigationController *nav = NMUPushedIn(top);
    if (modal) {                                // only screens that opened on top of the app
        UIViewController *piece = NMUPiece(top, modal, nav);
        add(NMUText(@"לסגור תמיד את המסך הזה", @"Always close this screen"), UIAlertActionStyleDefault, ^{ [self learn:piece in:window]; });
    }
    NSUInteger n = NMULearned().count;
    if (n) add([NSString stringWithFormat:NMUText(@"ביטול המסכים החסומים (%lu)", @"Unblock all screens (%lu)"), (unsigned long)n], UIAlertActionStyleDestructive, ^{
        [NMUDefaults() removeObjectForKey:kLearned];
        NMUToast(window, NMUText(@"אף מסך לא חסום עכשיו", @"No screens are blocked now"));
    });
    add(NMUText(@"העתקת היומן", @"Copy the log"), UIAlertActionStyleDefault, ^{
        NSString *log = [NSString stringWithContentsOfFile:NMULogPath() encoding:NSUTF8StringEncoding error:nil];
        if (log.length) UIPasteboard.generalPasteboard.string = log;
        NMUToast(window, log.length ? NMUText(@"היומן הועתק", @"Log copied") : NMUText(@"היומן ריק", @"The log is empty"));
    });
    add(NMUText(@"סגירה", @"Close"), UIAlertActionStyleCancel, nil);
    [top presentViewController:a animated:YES completion:nil];
}

- (void)after:(double)s run:(dispatch_block_t)b {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b);
}
- (void)reopenIn:(UIWindow *)w { [self after:0.4 run:^{ if (w) [self openIn:w]; }]; }

- (void)testIn:(UIWindow *)w {
    [self after:0.5 run:^{
        UIViewController *top = NMUTop(w.rootViewController);
        if (!top.viewIfLoaded.window) return;
        gStopped = NO;
        nmu_reset_closes();
        NMUClearSignal();
        NMULog(@"test started");
        NMUTestController *t = [NMUTestController new];
        t.modalPresentationStyle = UIModalPresentationFullScreen;
        [top presentViewController:t animated:YES completion:nil];
    }];
}

- (void)learn:(UIViewController *)piece in:(UIWindow *)w {
    BOOL secure = NO;
    NSArray *lines = NMULines(piece, &secure).allObjects;
    if (secure) {
        NMUToast(w, NMUText(@"אי אפשר לחסום מסך עם סיסמה", @"A screen with a password cannot be blocked"));
        return;
    }
    if (lines.count < 3 || lines.count > 40) {
        NMUToast(w, NMUText(@"אי אפשר לזהות את המסך הזה בביטחון, אז הוא לא נחסם", @"This screen cannot be recognised reliably, so it was not blocked"));
        return;
    }
    NSArray *all = [NMULearned() arrayByAddingObject:@{ @"c": NSStringFromClass(piece.class), @"h": lines }];
    if (all.count > 20) all = [all subarrayWithRange:NSMakeRange(all.count - 20, 20)];
    [NMUDefaults() setObject:all forKey:kLearned];
    NMULog([NSString stringWithFormat:@"blocked a screen: %@, %lu lines", NSStringFromClass(piece.class), (unsigned long)lines.count]);
    NMUToast(w, NMUText(@"המסך ייסגר מעכשיו לבד. אפשר לבטל מהתפריט", @"This screen will now close by itself. You can undo it from the menu"));
}
@end

#pragma mark - Hooks

%hook UIWindow
- (void)becomeKeyWindow {
    %orig;
    [[NMUMenu shared] attach:self];
}
%end

%hook SKStoreReviewController
+ (void)requestReview {
    if (NMUOn(kBlockRating, NO)) { NMULog(@"rating request blocked"); return; }
    %orig;
}
+ (void)requestReviewInScene:(UIWindowScene *)scene {
    if (NMUOn(kBlockRating, NO)) { NMULog(@"rating request blocked"); return; }
    %orig;
}
%end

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
