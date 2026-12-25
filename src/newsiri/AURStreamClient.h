/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <Foundation/Foundation.h>
#import "AURManager.h"

// Parses a provider's SSE stream and emits plain-text deltas.
@interface AURStreamClient : NSObject

- (instancetype)initWithService:(AURService)service;

- (void)runRequest:(NSURLRequest *)request
           onToken:(void (^)(NSString *delta))onToken
            onDone:(void (^)(NSString *full, NSError *error))onDone;

@end
