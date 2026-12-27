/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AURService) {
    AURServiceGemini = 0,
    AURServiceOpenAI = 1,
};

@interface AURManager : NSObject

@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) AURService service;
@property (nonatomic, assign) BOOL advancedMode;      // Advanced vs Managed
@property (nonatomic, copy)   NSString *apiKey;
@property (nonatomic, copy)   NSString *model;         // gemini-2.0-flash / gpt-4o-mini
@property (nonatomic, copy)   NSString *systemPrompt;
@property (nonatomic, copy)   NSString *triggerWord;   // custom word (preset 3)
@property (nonatomic, assign) NSInteger triggerPreset; // 0 off, 1 Gemini, 2 ChatGPT, 3 custom

+ (instancetype)shared;

- (BOOL)shouldRoute:(NSString *)utterance;

// Streaming ask. onToken fires on the main queue for each delta; onDone fires
// once with the full text (or an error). Conversation context is recorded here.
- (void)askStreaming:(NSString *)utterance
             onToken:(void (^)(NSString *delta))onToken
              onDone:(void (^)(NSString *full, NSError *error))onDone;

- (void)resetContext;

// Strip markdown so TTS reads clean prose (no "asterisk asterisk").
+ (NSString *)plainForSpeech:(NSString *)markdown;

@end
