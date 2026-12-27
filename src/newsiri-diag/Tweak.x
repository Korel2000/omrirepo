/*
 * NewSiri Diagnostic — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 *
 * TEMPORARY tool. Injects only into assistantd. It swizzles the string
 * accessors of AFTranscription (the object that carries what Siri heard) and,
 * when one returns text, logs the selector, the text, and the caller backtrace
 * (which reveals the real handler method to hook). It always calls the original
 * implementation and only reads — it changes nothing about Siri's behaviour.
 */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSString *gLogPath = nil;
static NSMutableDictionary *gOrig;   // selector name -> IMP (as pointer value)
static int gLogged = 0;

static void diagWrite(NSString *line) {
    NSLog(@"[NewSiriDiag] %@", line);
    if (!gLogPath) return;
    FILE *f = fopen(gLogPath.UTF8String, "a");
    if (f) { fputs([[line stringByAppendingString:@"\n"] UTF8String], f); fclose(f); }
}

// Pick the first path assistantd is allowed to write to.
static void pickLogPath(void) {
    NSArray *candidates = @[
        @"/var/mobile/Library/Caches/newsiri-diag.txt",
        @"/var/mobile/Media/newsiri-diag.txt",
        @"/var/mobile/Documents/newsiri-diag.txt",
        @"/var/tmp/newsiri-diag.txt",
        @"/tmp/newsiri-diag.txt",
    ];
    for (NSString *p in candidates) {
        NSError *e = nil;
        BOOL ok = [@"NewSiri diagnostic log\n" writeToFile:p atomically:YES
                                                  encoding:NSUTF8StringEncoding error:&e];
        if (ok) { gLogPath = p; NSLog(@"[NewSiriDiag] writing to %@", p); return; }
    }
    NSLog(@"[NewSiriDiag] no writable file path; using NSLog only");
}

static id diag_imp(id self, SEL _cmd) {
    IMP orig = (IMP)[gOrig[NSStringFromSelector(_cmd)] pointerValue];
    id result = ((id(*)(id, SEL))orig)(self, _cmd);
    if (gLogged < 60 && [result isKindOfClass:[NSString class]] && [(NSString *)result length] > 0) {
        gLogged++;
        NSArray *bt = [NSThread callStackSymbols];
        NSMutableString *frames = [NSMutableString string];
        for (NSUInteger i = 1; i < MIN(bt.count, (NSUInteger)7); i++)
            [frames appendFormat:@"\n    %@", bt[i]];
        diagWrite([NSString stringWithFormat:
            @"TEXT via -[AFTranscription %@] = \"%@\"  <-- caller:%@",
            NSStringFromSelector(_cmd), result, frames]);
    }
    return result;
}

%ctor {
    @autoreleasepool {
        if (![[NSProcessInfo processInfo].processName isEqualToString:@"assistantd"]) return;
        gOrig = [NSMutableDictionary dictionary];
        pickLogPath();

        Class cls = objc_getClass("AFTranscription");
        if (!cls) {
            diagWrite(@"AFTranscription NOT found. Classes with Transcription/Recognition in the name:");
            unsigned int n = 0;
            Class *all = objc_copyClassList(&n);
            for (unsigned i = 0; i < n; i++) {
                const char *nm = class_getName(all[i]);
                if (nm && (strstr(nm, "Transcription") || strstr(nm, "Recogni") ||
                           strstr(nm, "Dictation") || strstr(nm, "SpeechResult")))
                    diagWrite([NSString stringWithFormat:@"  class: %s", nm]);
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
            if (method_getNumberOfArguments(m) != 2) continue; // no arguments (self, _cmd)
            SEL sel = method_getName(m);
            gOrig[NSStringFromSelector(sel)] =
                [NSValue valueWithPointer:(void *)method_getImplementation(m)];
            method_setImplementation(m, (IMP)diag_imp);
            hooked++;
        }
        free(methods);
        diagWrite([NSString stringWithFormat:
            @"Hooked %d AFTranscription accessors. Now say something to Siri, e.g. \"what time is it\".",
            hooked]);
    }
}
