/*
 * appdatahebrew — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// AppDataHebrew — Hebrew translation for the AppData tweak UI.
// Translated by Omri Guez. Rootless, SpringBoard + Preferences.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#define ADH_CREDIT_GROUP @"תרגום לעברית"
#define ADH_CREDIT_ROW @"תורגם על ידי Omri Guez"
#define ADH_FOOTER_FIRST_LINE @"Swipe up/down or 3D Touch to open."

static NSDictionary<NSString *, NSString *> *gTranslations; // exact keys
static NSDictionary<NSString *, NSString *> *gLowerToKey;   // lowercase -> exact key
static NSSet<NSString *> *gGenericKeys;   // words that also appear in other Settings pages
static BOOL gIsPreferences = NO;
static NSMutableDictionary<NSString *, NSNumber *> *gClassContextCache;

#pragma mark - Language gate

// Only translate to Hebrew when Hebrew is the active language. Without this the
// tweak replaces strings unconditionally, so switching the device language away
// from Hebrew still shows Hebrew ("stuck on Hebrew").
static BOOL gHebrewActive = YES;

static void ADHRefreshLanguage(void) {
    NSString *lang = [[NSLocale preferredLanguages] firstObject] ?: @"";
    gHebrewActive = [lang hasPrefix:@"he"];
}

#pragma mark - Lookup

static NSString *ADHKeyForLine(NSString *line) {
    if (!gHebrewActive) return nil; // language gate: leave the original untouched
    NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;
    if (gTranslations[trimmed]) return trimmed;
    return gLowerToKey[trimmed.lowercaseString];
}

static NSString *ADHKeyFor(NSString *text) {
    if (![text isKindOfClass:[NSString class]]) return nil;
    NSUInteger len = text.length;
    if (len == 0 || len > 90) return nil; // cheap early exit for the hot path
    return ADHKeyForLine(text);
}

// Multi-line footers: translate line by line; add the credit under AppData's main footer.
static NSString *ADHTranslateMultiline(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length > 600 ||
        [text rangeOfString:@"\n"].location == NSNotFound) return nil;
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:lines.count + 2];
    BOOL changed = NO, isMainFooter = NO;
    for (NSString *line in lines) {
        NSString *key = ADHKeyForLine(line);
        if (key) {
            [out addObject:gTranslations[key]];
            changed = YES;
            if ([key isEqualToString:ADH_FOOTER_FIRST_LINE]) isMainFooter = YES;
        } else {
            [out addObject:line];
        }
    }
    if (!changed) return nil;
    (void)isMainFooter;
    return [out componentsJoinedByString:@"\n"];
}

static BOOL ADHControllerIsAppData(UIViewController *vc) {
    if (!vc) return NO;
    NSString *cls = NSStringFromClass([vc class]);
    NSNumber *cached = gClassContextCache[cls];
    if (cached) return cached.boolValue;
    NSString *path = [NSBundle bundleForClass:[vc class]].bundlePath ?: @"";
    BOOL match = [cls rangeOfString:@"appdata" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                 [path rangeOfString:@"appdata" options:NSCaseInsensitiveSearch].location != NSNotFound;
    gClassContextCache[cls] = @(match);
    return match;
}

static BOOL ADHViewInAppDataContext(UIView *view) {
    UIResponder *r = view;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]]) {
            UIViewController *vc = (UIViewController *)r;
            if (ADHControllerIsAppData(vc)) return YES;
            if ([vc isKindOfClass:[UINavigationController class]] &&
                ADHControllerIsAppData(((UINavigationController *)vc).topViewController)) return YES;
        }
        r = r.nextResponder;
    }
    return NO;
}

// Labels with a live counter, e.g. "URL Schemes (1)": translate the name, keep the count.
static NSString *ADHTranslateWithCount(NSString *text) {
    if (![text isKindOfClass:[NSString class]]) return nil;
    NSUInteger len = text.length;
    if (len < 5 || len > 60 || [text characterAtIndex:len - 1] != ')') return nil;
    NSRange open = [text rangeOfString:@" (" options:NSBackwardsSearch];
    if (open.location == NSNotFound) return nil;
    NSString *count = [text substringWithRange:NSMakeRange(open.location + 2, len - open.location - 3)];
    if (count.length == 0 ||
        [count rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location != NSNotFound) return nil;
    NSString *key = ADHKeyForLine([text substringToIndex:open.location]);
    if (!key) return nil;
    return [NSString stringWithFormat:@"%@ (%@)", gTranslations[key], count];
}

static NSString *ADHTranslationFor(NSString *text, UIView *view) {
    NSString *key = ADHKeyFor(text);
    if (!key) return ADHTranslateWithCount(text) ?: ADHTranslateMultiline(text);
    if (gIsPreferences && [gGenericKeys containsObject:key]) {
        if (!view || !view.window || !ADHViewInAppDataContext(view)) return nil;
    }
    return gTranslations[key];
}

static NSAttributedString *ADHTranslateAttributed(NSAttributedString *a, UIView *view) {
    if (![a isKindOfClass:[NSAttributedString class]] || a.length == 0) return nil;
    NSString *he = ADHTranslationFor(a.string, view);
    if (!he) return nil;
    NSMutableAttributedString *m = [[NSMutableAttributedString alloc] initWithAttributedString:a];
    [m replaceCharactersInRange:NSMakeRange(0, m.length) withString:he];
    return m;
}

// No-view translation for titles owned by a known AppData controller.
static NSString *ADHDirect(NSString *text) {
    NSString *key = ADHKeyFor(text);
    return key ? gTranslations[key] : nil;
}

#pragma mark - Hooks

%hook UILabel

- (void)setText:(NSString *)text {
    NSString *he = ADHTranslationFor(text, self);
    %orig(he ?: text);
}

- (void)setAttributedText:(NSAttributedString *)text {
    NSAttributedString *he = ADHTranslateAttributed(text, self);
    %orig(he ?: text);
}

- (void)didMoveToWindow {
    %orig;
    if (!gIsPreferences || !self.window) return;
    NSString *key = ADHKeyFor(self.text);
    if (!key || ![gGenericKeys containsObject:key]) return;
    if (!ADHViewInAppDataContext(self)) return;
    if (self.attributedText.length) {
        NSAttributedString *he = ADHTranslateAttributed(self.attributedText, self);
        if (he) self.attributedText = he;
    } else {
        self.text = gTranslations[key];
    }
}

%end

// Navigation-bar title and bar buttons ("Layout", "Default") on AppData screens.
static void ADHFixNavigationItem(UIViewController *vc) {
    if (!gIsPreferences || !ADHControllerIsAppData(vc)) return;
    UINavigationItem *item = vc.navigationItem;
    NSString *he = ADHDirect(item.title ?: vc.title);
    if (he) item.title = he;
    NSMutableArray<UIBarButtonItem *> *buttons = [NSMutableArray array];
    if (item.leftBarButtonItems) [buttons addObjectsFromArray:item.leftBarButtonItems];
    if (item.rightBarButtonItems) [buttons addObjectsFromArray:item.rightBarButtonItems];
    for (UIBarButtonItem *b in buttons) {
        NSString *bt = ADHDirect(b.title);
        if (bt) b.title = bt;
    }
}

static void ADHAddCreditRow(UIViewController *vc);

%hook UIViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    ADHFixNavigationItem(self);
    ADHAddCreditRow(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    ADHFixNavigationItem(self);
}

%end


#pragma mark - Credit row (Settings)

@interface PSSpecifier : NSObject
@property (nonatomic, retain) NSString *name;
@property (nonatomic) NSInteger cellType;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
@end

@interface PSListController : UIViewController
@end

// AppData's controller overrides -specifiers without calling super, so the row is
// inserted through the public PSListController API when the screen appears.
@interface PSListController (ADH)
- (NSArray *)specifiers;
- (void)insertContiguousSpecifiers:(NSArray *)specifiers atIndex:(NSInteger)index animated:(BOOL)animated;
@end

static void ADHAddCreditRow(UIViewController *vc) {
    if (!gIsPreferences || !ADHControllerIsAppData(vc)) return;
    Class listClass = NSClassFromString(@"PSListController");
    Class specClass = NSClassFromString(@"PSSpecifier");
    if (!listClass || !specClass || ![vc isKindOfClass:listClass]) return;
    PSListController *list = (PSListController *)vc;
    if (![list respondsToSelector:@selector(insertContiguousSpecifiers:atIndex:animated:)]) return;

    NSArray *specs = [list specifiers];
    if (![specs isKindOfClass:[NSArray class]]) return;
    NSUInteger insertAt = NSNotFound;
    BOOL isRoot = NO;
    for (NSUInteger i = 0; i < specs.count; i++) {
        PSSpecifier *s = specs[i];
        NSString *n = [s respondsToSelector:@selector(name)] ? s.name : nil;
        if (![n isKindOfClass:[NSString class]]) continue;
        if ([n isEqualToString:ADH_CREDIT_ROW]) return; // already there
        if ([n isEqualToString:@"Modified By"] || [n isEqualToString:@"Features & Guide"]) isRoot = YES;
        if ([n isEqualToString:@"Open Source"] && insertAt == NSNotFound) insertAt = i;
    }
    if (!isRoot) return;

    PSSpecifier *group = [specClass groupSpecifierWithName:ADH_CREDIT_GROUP];
    PSSpecifier *row = [specClass preferenceSpecifierNamed:ADH_CREDIT_ROW target:vc set:NULL get:NULL detail:Nil cell:4 edit:Nil];
    if (!group || !row) return;
    if (insertAt == NSNotFound) insertAt = specs.count;
    [list insertContiguousSpecifiers:@[group, row] atIndex:(NSInteger)insertAt animated:NO];
}

#pragma mark - Init

%ctor {
    @autoreleasepool {
        gIsPreferences = [[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.Preferences"];
        gClassContextCache = [NSMutableDictionary dictionary];

        // Respect the active language; re-check if it changes in-process.
        ADHRefreshLanguage();
        [[NSNotificationCenter defaultCenter] addObserverForName:NSCurrentLocaleDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *n){ ADHRefreshLanguage(); }];

        gTranslations = @{
            // Original dictionary
            @"Swipe Up": @"החלקה למעלה",
            @"Swipe Down": @"החלקה למטה",
            @"Icon Long Press": @"לחיצה ארוכה על האייקון",
            @"Menu 3D Touch": @"תפריט 3D Touch",
            @"Remove Separator": @"הסתרת מפרידים",
            @"Hide Separators": @"הסתרת מפרידים",
            @"Auto Clear": @"ניקוי מטמון אוטומטי",
            @"Running Indicator": @"מחוון אפליקציה פועלת",
            @"Indicator Color": @"צבע המחוון",
            @"Layout": @"פריסה",
            @"Hidden Apps": @"אפליקציות מוסתרות",
            @"Open Path In": @"פתיחת נתיב באמצעות",
            @"Appearance": @"מראה תצוגה",
            @"Theme Style": @"מראה תצוגה",
            @"Light": @"בהיר",
            @"Dark": @"כהה",
            @"Automatic": @"אוטומטי",
            @"Themes": @"ערכות נושא",
            @"Clear Cache": @"ניקוי מטמון",
            @"Clear Caches": @"ניקוי מטמון",
            @"Clear Data": @"מחיקת נתונים",
            @"Reset Data": @"איפוס נתונים",
            @"Reset Perms": @"איפוס הרשאות",
            @"Reset Permissions": @"איפוס הרשאות",
            @"Downgrade": @"שנמוך",
            @"Downgrade App": @"שנמוך גרסה",
            @"Uninstall": @"הסרת התקנה",
            @"Delete app": @"מחיקת אפליקציה",
            @"Block Launch": @"חסימת הפעלה",
            @"Block Open": @"חסימת פתיחה",
            @"Block Notif": @"חסימת התראות",
            @"Block Notifs": @"חסימת התראות",
            @"Mute Notif": @"השתקת התראות",
            @"Mute App": @"השתקת אפליקציה",
            @"Keep Awake": @"השארת מסך דולק",
            @"App Lock": @"נעילת אפליקציה",
            @"Startup Brightness": @"בהירות בהפעלה",
            @"Open in Filza": @"פתח ב-Filza",
            @"Copy Path": @"העתק נתיב",
            @"Copy Identifier": @"העתק מזהה (Bundle ID)",
            @"Bundle Data": @"נתוני חבילה",
            @"App Groups": @"קבוצות אפליקציה",
            @"Advanced": @"מתקדם",
            @"More Info": @"מידע נוסף",
            @"Respring": @"ריספרינג",
            @"Shut Down": @"כיבוי",
            @"Userspace Reboot": @"אתחול מרחב משתמש",

            // Added from screenshots
            @"3D Touch Menu": @"תפריט 3D Touch",
            @"Manage app data on the Home Screen.": @"ניהול נתוני אפליקציות ממסך הבית.",
            @"Settings": @"הגדרות",
            @"Import": @"ייבוא",
            @"None": @"ללא",
            @"语言 / Language": @"שפה / Language",
            @"Features & Guide": @"תכונות ומדריך",
            @"查看已开启屏蔽自动更新的应用": @"אפליקציות עם חסימת עדכונים",
            @"BG Apps": @"אפליקציות ברקע",
            @"Redirects": @"הפניות",
            @"Guide": @"מדריך",
            @"Developer": @"מפתח",
            @"Source Code": @"קוד מקור",
            @"Modified By": @"שונה על ידי",
            @"Open Source": @"קוד פתוח",
            @"Default": @"ברירת מחדל",
            @"Main Buttons (Max 6)": @"כפתורים ראשיים (עד 6)",
            @"More List": @"רשימה נוספת",
            @"禁音应用通知": @"השתקת התראות אפליקציה",
            @"No Uninstall": @"מניעת הסרה",
            @"Block App Update": @"חסימת עדכוני אפליקציה",
            @"Badge": @"תג",
            @"Actions": @"פעולות",
            @"Delete": @"מחיקה",
            @"System": @"מערכת",
            @"Containers": @"תיקיות",
            @"Bundle": @"חבילה",
            @"Data": @"נתונים",

            // Added from screenshots (round 2): action dialogs + Advanced / More Info sheets
            @"Select downgrade method.": @"בחר שיטת שנמוך גרסה.",
            @"Server": @"שרת",
            @"Custom ID": @"מזהה מותאם אישית",
            @"Cancel": @"ביטול",
            @"彻底卸载应用": @"מחיקת האפליקציה לצמיתות",
            @"Deletes app and all data. Cannot be undone.": @"מוחק את האפליקציה ואת כל הנתונים. לא ניתן לשחזר.",
            @"Clear App Data": @"מחיקת נתוני אפליקציה",
            @"Deletes Library and Documents in sandbox, keeping App Groups.": @"מוחק את Library ו-Documents בארגז החול ושומר על App Groups.",
            @"Clear": @"ניקוי",
            @"Edit or clear badge count.": @"ערוך או נקה את מספר התג.",
            @"Apply": @"החלה",
            @"Reset App Perms": @"איפוס הרשאות אפליקציה",
            @"Revokes all privacy permissions (Camera, Photos, etc.).": @"מבטל את כל הרשאות הפרטיות (מצלמה, תמונות וכו׳).",
            @"Reset": @"איפוס",
            @"Rename": @"שינוי שם",
            @"Enter new name for the icon.": @"הזן שם חדש לסמל.",
            @"Build": @"מספר בנייה",
            @"Min OS": @"גרסת iOS מינימלית",
            @"Encrypted": @"מוצפן",
            @"URL Schemes": @"סכמות URL",
            @"Queries Schemes": @"סכמות שאילתה",
            @"Activity Types": @"סוגי פעילות",
            @"Background Modes": @"מצבי רקע",
            @"Entitlements": @"הרשאות מערכת",
            @"Allowed": @"מותר",
            @"Off": @"כבוי",
            @"iOS Settings": @"הגדרות iOS",
            @"Tweak Injection": @"הזרקת טוויקים",
            @"URL Redirects": @"הפניות URL",
            @"Backgrounding": @"ריצה ברקע",

            // Footer lines
            ADH_FOOTER_FIRST_LINE: @"החלקה למעלה/למטה או 3D Touch לפתיחה.",
            @"Auto-clear applies to all.": @"ניקוי אוטומטי חל על כל האפליקציות.",
            @"Hidden apps need respring.": @"הסתרת אפליקציות דורשת ריספרינג.",
            @"Import zip themes named by Bundle ID.": @"ייבוא ערכות נושא כקובץ zip בשם ה-Bundle ID.",
            @"Running indicator adds a dot.": @"מחוון אפליקציה פועלת מוסיף נקודה.",
        };

        NSMutableDictionary *lower = [NSMutableDictionary dictionaryWithCapacity:gTranslations.count];
        for (NSString *k in gTranslations) lower[k.lowercaseString] = k;
        gLowerToKey = lower;

        // Words that also appear on other Settings pages: translated only inside AppData's screens.
        gGenericKeys = [NSSet setWithArray:@[
            @"Layout", @"Appearance", @"Theme Style", @"Light", @"Dark", @"Automatic",
            @"Themes", @"Advanced", @"More Info", @"Shut Down", @"Hidden Apps",
            @"Uninstall", @"Downgrade", @"Settings", @"Import", @"None", @"Guide",
            @"Developer", @"Source Code", @"Open Source", @"Default", @"Badge",
            @"Actions", @"Delete", @"System", @"Containers", @"Bundle", @"Data",
            @"Redirects", @"Cancel", @"Clear", @"Apply", @"Reset", @"Rename", @"Server",
            @"Build", @"Encrypted", @"Allowed", @"Off",
        ]];

        %init;
    }
}
