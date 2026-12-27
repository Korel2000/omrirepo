/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <notify.h>

static NSInteger NSCurrentUILang(void) {
    CFPreferencesAppSynchronize(CFSTR("com.omri.newsiri"));
    NSNumber *v = (__bridge_transfer NSNumber *)
        CFPreferencesCopyAppValue(CFSTR("uiLang"), CFSTR("com.omri.newsiri"));
    if (v) return v.integerValue;                      // 0 = English, 1 = Hebrew
    return [[[NSLocale preferredLanguages] firstObject] hasPrefix:@"he"] ? 1 : 0;
}

#pragma mark - Language picker (the "Language" button opens this list)

@interface NewSiriLanguageController : PSListController
@end

@implementation NewSiriLanguageController

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *s = [NSMutableArray array];
        [s addObject:[PSSpecifier emptyGroupSpecifier]];
        NSArray *langs = @[ @{@"name": @"English", @"val": @0},
                            @{@"name": @"עברית",   @"val": @1} ];
        for (NSDictionary *l in langs) {
            PSSpecifier *sp = [PSSpecifier preferenceSpecifierNamed:l[@"name"]
                target:self set:NULL get:NULL detail:Nil cell:PSLinkCell edit:Nil];
            [sp setProperty:l[@"val"] forKey:@"langVal"];
            [s addObject:sp];
        }
        _specifiers = s;
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL he = (NSCurrentUILang() == 1);
    self.title = he ? @"שפה" : @"Language";
    self.view.semanticContentAttribute = he
        ? UISemanticContentAttributeForceRightToLeft
        : UISemanticContentAttributeForceLeftToRight;
    [self.table reloadData];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [super tableView:tv cellForRowAtIndexPath:ip];
    PSSpecifier *sp = [self specifierAtIndexPath:ip];
    NSNumber *v = [sp propertyForKey:@"langVal"];
    if (v) cell.accessoryType = (v.integerValue == NSCurrentUILang())
        ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    PSSpecifier *sp = [self specifierAtIndexPath:ip];
    NSNumber *v = [sp propertyForKey:@"langVal"];
    if (!v) return;
    CFPreferencesSetAppValue(CFSTR("uiLang"), (__bridge CFNumberRef)v, CFSTR("com.omri.newsiri"));
    CFPreferencesAppSynchronize(CFSTR("com.omri.newsiri"));
    notify_post("com.omri.newsiri/uiLang");
    [tv reloadData];
    [self.navigationController popViewControllerAnimated:YES];
}

@end

#pragma mark - Root

@interface NewSiriRootListController : PSListController
@end

@implementation NewSiriRootListController

- (BOOL)isHebrew { return NSCurrentUILang() == 1; }

- (NSDictionary *)hebrewStrings {
    return @{
        @"Language": @"שפה",
        @"Enabled": @"מופעל",
        @"Mode": @"מצב",
        @"Select service": @"בחירת שירות",
        @"API key": @"מפתח API",
        @"Trigger word": @"מילת הפעלה",
        @"Custom word": @"מילה מותאמת",
        @"Model": @"מודל",
        @"Reset chat context": @"איפוס הקשר השיחה",
        @"Test connection": @"בדיקת חיבור",
        @"Credits": @"קרדיטים",
        @"used when Custom is selected": @"בשימוש כשנבחר Custom",
        @"Advanced lets you pick the service and enter your own API key. Managed uses the built-in relay.":
            @"מצב מתקדם מאפשר לבחור שירות ולהזין מפתח API משלך. מצב מנוהל משתמש בממסר המובנה.",
        @"Your key is stored locally in com.omri.newsiri.plist and is never sent anywhere except the provider.":
            @"המפתח נשמר מקומית ב-com.omri.newsiri.plist ולא נשלח לשום מקום מלבד הספק.",
        @"Off sends everything Siri does not handle to the AI. Gemini or ChatGPT route only when you start with Hey Gemini or Hey ChatGPT. Custom uses your own word above.":
            @"Off שולח ל-AI כל מה ש-Siri לא מטפל בו. Gemini או ChatGPT מנתבים רק כשמתחילים ב-\"היי Gemini\" או \"היי ChatGPT\". Custom משתמש במילה שלך למעלה.",
        @"Fast is cheaper and quicker; Pro is smarter. The exact model is chosen automatically for the selected service.":
            @"מהיר זול ומהיר יותר; Pro חכם יותר. המודל המדויק נבחר אוטומטית לפי השירות.",
    };
}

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
        if (s.name && dict[s.name]) [s setName:dict[s.name]];
        NSString *footer = [s propertyForKey:@"footerText"];
        if (footer && dict[footer]) [s setProperty:dict[footer] forKey:@"footerText"];
        NSString *ph = [s propertyForKey:@"placeholder"];
        if (ph && dict[ph]) [s setProperty:dict[ph] forKey:@"placeholder"];
    }
}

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

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Reflect a language change made in the picker when returning here.
    _specifiers = nil;
    [self reloadSpecifiers];
    [self applyDirection];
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

- (void)alert:(NSString *)title msg:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg
                                                      preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:a animated:YES completion:nil];
}

// Send one test prompt straight to the chosen service so the user can confirm
// their API key / service / model work, independent of the Siri hook.
- (void)testConnection {
    BOOL he = [self isHebrew];
    CFPreferencesAppSynchronize(CFSTR("com.omri.newsiri"));
    NSString *key = (__bridge_transfer NSString *)
        CFPreferencesCopyAppValue(CFSTR("apiKey"), CFSTR("com.omri.newsiri"));
    NSInteger service = [(__bridge_transfer NSNumber *)
        CFPreferencesCopyAppValue(CFSTR("service"), CFSTR("com.omri.newsiri")) integerValue];
    NSInteger tier = [(__bridge_transfer NSNumber *)
        CFPreferencesCopyAppValue(CFSTR("modelTier"), CFSTR("com.omri.newsiri")) integerValue];

    if (key.length == 0) {
        [self alert:(he ? @"אין מפתח API" : @"No API key")
                msg:(he ? @"הזן מפתח API קודם." : @"Enter an API key first.")];
        return;
    }

    NSString *prompt = @"Reply with one short friendly sentence to confirm the connection works.";
    NSMutableURLRequest *req;
    NSString *(^extract)(NSDictionary *);

    if (service == 1) { // OpenAI
        NSString *model = (tier >= 1) ? @"gpt-4o" : @"gpt-4o-mini";
        req = [NSMutableURLRequest requestWithURL:
            [NSURL URLWithString:@"https://api.openai.com/v1/chat/completions"]];
        [req setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{
            @"model": model, @"messages": @[@{@"role": @"user", @"content": prompt}]
        } options:0 error:nil];
        extract = ^NSString *(NSDictionary *j){ return j[@"choices"][0][@"message"][@"content"]; };
    } else { // Gemini
        NSString *model = (tier >= 1) ? @"gemini-2.5-pro" : @"gemini-2.0-flash";
        NSString *url = [NSString stringWithFormat:
            @"https://generativelanguage.googleapis.com/v1beta/models/%@:generateContent?key=%@",
            model, key];
        req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{
            @"contents": @[@{@"parts": @[@{@"text": prompt}]}]
        } options:0 error:nil];
        extract = ^NSString *(NSDictionary *j){
            return j[@"candidates"][0][@"content"][@"parts"][0][@"text"]; };
    }
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.timeoutInterval = 20;

    [self alert:(he ? @"בודק…" : @"Testing…")
            msg:(he ? @"שולח בקשה לשירות." : @"Sending a request to the service.")];

    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:
      ^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSString *title, *msg;
        if (error) {
            title = (he ? @"נכשל" : @"Failed"); msg = error.localizedDescription;
        } else {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data ?: [NSData data]
                                                             options:0 error:nil];
            NSString *answer = nil; @try { answer = extract(j); } @catch (__unused id e) {}
            if (answer.length) {
                title = (he ? @"עובד! ✅" : @"Works! ✅"); msg = answer;
            } else {
                title = (he ? @"שגיאה מהשירות" : @"Service error");
                NSString *apiErr = j[@"error"][@"message"];
                msg = apiErr ?: (he ? @"תשובה ריקה או מפתח שגוי." : @"Empty response or bad key.");
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            UIViewController *top = self;
            while (top.presentedViewController) top = top.presentedViewController;
            [top dismissViewControllerAnimated:NO completion:^{ [self alert:title msg:msg]; }];
        });
    }] resume];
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
