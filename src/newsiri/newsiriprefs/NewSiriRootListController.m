/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <notify.h>

@interface NewSiriRootListController : PSListController
@end

@implementation NewSiriRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

// "Reset chat context" button.
- (void)resetContext {
    // Clear persisted history + poke the tweak to drop its in-memory context.
    notify_post("com.omri.newsiri/resetContext");

    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"Done"
                         message:@"Conversation context cleared."
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK"
                                          style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

// "Credits" button.
- (void)showCredits {
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"NewSiri"
                         message:@"\nBy Omri\n\nRoutes Siri to Gemini / ChatGPT\nwith a native overlay."
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Close"
                                          style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
