#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <notify.h>

@interface AuraRootListController : PSListController
@end

@implementation AuraRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

// "Reset chat context" button.
- (void)resetContext {
    // Clear persisted history + poke the tweak to drop its in-memory context.
    notify_post("com.omri.aura/resetContext");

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
        alertControllerWithTitle:@"Aura"
                         message:@"\nBy Omri\n\nRoutes Siri to Gemini / ChatGPT\nwith a native overlay."
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Close"
                                          style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
