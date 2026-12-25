/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <Foundation/Foundation.h>

// Lightweight cross-process transport.
//   assistantd  ->  sendQuery:   (catch + suppress happen there)
//   UI process  ->  startListening:  (API call + overlay happen there)
//
// Uses a Darwin notification + a cache file for the payload, so there is no
// rocketbootstrap dependency. The query text is short and non-sensitive.
@interface AURBridge : NSObject

+ (void)sendQuery:(NSString *)text;

// handler runs on the main queue of the UI process with the recognized text.
+ (void)startListeningWithHandler:(void (^)(NSString *query))handler;

@end
