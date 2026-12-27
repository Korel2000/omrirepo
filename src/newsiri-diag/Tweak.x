/*
 * NewSiri Diagnostic — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 *
 * TEMPORARY. Injects into the Siri UI process (SiriViewService / SiriNCService),
 * where the recognized text is both carried (AFTranscription) and displayed
 * (UILabel). Logs the text and the caller backtrace into the process's OWN
 * preferences domain, which lands in a Filza-readable global plist, e.g.
 * /var/mobile/Library/Preferences/com.apple.SiriViewService.plist under the
 * key "NewSiriDiagFindings". Always calls originals; only reads.
 */

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static CFStringRef gDom = NULL;
static NSMutableDictionary *gOrig;
static int gLogged = 0;
static BOOL gLabelHook = NO;   // only log UILabel text in the Siri UI processes

static void prefsAppend(NSString *line) {
    NSLog(@"[NewSiriDiag] %@", line);
    if (!gDom) return;
    CFPropertyListRef cur = CFPreferencesCopyAppValue(CFSTR("NewSiriDiagFindings"), gDom);
    NSMutableArray *arr = (cur && CFGetTypeID(cur) == CFArrayGetTypeID())
        ? [(__bridge NSArray *)cur mutableCopy] : [NSMutableArray array];
    if (cur) CFRelease(cur);
    [arr addObject:line];
    while (arr.count > 100) [arr removeObjectAtIndex:0];
    CFPreferencesSetAppValue(CFSTR("NewSiriDiagFindings"), (__bridge CFArrayRef)arr, gDom);
    CFPreferencesAppSynchronize(gDom);
}

static NSString *backtraceShort(void) {
    NSArray *bt = [NSThread callStackSymbols];
    NSMutableString *f = [NSMutableString string];
    for (NSUInteger i = 1; i < MIN(bt.count, (NSUInteger)6); i++) [f appendFormat:@" || %@", bt[i]];
    return f;
}

// Skip labels coming from noisy status/clock/media/springboard modules so the
// Siri transcription is not drowned out.
static BOOL isNoise(NSString *bt) {
    static NSArray *noise = nil;
    if (!noise) noise = @[@"UptimeModule", @"MediaControls", @"SystemStatusUI",
                          @"BaseBoard", @"PhoneHub", @"CoverSheet",
                          @"SpringBoardUIServices", @"SpringBoardHome", @"NanoTimeKit"];
    for (NSString *n in noise) if ([bt containsString:n]) return YES;
    return NO;
}

// --- UI text (the "you said ..." label) ---
%hook UILabel
- (void)setText:(NSString *)t {
    %orig;
    if (gLabelHook && gLogged < 200 && [t isKindOfClass:[NSString class]] &&
        t.length >= 4 && t.length <= 120 && [t containsString:@" "]) {
        NSString *bt = backtraceShort();
        if (isNoise(bt)) return;          // drop clock/status/media spam
        gLogged++;
        prefsAppend([NSString stringWithFormat:@"UILabel.setText = \"%@\"%@", t, bt]);
    }
}
%end

// --- AFTranscription accessors (the recognized text object) ---
static id diag_imp(id self, SEL _cmd) {
    IMP orig = (IMP)[gOrig[NSStringFromSelector(_cmd)] pointerValue];
    id result = ((id(*)(id, SEL))orig)(self, _cmd);
    if (gLogged < 80 && [result isKindOfClass:[NSString class]] && [(NSString *)result length] > 0) {
        gLogged++;
        prefsAppend([NSString stringWithFormat:@"TEXT -[AFTranscription %@] = \"%@\"%@",
                     NSStringFromSelector(_cmd), result, backtraceShort()]);
    }
    return result;
}

%ctor {
    @autoreleasepool {
        NSString *proc = [NSProcessInfo processInfo].processName;
        NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
        gDom = bid.length ? (__bridge_retained CFStringRef)[bid copy]
                          : CFSTR("com.apple.SiriViewService");
        gOrig = [NSMutableDictionary dictionary];

        gLabelHook = ([proc isEqualToString:@"SpringBoard"] ||
                      [proc isEqualToString:@"SiriViewService"] ||
                      [proc isEqualToString:@"SiriNCService"]);
        CFPreferencesSetAppValue(CFSTR("NewSiriDiagFindings"), NULL, gDom);
        prefsAppend([NSString stringWithFormat:@"=== NewSiri diag v6 loaded in %@ v7 (domain %@) ===",
                     proc, bid ?: @"?"]);

        Class cls = objc_getClass("AFTranscription");
        if (cls) {
            unsigned int count = 0;
            Method *methods = class_copyMethodList(cls, &count);
            int hooked = 0;
            for (unsigned i = 0; i < count; i++) {
                Method m = methods[i];
                const char *enc = method_getTypeEncoding(m);
                if (!enc || enc[0] != '@') continue;
                if (method_getNumberOfArguments(m) != 2) continue;
                SEL sel = method_getName(m);
                gOrig[NSStringFromSelector(sel)] =
                    [NSValue valueWithPointer:(void *)method_getImplementation(m)];
                method_setImplementation(m, (IMP)diag_imp);
                hooked++;
            }
            free(methods);
            prefsAppend([NSString stringWithFormat:@"Hooked %d AFTranscription accessors.", hooked]);
        } else {
            prefsAppend(@"AFTranscription not in this process (UILabel hook still active).");
        }
        %init;
    }
}
