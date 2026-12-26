/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import "AURManager.h"
#import "AUROverlayWindow.h"
#import "AURBridge.h"

// ============================================================================
//  ARCHITECTURE
//  ------------
//  assistantd (backend, NO UI):  catch the transcription, decide routing,
//                                suppress Siri's turn, hand the text to the
//                                UI process via AURBridge.
//  SiriViewService (UI):         receive the text, stream the LLM answer,
//                                present the overlay + speak.
//
//  INTERCEPTION POINT — confirm on YOUR iOS version with frida (see README):
//    frida-trace -U -n assistantd -m "*[* *rocessRecognized*]" \
//                                 -m "*[AFTranscription *]"
// ============================================================================

@interface AFTranscription : NSObject
- (NSString *)utteranceString;   // confirm real accessor via class-dump
@end

#pragma mark - assistantd: catch + suppress + broadcast

%group Backend

// TODO: replace THESpeechHandler with the class frida shows you.
%hook THESpeechHandler

- (void)processRecognizedSpeech:(AFTranscription *)transcription {
    @try {
        NSString *text = [transcription utteranceString];
        if ([AURManager.shared shouldRoute:text]) {
            [AURBridge sendQuery:text];   // UI process takes it from here
            return;                        // suppress native Siri turn
        }
    } @catch (__unused id e) {}
    %orig;
}

%end
%end  // Backend

#pragma mark - UI process: stream + overlay

// Plain function (no hooks here), so it lives outside any %group.
static void AURHandleQuery(NSString *query) {
    AUROverlayWindow *ui = AUROverlayWindow.shared;
    [ui beginStreaming];
    [AURManager.shared askStreaming:query
        onToken:^(NSString *delta) { [ui appendToken:delta]; }
         onDone:^(NSString *full, NSError *error) {
            if (error && full.length == 0) [ui showError:error.localizedDescription ?: @"No response"];
            else [ui finishStreamingAndSpeak:YES];
        }];
}

#pragma mark - init

%ctor {
    NSString *proc = NSProcessInfo.processInfo.processName;
    if ([proc isEqualToString:@"assistantd"]) {
        %init(Backend);
    } else {
        // Any injected UI process that owns the active Siri scene.
        [AURBridge startListeningWithHandler:^(NSString *q){ AURHandleQuery(q); }];
    }
}
