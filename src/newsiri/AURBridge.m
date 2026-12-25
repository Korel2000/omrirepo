/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import "AURBridge.h"
#import <notify.h>

static NSString *const kQueryNote = @"com.omri.newsiri/query";
static NSString *const kQueryFile = @"/var/mobile/Library/Caches/com.omri.newsiri.query";

@implementation AURBridge

+ (void)sendQuery:(NSString *)text {
    if (text.length == 0) return;
    // Atomically drop the payload, then fire the notification.
    [text writeToFile:kQueryFile atomically:YES
             encoding:NSUTF8StringEncoding error:nil];
    notify_post(kQueryNote.UTF8String);
}

+ (void)startListeningWithHandler:(void (^)(NSString *))handler {
    static int token;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        notify_register_dispatch(kQueryNote.UTF8String, &token,
                                 dispatch_get_main_queue(), ^(int t) {
            NSString *q = [NSString stringWithContentsOfFile:kQueryFile
                                                    encoding:NSUTF8StringEncoding error:nil];
            if (q.length && handler) handler(q);
        });
    });
}

@end
