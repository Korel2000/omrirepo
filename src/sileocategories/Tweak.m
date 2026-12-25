/*
 * sileocategories — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// SileoCategories - shows the category names that Sileo does not know in the language of the device.
// by Omri Guez
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSDictionary<NSString *, NSArray<NSString *> *> *gNames;    // language: Ad Blockers, Localization

static NSString *Translate(NSBundle *bundle, NSString *key) {
    NSUInteger i = [@[@"Ad Blockers", @"Localization"] indexOfObject:key];
    if (i == NSNotFound) return nil;
    // Sileo has its own language setting: it then reads from that language's folder.
    NSString *folder = bundle.bundlePath.lastPathComponent;
    NSString *lang = [folder.pathExtension isEqualToString:@"lproj"] && ![folder isEqualToString:@"Base.lproj"]
        ? folder.stringByDeletingPathExtension : NSLocale.preferredLanguages.firstObject;
    lang = [lang stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    if ([lang hasPrefix:@"zh"])
        lang = [lang containsString:@"Hant"] || [lang containsString:@"TW"] || [lang containsString:@"HK"] ? @"zh-Hant" : @"zh-Hans";
    else lang = [lang componentsSeparatedByString:@"-"].firstObject;
    if ([lang isEqualToString:@"iw"]) lang = @"he";
    if ([lang isEqualToString:@"nb"]) lang = @"no";
    return lang ? gNames[lang][i] : nil;
}

__attribute__((constructor)) static void Init(void) {
    @autoreleasepool {
        gNames = @{
            @"he": @[@"חוסמי פרסומות", @"תרגומים"],
            @"ar": @[@"حاجبات الإعلانات", @"الترجمات"],
            @"ru": @[@"Блокировщики рекламы", @"Локализация"],
            @"uk": @[@"Блокувальники реклами", @"Локалізація"],
            @"de": @[@"Werbeblocker", @"Übersetzungen"],
            @"fr": @[@"Bloqueurs de publicité", @"Traductions"],
            @"es": @[@"Bloqueadores de anuncios", @"Traducciones"],
            @"pt": @[@"Bloqueadores de anúncios", @"Traduções"],
            @"it": @[@"Blocco pubblicità", @"Traduzioni"],
            @"nl": @[@"Advertentieblokkers", @"Vertalingen"],
            @"pl": @[@"Blokowanie reklam", @"Tłumaczenia"],
            @"tr": @[@"Reklam engelleyiciler", @"Çeviriler"],
            @"sv": @[@"Annonsblockerare", @"Översättningar"],
            @"da": @[@"Annonceblokkere", @"Oversættelser"],
            @"no": @[@"Annonseblokkere", @"Oversettelser"],
            @"ja": @[@"広告ブロック", @"翻訳"],
            @"ko": @[@"광고 차단", @"번역"],
            @"zh-Hans": @[@"广告拦截", @"本地化"],
            @"zh-Hant": @[@"廣告攔截", @"本地化"],
        };
        SEL sel = @selector(localizedStringForKey:value:table:);
        Method m = class_getInstanceMethod(NSBundle.class, sel);
        if (!m) return;
        NSString *(*orig)(id, SEL, NSString *, NSString *, NSString *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^NSString *(NSBundle *me, NSString *key, NSString *value, NSString *table) {
            NSString *s = orig(me, sel, key, value, table);
            // Only names that Sileo itself left untranslated.
            if (key && [table isEqualToString:@"Categories"] && [s isEqualToString:key]) return Translate(me, key) ?: s;
            return s;
        }));
    }
}
