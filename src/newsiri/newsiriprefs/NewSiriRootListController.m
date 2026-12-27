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

#pragma mark - Language

// uiLang pref: 0 = English, 1 = Hebrew. Unset -> follow the device language.
- (BOOL)isHebrew {
    CFPreferencesAppSynchronize(CFSTR("com.omri.newsiri"));
    NSNumber *v = (__bridge_transfer NSNumber *)
        CFPreferencesCopyAppValue(CFSTR("uiLang"), CFSTR("com.omri.newsiri"));
    if (v) return v.integerValue == 1;
    return [[[NSLocale preferredLanguages] firstObject] hasPrefix:@"he"];
}

- (NSDictionary *)hebrewStrings {
    return @{
        @"Language": @"שפה",
        @"Enabled": @"מופעל",
        @"Mode": @"מצב",
        @"Managed": @"מנוהל",
        @"Advanced": @"מתקדם",
        @"Select service": @"בחירת שירות",
        @"API key": @"מפתח API",
        @"Trigger word": @"מילת הפעלה",
        @"Model": @"מודל",
        @"Reset chat context": @"איפוס הקשר השיחה",
        @"Credits": @"קרדיטים",
        @"empty = route everything": @"ריק = נתב הכול",
        @"Advanced lets you pick the service and enter your own API key. Managed uses the built-in relay.":
            @"מצב מתקדם מאפשר לבחור שירות ולהזין מפתח API משלך. מצב מנוהל משתמש בממסר המובנה.",
        @"Your key is stored locally in com.omri.newsiri.plist and is never sent anywhere except the provider.":
            @"המפתח נשמר מקומית ב-com.omri.newsiri.plist ולא נשלח לשום מקום מלבד הספק.",
    };
}

- (NSString *)L:(NSString *)en {
    if (![self isHebrew] || en.length == 0) return en;
    return [self hebrewStrings][en] ?: en;
}

#pragma mark - Specifiers

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [self loadSpecifiersFromPlistName:@"Root" target:self];
        if ([self isHebrew]) [self localize:specs];
        _specifiers = specs;
        [self registerLanguageObserver];
    }
    return _specifiers;
}

- (void)localize:(NSArray *)specs {
    NSDictionary *dict = [self hebrewStrings];
    for (PSSpecifier *s in specs) {
        // Title
        if (s.name && dict[s.name]) [s setName:dict[s.name]];
        // Group footer
        NSString *footer = [s propertyForKey:@"footerText"];
        if (footer && dict[footer]) [s setProperty:dict[footer] forKey:@"footerText"];
        // Text-field placeholder
        NSString *ph = [s propertyForKey:@"placeholder"];
        if (ph && dict[ph]) [s setProperty:dict[ph] forKey:@"placeholder"];
        // Segment option titles (Managed/Advanced etc.) — keep brand names as-is.
        NSArray *titles = [s propertyForKey:@"validTitles"];
        if ([titles isKindOfClass:NSArray.class]) {
            NSMutableArray *t = [NSMutableArray array];
            for (NSString *x in titles) [t addObject:(dict[x] ?: x)];
            [s setProperty:t forKey:@"validTitles"];
        }
    }
}

// Rebuild the whole pane in the new language when the user flips the switcher.
- (void)registerLanguageObserver {
    static int token;
    static dispatch_once_t once;
    __weak typeof(self) weakSelf = self;
    dispatch_once(&once, ^{
        notify_register_dispatch("com.omri.newsiri/uiLang", &token,
            dispatch_get_main_queue(), ^(int t) {
                typeof(self) s = weakSelf;
                if (!s) return;
                s->_specifiers = nil;
                [s reloadSpecifiers];
                [s applyDirection];
            });
    });
}

- (void)applyDirection {
    UISemanticContentAttribute dir = [self isHebrew]
        ? UISemanticContentAttributeForceRightToLeft
        : UISemanticContentAttributeForceLeftToRight;
    self.view.semanticContentAttribute = dir;
    self.table.semanticContentAttribute = dir;
    [self.table reloadData];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self applyDirection];
}

#pragma mark - Buttons

- (void)resetContext {
    notify_post("com.omri.newsiri/resetContext");
    BOOL he = [self isHebrew];
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:(he ? @"בוצע" : @"Done")
                         message:(he ? @"הקשר השיחה נוקה." : @"Conversation context cleared.")
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK"
                                          style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)showCredits {
    BOOL he = [self isHebrew];
    NSString *msg = he
        ? @"\nמאת Omri Guez\n\nמנתב את Siri ל-Gemini / ChatGPT\nעם שכבת-על נייטיבית."
        : @"\nBy Omri Guez\n\nRoutes Siri to Gemini / ChatGPT\nwith a native overlay.";
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"NewSiri" message:msg
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:(he ? @"סגור" : @"Close")
                                          style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
