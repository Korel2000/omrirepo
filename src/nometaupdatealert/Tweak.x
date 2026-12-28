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
#define kMaxScans     14    // view scans per screen when there is no text signal

#define NMU_VERSION @"2.2.0"

static void NMUScheduleChecks(void);
static void NMUSignalled(void);

#pragma mark - Settings, kept by each app for itself

static NSString *const kCloseAlert   = @"NoMetaUpdateAlertClose";       // default on
static NSString *const kBlockRating  = @"NoMetaUpdateAlertRating";      // default off
static NSString *const kNotify       = @"NoMetaUpdateAlertNotify";      // default off
static NSString *const kLearned      = @"NoMetaUpdateAlertLearned";     // [{c: class, h: [hash], d: date, n: times closed}]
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
    if (fire) dispatch_async(dispatch_get_main_queue(), ^{ NMUSignalled(); });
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

// The tweak's own settings screen: never scanned, hidden or closed by the tweak.
@interface NMUNavigation : UINavigationController
@end
@implementation NMUNavigation
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    NMUScheduleChecks();                        // something may have opened underneath
}
@end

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

// The X or Cancel button of the screen itself. Using it is best: the app then knows that the screen was dismissed.
static UIView *NMUCloseButton(UIView *root) {
    NSSet *names = [NSSet setWithObjects:@"close", @"dismiss", @"cancel", @"not now", @"skip", @"ביטול", @"לא עכשיו", @"דילוג", @"cancelar", @"annuler", @"abbrechen",
                    @"annulla", @"отмена", @"إلغاء", @"vazgeç", @"annuleren", @"anuluj", @"キャンセル", @"취소", @"取消", @"סגור", @"סגירה", @"סגירת", @"cerrar", @"fechar", @"fermer",
                    @"schließen", @"chiudi", @"закрыть", @"إغلاق", @"kapat", @"sluiten", @"zamknij", @"閉じる", @"닫기", @"关闭", @"關閉", nil];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 1500; i++) {
        UIView *v = queue[i];
        if (i && v.hidden) continue;
        id label = v.accessibilityLabel;
        if (![label isKindOfClass:[NSString class]] && [v isKindOfClass:[UIButton class]]) label = ((UIButton *)v).currentTitle;
        if ([label isKindOfClass:[NSString class]] && [names containsObject:[label lowercaseString]] &&
            ([v isKindOfClass:[UIControl class]] || (v.accessibilityTraits & UIAccessibilityTraitButton))) {
            CGRect f = [v convertRect:v.bounds toView:root];
            if (f.size.width <= 120 && CGRectGetMaxY(f) <= root.bounds.size.height * 0.3) return v;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    return nil;
}

static BOOL NMUPress(UIView *button) {
    if (!button) return NO;
    if ([button isKindOfClass:[UIControl class]] && ((UIControl *)button).allTargets.count) {
        [(UIControl *)button sendActionsForControlEvents:UIControlEventTouchUpInside];
        return YES;
    }
    return [button accessibilityActivate];
}

// A full-screen view laid directly on the window, above the app's own screens.
static UIView *NMUOverlay(UIWindow *w) {
    UIView *root = w.rootViewController.viewIfLoaded;
    for (UIView *v in w.subviews.reverseObjectEnumerator) {
        if (v.hidden || v.alpha < 0.01 || (root && [root isDescendantOfView:v])) continue;
        if (v.bounds.size.width < w.bounds.size.width * 0.9 || v.bounds.size.height < w.bounds.size.height * 0.9) continue;
        if (nmu_is_prompt(NMUScan(v))) return v;
    }
    return nil;
}

static BOOL NMUAppearedNear(UIViewController *vc, CFTimeInterval t) {
    NSNumber *n = vc ? objc_getAssociatedObject(vc, kAppearKey) : nil;
    return n && fabs(n.doubleValue - t) < kSignalWindow;
}

#pragma mark - Closing it

static BOOL gStopped;          // the alert kept coming back: leave it on screen until the app restarts
static BOOL gLearnedStopped;   // the same for blocked screens
static CFTimeInterval gBusyUntil;   // a close is under way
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
    if ([modal isKindOfClass:[NMUNavigation class]] || !modal.isBeingPresented || !modal.viewIfLoaded || modal.view == gVeiled || modal.view.alpha < 1) return;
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

static NSString *NMUHint(void) {
    return NMUText(@"להגדרות: לחיצה ארוכה עם 3 אצבעות", @"For settings, press and hold with 3 fingers");
}

// Once per app, shortly after opening it: shows that the tweak is loaded and how to reach the settings.
static void NMUWelcomeOnce(UIWindow *w) {
    static NSString *const key = @"NoMetaUpdateAlertWelcome";
    if ([NMUDefaults() boolForKey:key]) return;
    __weak UIWindow *window = w;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!window || window.hidden || [NMUDefaults() boolForKey:key]) return;
        [NMUDefaults() setBool:YES forKey:key];
        NMUToast(window, [NMUText(@"NoMetaUpdateAlert פועל. ", @"NoMetaUpdateAlert is on. ") stringByAppendingString:NMUHint()]);
    });
}

typedef NS_ENUM(NSInteger, NMUKind) { NMUKindAlert, NMUKindLearned, NMUKindTest };

static void NMUCountClosed(void) {
    [NMUDefaults() setInteger:[NMUDefaults() integerForKey:kCount] + 1 forKey:kCount];
    [NMUDefaults() setObject:[NSDate date] forKey:kLast];
}

// Did it really go away? If the X did not do it, close the screen ourselves; then look again.
static void NMUVerifyClosed(UIView *closed, UIWindow *w, NSString *how, NMUKind kind, dispatch_block_t force) {
    __weak UIView *view = closed;
    __weak UIWindow *window = w;
    gBusyUntil = CACurrentMediaTime() + 1.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gBusyUntil = 0;
        if (view.window && !view.window.hidden && !view.hidden) {
            NMULog([@"STILL VISIBLE after " stringByAppendingString:how]);
            if (force) {
                force();
                NMUVerifyClosed(view, window, @"forced close", kind, nil);
            } else {
                NMUUnveil();
                NMUScheduleChecks();
            }
            return;
        }
        NMUUnveil();                            // the app may show the same view again later
        NMULog([@"closed OK: " stringByAppendingString:how]);
        UIWindow *target = window.hidden ? nil : window;
        if (kind == NMUKindTest) {
            NMUToast(target, NMUText(@"הבדיקה הצליחה: המסך זוהה ונסגר", @"Test passed: the screen was detected and closed"));
            return;
        }
        NMUCountClosed();
        if (NMUOn(kNotify, NO))
            NMUToast(target, kind == NMUKindLearned ? NMUText(@"נסגר מסך שחסמת", @"Closed a screen you blocked")
                                                    : NMUText(@"אזהרת העדכון נסגרה", @"Closed the update alert"));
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
static NSInteger NMULearnedIndex(UIViewController *piece) {     // -1: not blocked
    NSArray *learned = NMULearned();
    if (!learned.count || [piece isKindOfClass:[UIAlertController class]]) return -1;
    NSString *name = NSStringFromClass(piece.class);
    NSSet *lines = nil;
    for (NSUInteger i = 0; i < learned.count; i++) {
        NSDictionary *d = learned[i];
        if (![d isKindOfClass:[NSDictionary class]] || ![d[@"c"] isEqual:name]) continue;
        BOOL secure = NO;
        if (!lines) lines = NMULines(piece, &secure);
        if (secure) return -1;                  // never close a login screen
        NSArray *want = d[@"h"];
        NSUInteger hit = 0;
        for (NSNumber *h in want) hit += [lines containsObject:h];
        if (hit >= 3 && hit * 10 >= want.count * 7) return (NSInteger)i;
    }
    return -1;
}

static void NMUCountLearned(NSInteger index) {
    NSMutableArray *all = [NMULearned() mutableCopy];
    if (index < 0 || (NSUInteger)index >= all.count) return;
    NSMutableDictionary *d = [all[(NSUInteger)index] mutableCopy];
    d[@"n"] = @([d[@"n"] integerValue] + 1);
    all[(NSUInteger)index] = d;
    [NMUDefaults() setObject:all forKey:kLearned];
}

// YES when something was done or logged for this window.
static BOOL NMUCheckWindow(UIWindow *w) {
    UIViewController *top = NMUTop(w.rootViewController);
    if (!top.viewIfLoaded.window) return NO;
    UIViewController *modal = NMUModalRoot(top);
    if ([modal isKindOfClass:[NMUNavigation class]]) return YES;   // our settings are open
    UINavigationController *nav = NMUPushedIn(top);
    if (modal.isBeingPresented || modal.isBeingDismissed || top.transitionCoordinator) return NO;  // next check

    CFTimeInterval sig = NMUSignalTime();
    BOOL signalled = sig && CACurrentMediaTime() - sig <= kSignalWindow;
    if (!signalled) {
        // Keep ordinary browsing cheap: only opened screens, a few times each.
        int scans = [objc_getAssociatedObject(top, kScanKey) intValue];
        if ((!modal && !nav) || scans >= kMaxScans) return NO;
        objc_setAssociatedObject(top, kScanKey, @(scans + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NMUKind kind = [modal isKindOfClass:[NMUTestController class]] ? NMUKindTest : NMUKindAlert;
    NSInteger learned = kind == NMUKindTest || gLearnedStopped || (!modal && !nav) ? -1 : NMULearnedIndex(NMUPiece(top, modal, nav));
    if (learned >= 0) kind = NMUKindLearned;
    if (kind == NMUKindAlert && (gStopped || !NMUOn(kCloseAlert, YES))) return NO;

    NSString *found = nil;
    UIView *overlay = nil;
    if (kind == NMUKindLearned) found = @"blocked screen";
    else if (nmu_is_prompt(NMUScan(modal ? modal.view : top.view))) found = @"view text";
    else if (signalled && !modal && (overlay = NMUOverlay(w))) found = @"overlay";
    // Custom-drawn text: trust the signal only for a screen that opened together with it.
    else if (signalled && (modal || nav) && NMUAppearedNear(nav ? nav.topViewController : modal, sig)) found = @"text signal";
    if (!found) return NO;

    NSString *where = [NSString stringWithFormat:@"%@ | top=%@ modal=%@ nav=%@ window=%@", kind == NMUKindTest ? @"TEST" : found,
                       NSStringFromClass(top.class), NSStringFromClass(modal.class), NSStringFromClass(nav.class), NSStringFromClass(w.class)];
    if (!nmu_allow_close(kind == NMUKindLearned, CACurrentMediaTime())) {
        if (kind == NMUKindLearned) gLearnedStopped = YES; else gStopped = YES;
        NMUUnveil();
        NMULog([@"STOPPED, the screen keeps coming back: " stringByAppendingString:where]);
        return YES;
    }

    // Closing it ourselves. Not animated, so that nothing flashes.
    NSString *forceName = nil;
    dispatch_block_t force = nil;
    __weak UIWindow *window = w;
    __weak UIView *weakOverlay = overlay;
    __weak UIViewController *weakModal = modal, *weakTop = nav.topViewController;
    __weak UINavigationController *weakNav = nav;
    if (overlay) {
        forceName = @"hide overlay";
        force = ^{ weakOverlay.hidden = YES; };
    } else if (nav) {
        forceName = @"pop";
        force = ^{ if (weakTop && weakNav.topViewController == weakTop) [weakNav popViewControllerAnimated:NO]; };
    } else if (modal) {
        forceName = @"dismiss";
        force = ^{ if (!weakModal.isBeingDismissed) [weakModal.presentingViewController dismissViewControllerAnimated:NO completion:nil]; };
    } else if (NMUCanHide(w)) {
        forceName = @"hide window";
        force = ^{ window.hidden = YES; };
    }

    UIView *closing = overlay ?: top.view;
    NSString *how;
    if (NMUPress(NMUCloseButton(overlay ?: (modal && !nav ? modal.view : top.view)))) {
        how = @"close button";
        if (modal && !nav && modal.view.alpha >= 1) {       // do not show its closing animation
            NMUUnveil();
            gVeiled = modal.view;
            modal.view.alpha = 0;
        }
    } else if (force) {
        how = forceName;
        force();
        force = nil;
    } else {
        NMUUnveil();
        NMULog([@"NOT CLOSED, no safe way: " stringByAppendingString:where]);
        NMUClearSignal();
        return YES;
    }
    NMULog([NSString stringWithFormat:@"%@ via %@", how, where]);
    if (kind == NMUKindLearned) NMUCountLearned(learned);
    NMUVerifyClosed(closing, w, how, kind, force);
    NMUClearSignal();
    return YES;
}

static void NMUCheck(void) {
    if (CACurrentMediaTime() < gBusyUntil) return;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows.reverseObjectEnumerator)
            if (!w.hidden && w.rootViewController && NMUCheckWindow(w)) return;
    }
}

static void NMUScheduleChecks(void) {           // main thread
    if (gStopped && (gLearnedStopped || !NMULearned().count)) return;
    static NSUInteger generation;
    NSUInteger mine = ++generation;
    const double delays[] = { 0, 0.1, 0.3, 0.7, 1.5, 3.0, 5.0, 8.0 };
    for (size_t i = 0; i < sizeof delays / sizeof *delays; i++)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (mine == generation) NMUCheck();
        });
}

// The alert's text was just drawn. If its screen is still sliding in, hide it now.
static void NMUSignalled(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows)
            if (!w.hidden && w.rootViewController) NMUVeil(NMUTop(w.rootViewController));
    }
    NMUScheduleChecks();
    // Leave a trace when the text was drawn but no screen could be matched to it.
    CFTimeInterval mine = NMUSignalTime();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (mine && NMUSignalTime() == mine && NMUOn(kCloseAlert, YES) && !gStopped) NMULog(@"alert text was drawn, but no matching screen was found");
    });
}

#pragma mark - Settings screen: press and hold with three fingers

@interface NMURow : NSObject
@property (nonatomic, copy) NSString *title, *detail, *key;     // key: a switch for this setting
@property (nonatomic) BOOL fallback;
@property (nonatomic) NSInteger learned;                        // index of a blocked screen, or -1
@property (nonatomic, copy) void (^run)(void);
@end
@implementation NMURow
+ (NMURow *)title:(NSString *)t detail:(NSString *)d run:(void (^)(void))run {
    NMURow *r = [NMURow new];
    r.title = t; r.detail = d; r.run = run; r.learned = -1;
    return r;
}
+ (NMURow *)title:(NSString *)t key:(NSString *)key on:(BOOL)fallback {
    NMURow *r = [self title:t detail:nil run:nil];
    r.key = key; r.fallback = fallback;
    return r;
}
@end

@interface NMUSettings : UITableViewController
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, copy) NSString *screenClass;              // the screen below, if it can be blocked at all
@property (nonatomic, copy) NSArray<NSNumber *> *screenLines;
@property (nonatomic) BOOL screenSecure;
@end

@implementation NMUSettings {
    NSArray<NSArray<NMURow *> *> *_rows;
    NSArray<NSString *> *_headers, *_footers;
}

static NSString *NMUDate(id date) {
    return [date isKindOfClass:[NSDate class]] ?
        [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle] : @"-";
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"NoMetaUpdateAlert";
    BOOL he = [NMUText(@"he", @"en") isEqual:@"he"];
    UISemanticContentAttribute direction = he ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    self.tableView.semanticContentAttribute = direction;
    self.navigationController.navigationBar.semanticContentAttribute = direction;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
    [self rebuild];
}
- (void)done { [self leave:nil]; }
- (void)leave:(void (^)(void))then {
    [self.navigationController.presentingViewController dismissViewControllerAnimated:YES completion:then];
}

- (void)rebuild {
    __weak NMUSettings *me = self;
    NSMutableArray *status = [NSMutableArray array];
    [status addObject:[NMURow title:NMUText(@"מסכים שנסגרו", @"Screens closed")
                             detail:[NSString stringWithFormat:@"%ld", (long)[NMUDefaults() integerForKey:kCount]] run:nil]];
    [status addObject:[NMURow title:NMUText(@"הפעם האחרונה", @"Last time") detail:NMUDate([NMUDefaults() objectForKey:kLast]) run:nil]];
    if (gStopped || gLearnedStopped)
        [status addObject:[NMURow title:NMUText(@"הסגירה בהשהיה. לחצו כדי להמשיך", @"Paused. Tap to resume") detail:nil run:^{
            gStopped = gLearnedStopped = NO;
            nmu_reset_closes();
            [me rebuild];
        }]];

    NSArray *options = @[
        [NMURow title:NMUText(@"סגירת אזהרת העדכון", @"Close the update alert") key:kCloseAlert on:YES],
        [NMURow title:NMUText(@"חסימת בקשות דירוג", @"Block rating requests") key:kBlockRating on:NO],
        [NMURow title:NMUText(@"הודעה בכל סגירה", @"Notice after each close") key:kNotify on:NO]];

    NSMutableArray *actions = [NSMutableArray arrayWithObject:
        [NMURow title:NMUText(@"בדיקה עם מסך לדוגמה", @"Test with a sample screen") detail:nil run:^{ [me test]; }]];
    if (self.screenClass)
        [actions addObject:[NMURow title:NMUText(@"לסגור תמיד את המסך שמתחת", @"Always close the screen below") detail:nil run:^{ [me blockScreen]; }]];
    [actions addObject:[NMURow title:NMUText(@"העתקת היומן", @"Copy the log") detail:nil run:^{ [me copyLog]; }]];

    NSMutableArray *blocked = [NSMutableArray array];
    [NMULearned() enumerateObjectsUsingBlock:^(NSDictionary *d, NSUInteger i, __unused BOOL *stop) {
        if (![d isKindOfClass:[NSDictionary class]]) return;
        NMURow *row = [NMURow title:[NSString stringWithFormat:NMUText(@"מסך %lu", @"Screen %lu"), (unsigned long)i + 1]
                             detail:[NSString stringWithFormat:NMUText(@"נחסם: %@, נסגר: %ld", @"Blocked: %@, closed: %ld"), NMUDate(d[@"d"]), (long)[d[@"n"] integerValue]]
                                run:^{ [me confirmUnblock:i]; }];
        row.learned = (NSInteger)i;
        [blocked addObject:row];
    }];

    _rows = @[status, options, actions, blocked];
    _headers = @[@"", @"", @"", blocked.count ? NMUText(@"מסכים חסומים", @"Blocked screens") : @""];
    _footers = @[gStopped || gLearnedStopped ? NMUText(@"אותו מסך חזר שוב ושוב בתוך דקה, אז הטוויק הפסיק לסגור אותו.", @"The same screen kept coming back within a minute, so the tweak stopped closing it.") : @"",
                 @"",
                 self.screenClass ? NMUText(@"לחסימת מסך אחר: פותחים את ההגדרות כשהוא מוצג.", @"To block another screen, open these settings while it is showing.") : NMUText(@"לחסימת מסך מציק: פותחים את ההגדרות כשהוא מוצג.", @"To block a screen that bothers you, open these settings while it is showing."),
                 [NSString stringWithFormat:NMUText(@"הטוויק רק מסתיר את האזהרה. פרצת האבטחה ב-iOS %@ נשארת עד שמעדכנים.\n\nגרסה %@, Omri Guez", @"This tweak only hides the alert. The security issue in iOS %@ remains until you update.\n\nVersion %@, Omri Guez"),
                  UIDevice.currentDevice.systemVersion, NMU_VERSION]];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)t { return (NSInteger)_rows.count; }
- (NSInteger)tableView:(__unused UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)_rows[(NSUInteger)s].count; }
- (NSString *)tableView:(__unused UITableView *)t titleForHeaderInSection:(NSInteger)s { NSString *x = _headers[(NSUInteger)s]; return x.length ? x : nil; }
- (NSString *)tableView:(__unused UITableView *)t titleForFooterInSection:(NSInteger)s { NSString *x = _footers[(NSUInteger)s]; return x.length ? x : nil; }
- (NMURow *)row:(NSIndexPath *)p { return _rows[(NSUInteger)p.section][(NSUInteger)p.row]; }

- (UITableViewCell *)tableView:(__unused UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    NMURow *row = [self row:p];
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:row.learned >= 0 ? UITableViewCellStyleSubtitle : UITableViewCellStyleValue1 reuseIdentifier:nil];
    c.textLabel.text = row.title;
    c.textLabel.numberOfLines = 0;
    c.detailTextLabel.text = row.detail;
    c.selectionStyle = row.run ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    if (row.run && row.learned < 0) c.textLabel.textColor = UIColor.systemBlueColor;
    if (row.key) {
        UISwitch *sw = [UISwitch new];
        sw.on = NMUOn(row.key, row.fallback);
        sw.accessibilityLabel = row.title;
        [sw addTarget:self action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
        objc_setAssociatedObject(sw, @selector(switched:), row.key, OBJC_ASSOCIATION_COPY_NONATOMIC);
        c.accessoryView = sw;
    }
    return c;
}
- (void)switched:(UISwitch *)sw { [NMUDefaults() setBool:sw.on forKey:objc_getAssociatedObject(sw, @selector(switched:))]; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    NMURow *row = [self row:p];
    if (row.run) row.run();
}
- (BOOL)tableView:(__unused UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self row:p].learned >= 0; }
- (void)tableView:(__unused UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)p {
    if (style == UITableViewCellEditingStyleDelete) [self unblock:(NSUInteger)[self row:p].learned];
}

- (void)confirmUnblock:(NSUInteger)i {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:NMUText(@"לבטל את החסימה של המסך הזה?", @"Unblock this screen?") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:NMUText(@"ביטול החסימה", @"Unblock") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) { [self unblock:i]; }]];
    [a addAction:[UIAlertAction actionWithTitle:NMUText(@"להשאיר חסום", @"Keep blocked") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)unblock:(NSUInteger)i {
    NSMutableArray *all = [NMULearned() mutableCopy];
    if (i < all.count) [all removeObjectAtIndex:i];
    [NMUDefaults() setObject:all forKey:kLearned];
    [self rebuild];
}

- (void)copyLog {
    NSString *log = [NSString stringWithContentsOfFile:NMULogPath() encoding:NSUTF8StringEncoding error:nil];
    if (log.length) UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"NoMetaUpdateAlert %@, iOS %@, %@ %@\n%@",
        NMU_VERSION, UIDevice.currentDevice.systemVersion, NSBundle.mainBundle.bundleIdentifier, NMUAppVersion(), log];
    NMUToast(self.view.window, log.length ? NMUText(@"היומן הועתק", @"Log copied") : NMUText(@"היומן ריק", @"The log is empty"));
}

- (void)test {
    UIWindow *w = self.window;
    [self leave:^{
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

- (void)blockScreen {
    UIWindow *w = self.window;
    NSString *problem = nil;
    if (self.screenSecure) problem = NMUText(@"אי אפשר לחסום מסך עם סיסמה", @"A screen with a password cannot be blocked");
    else if (self.screenLines.count < 3 || self.screenLines.count > 40)
        problem = NMUText(@"אי אפשר לזהות את המסך הזה בביטחון, אז הוא לא נחסם", @"This screen cannot be recognised reliably, so it was not blocked");
    if (problem) { NMUToast(self.view.window, problem); return; }
    NSArray *all = [NMULearned() arrayByAddingObject:@{ @"c": self.screenClass, @"h": self.screenLines, @"d": [NSDate date], @"n": @0 }];
    if (all.count > 20) all = [all subarrayWithRange:NSMakeRange(all.count - 20, 20)];
    [NMUDefaults() setObject:all forKey:kLearned];
    NMULog([NSString stringWithFormat:@"blocked a screen: %@, %lu lines", self.screenClass, (unsigned long)self.screenLines.count]);
    [self leave:^{ NMUToast(w, NMUText(@"המסך ייסגר מעכשיו לבד. אפשר לבטל בהגדרות", @"This screen will now close by itself. You can undo it in the settings")); }];
}
@end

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
    NSString *name = NSStringFromClass(w.class);
    if (objc_getAssociatedObject(w, key) || [name containsString:@"Keyboard"] || [name containsString:@"TextEffects"]) return;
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
    UIViewController *modal = NMUModalRoot(top);
    if ([modal isKindOfClass:[NMUNavigation class]] || [modal isKindOfClass:[NMUTestController class]]) return;
    NMUSettings *s = [[NMUSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    s.window = w;
    if (modal) {                                // only screens that opened on top of the app
        UIViewController *piece = NMUPiece(top, modal, NMUPushedIn(top));
        BOOL secure = NO;
        s.screenLines = NMULines(piece, &secure).allObjects;
        s.screenSecure = secure;
        s.screenClass = NSStringFromClass(piece.class);
    }
    [top presentViewController:[[NMUNavigation alloc] initWithRootViewController:s] animated:YES completion:nil];
}
@end

// A sheet that is opening: if its text is already there, it is hidden before it can be seen.
static void NMUEarlyLook(UIViewController *vc) {
    if (!vc.isBeingPresented || !vc.viewIfLoaded || !NMUOn(kCloseAlert, YES) || [vc isKindOfClass:[NMUNavigation class]]) return;
    if (!nmu_is_prompt(NMUScan(vc.view))) return;
    os_unfair_lock_lock(&gLock);
    gSignalTime = CACurrentMediaTime();
    os_unfair_lock_unlock(&gLock);
    NMUVeil(vc);
    NMUScheduleChecks();
}

#pragma mark - Hooks

// Labels get their text long before it is drawn, and some system drawing never reaches Core Text's public calls.
%hook UILabel
- (void)setText:(NSString *)text {
    %orig;
    if ([text isKindOfClass:[NSString class]]) NMUNote((__bridge CFStringRef)text);
}
- (void)setAttributedText:(NSAttributedString *)text {
    %orig;
    if ([text isKindOfClass:[NSAttributedString class]]) NMUNote((__bridge CFStringRef)text.string);
}
%end

%hook NSAttributedString
- (void)drawWithRect:(CGRect)rect options:(NSStringDrawingOptions)options context:(NSStringDrawingContext *)context {
    NMUNote((__bridge CFStringRef)self.string);
    %orig;
}
%end

%hook UIWindow
- (void)becomeKeyWindow {
    %orig;
    [[NMUMenu shared] attach:self];
    if (self.windowLevel == UIWindowLevelNormal && self.rootViewController) NMUWelcomeOnce(self);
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
    if (!self.presentingViewController || self.parentViewController || gStopped) return;
    __weak UIViewController *me = self;
    dispatch_async(dispatch_get_main_queue(), ^{ NMUEarlyLook(me); });
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, kAppearKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, kScanKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);     // shown again: look again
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
    // Back in the app: whatever is on screen gets a fresh look.
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(__unused NSNotification *n) {
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if (![s isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)s).windows) {
                UIViewController *top = w.hidden ? nil : NMUTop(w.rootViewController);
                if (top) objc_setAssociatedObject(top, kScanKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        NMUScheduleChecks();
    }];
    // One line per launch: no log file at all means that the tweak is not being loaded.
    NMULog([NSString stringWithFormat:@"loaded %@ in %@ %@", NMU_VERSION, NSBundle.mainBundle.bundleIdentifier, NMUAppVersion()]);
}
