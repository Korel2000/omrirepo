/*
 * iosprogramminghebrew — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <UIKit/UIKit.h>
#import <mach-o/dyld.h>
#import <string.h>
#if __has_include(<rootless.h>)
#import <rootless.h>
#else
#define ROOT_PATH_NS(path) (@"/var/jb" path)
#endif

static NSDictionary *gDict;
static NSMutableSet *gLogged;
static BOOL gActive = NO;

// Language gate: only translate when Hebrew is the active language, so switching
// the device language away from Hebrew restores the original strings.
static BOOL gHebrewActive = YES;
static BOOL gLangInit = NO;
static void IPHRefreshLanguage(void) {
    NSString *l = [[NSLocale preferredLanguages] firstObject] ?: @"";
    gHebrewActive = [l hasPrefix:@"he"];
}

static BOOL targetLoaded(void) {
    if (gActive) return YES;
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *p = _dyld_get_image_name(i);
        if (p && (strstr(p, "iOS-Programming.dylib") || strstr(p, "blatantsPatch.dylib"))) {
            gActive = YES;
            break;
        }
    }
    return gActive;
}

static NSString *tr(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length == 0 || !targetLoaded()) return s;
    if (!gLangInit) {
        gLangInit = YES;
        IPHRefreshLanguage();
        [[NSNotificationCenter defaultCenter] addObserverForName:NSCurrentLocaleDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *n){ IPHRefreshLanguage(); }];
    }
    if (!gHebrewActive) return s; // language gate: leave the original untouched
    NSString *k = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *h = gDict[k];
    if (h.length) return h;
    if ([k rangeOfCharacterFromSet:[NSCharacterSet letterCharacterSet]].location != NSNotFound) {
        @synchronized (gLogged) {
            if (![gLogged containsObject:k]) {
                [gLogged addObject:k];
                NSLog(@"[IOSProgHebrew] MISSING: %@", k);
            }
        }
    }
    return s;
}

%hook UILabel
- (void)setText:(NSString *)t {
    NSString *n = tr(t);
    %orig(n);
}
%end

%hook UIButton
- (void)setTitle:(NSString *)t forState:(UIControlState)s {
    NSString *n = tr(t);
    %orig(n, s);
}
%end

%hook UITextField
- (void)setPlaceholder:(NSString *)p {
    NSString *n = tr(p);
    %orig(n);
}
%end

%hook UIViewController
- (void)setTitle:(NSString *)t {
    NSString *n = tr(t);
    %orig(n);
}
%end

%hook UIAlertController
- (void)setTitle:(NSString *)t {
    NSString *n = tr(t);
    %orig(n);
}
- (void)setMessage:(NSString *)m {
    NSString *n = tr(m);
    %orig(n);
}
%end

%hook UIViewController
- (void)setTitle:(NSString *)t {
    NSString *n = tr(t);
    %orig(n);
}
%end

%hook UIAlertController
- (void)setTitle:(NSString *)t {
    NSString *n = tr(t);
    %orig(n);
}
- (void)setMessage:(NSString *)m {
    NSString *n = tr(m);
    %orig(n);
}
%end

%ctor {
    @autoreleasepool {
        NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
        gActive = (bid.length > 0 && ![bid hasPrefix:@"com.apple."]);
        gLogged = [NSMutableSet set];
        gDict = [@{
            @"Language": @"שפה", @"Skills": @"מיומנויות", @"App": @"אפליקציה",
            @"Rate": @"דרג", @"Test": @"מבחן", @"Honor": @"הישגים", @"Unlock": @"פתיחה",
            @"The Basics": @"יסודות", @"Data Types": @"סוגי נתונים",
            @"Control Flow": @"בקרת זרימה", @"Function": @"פונקציות",
            @"Class": @"מחלקות", @"Extension": @"הרחבות", @"Foundation": @"Foundation",
            @"Advanced": @"מתקדם", @"Project": @"פרויקט"
        } mutableCopy];
        NSString *path = ROOT_PATH_NS(@"/Library/Application Support/IOSProgrammingHebrew/he.plist");
        NSDictionary *extra = [NSDictionary dictionaryWithContentsOfFile:path];
        if (extra) [gDict addEntriesFromDictionary:extra];
        %init;
    }
}
