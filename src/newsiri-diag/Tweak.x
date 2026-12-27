/*
 * NewSiri Diagnostic — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 *
 * TEMPORARY tool. Injects only into assistantd. It swizzles the string
 * accessors of AFTranscription (the object that carries what Siri heard) and
 * records the selector, the text, and the caller backtrace (which reveals the
 * real handler to hook). Findings are written through cfprefsd into
 * /var/mobile/Library/Preferences/com.omri.newsiridiag.plist (Filza-readable),
 * because assistantd's sandbox blocks ordinary file writes. Always calls the
 * original implementation; only reads.
 */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#define kDiagDomain CFSTR("com.apple.assistantd")

static NSMutableDictionary *gOrig;   // selector name -> IMP (pointer value)
static int gLogged = 0;

static void prefsAppend(NSString *line) {
    NSLog(@"[NewSiriDiag] %@", line);
    CFPropertyListRef cur = CFPreferencesCopyAppValue(CFSTR("NewSiriDiagFindings"), kDiagDomain);
    NSMutableArray *arr = (cur && CFGetTypeID(cur) == CFArrayGetTypeID())
        ? [(__bridge NSArray *)cur mutableCopy] : [NSMutableArray array];
    if (cur) CFRelease(cur);
    [arr addObject:line];
    while (arr.count > 80) [arr removeObjectAtIndex:0];
    CFPreferencesSetAppValue(CFSTR("NewSiriDiagFindings"), (__bridge CFArrayRef)arr, kDiagDomain);
    CFPreferencesAppSynchronize(kDiagDomain);
}

static id diag_imp(id self, SEL _cmd) {
    IMP orig = (IMP)[gOrig[NSStringFromSelector(_cmd)] pointerValue];
    id result = ((id(*)(id, SEL))orig)(self, _cmd);
    if (gLogged < 60 && [result isKindOfClass:[NSString class]] && [(NSString *)result length] > 0) {
        gLogged++;
        NSArray *bt = [NSThread callStackSymbols];
        NSMutableString *frames = [NSMutableString string];
        for (NSUInteger i = 1; i < MIN(bt.count, (NSUInteger)7); i++)
            [frames appendFormat:@" || %@", bt[i]];
        prefsAppend([NSString stringWithFormat:
            @"TEXT -[AFTranscription %@] = \"%@\" caller:%@",
            NSStringFromSelector(_cmd), result, frames]);
    }
    return result;
}

%ctor {
    @autoreleasepool {
        if (![[NSProcessInfo processInfo].processName isEqualToString:@"assistantd"]) return;
        gOrig = [NSMutableDictionary dictionary];

        // Reset previous run and prove the tweak loaded + prefs are writable.
        CFPreferencesSetAppValue(CFSTR("NewSiriDiagFindings"), NULL, kDiagDomain);
        CFPreferencesAppSynchronize(kDiagDomain);
        prefsAppend(@"=== NewSiri diagnostic v2 loaded in assistantd ===");

        Class cls = objc_getClass("AFTranscription");
        if (!cls) {
            prefsAppend(@"AFTranscription NOT found. Candidate classes:");
            unsigned int n = 0;
            Class *all = objc_copyClassList(&n);
            for (unsigned i = 0; i < n; i++) {
                const char *nm = class_getName(all[i]);
                if (nm && (strstr(nm, "Transcription") || strstr(nm, "Recogni") ||
                           strstr(nm, "Dictation") || strstr(nm, "SpeechResult")))
                    prefsAppend([NSString stringWithFormat:@"class: %s", nm]);
            }
            free(all);
            return;
        }

        unsigned int count = 0;
        Method *methods = class_copyMethodList(cls, &count);
        int hooked = 0;
        for (unsigned i = 0; i < count; i++) {
            Method m = methods[i];
            const char *enc = method_getTypeEncoding(m);
            if (!enc || enc[0] != '@') continue;              // returns an object
            if (method_getNumberOfArguments(m) != 2) continue; // no args (self, _cmd)
            SEL sel = method_getName(m);
            gOrig[NSStringFromSelector(sel)] =
                [NSValue valueWithPointer:(void *)method_getImplementation(m)];
            method_setImplementation(m, (IMP)diag_imp);
            hooked++;
        }
        free(methods);
        prefsAppend([NSString stringWithFormat:
            @"Hooked %d AFTranscription accessors. Now talk to Siri (e.g. 'what time is it').",
            hooked]);
    }
}
