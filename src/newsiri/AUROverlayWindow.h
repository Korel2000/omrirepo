/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <UIKit/UIKit.h>

// A self-contained, high-level window that presents an Apple-style response
// card over the live Siri UI, fills in live while streaming, and speaks the
// final answer with proper audio ducking.
@interface AUROverlayWindow : NSObject

+ (instancetype)shared;

// Instant feedback the moment routing is decided.
- (void)showThinking;

// Streaming lifecycle.
- (void)beginStreaming;                 // clears card, keeps it on screen
- (void)appendToken:(NSString *)delta;  // grow the card live
- (void)finishStreamingAndSpeak:(BOOL)speak;

// One-shot (non-streaming) convenience.
- (void)showAnswer:(NSString *)text speak:(BOOL)speak;
- (void)showError:(NSString *)message;

- (void)dismissAnimated:(BOOL)animated;

@end
