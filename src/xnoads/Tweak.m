/*
 * xnoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// XNoAds - removes the ads in X (Twitter).
// by Omri Guez
// Names of X components based on NeoFreeBird and BHTwitter.
#import <UIKit/UIKit.h>
#import "../noadscore/Core.h"
#import "../noadscore/Guard.h"

static id Unwrap(id item) {
    static Class wrapper;
    if (!wrapper) wrapper = NSClassFromString(@"TFNDataViewItem");
    return wrapper && [item isKindOfClass:wrapper] ? (NAGet(item, @"item") ?: item) : item;
}

// First word of a stored property, without treating it as an object.
static void *Word(id obj, const char *name) {
    Ivar v = class_getInstanceVariable(object_getClass(obj), name);
    return v ? *(void **)((char *)(__bridge void *)obj + ivar_getOffset(v)) : NULL;
}

static BOOL IsAd(id item) {
    if (NAAsk(item, @"isPromoted")) return YES;
    NSString *name = NSStringFromClass([item class]);
    if ([name containsString:@"GoogleNativeAd"]) return YES;
    if ([name containsString:@"StatusItemViewModel"]) {
        void *status = Word(item, "status");
        return status && NAAsk((__bridge id)status, @"isPromoted");
    }
    if ([name containsString:@"TrendViewModel"] || [name containsString:@"EventSummaryViewModel"]) {
        NSDictionary *scribe = NAGet(item, @"scribeItem");
        return ([scribe isKindOfClass:NSDictionary.class] && scribe[@"promoted_id"]) || Word(item, "promotedContent");
    }
    return NO;
}

static NSArray *CleanSection(NSArray *items) {
    NSMutableIndexSet *ads = [NSMutableIndexSet indexSet];
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:items.count];
    [items enumerateObjectsUsingBlock:^(id obj, NSUInteger i, __unused BOOL *stop) {
        id item = Unwrap(obj);
        [names addObject:NSStringFromClass([item class])];
        BOOL ad = IsAd(item);
        if (ad) [ads addIndex:i];
        NALog([NSString stringWithFormat:@"%@ %@", ad ? @"removed" : @"item", names.lastObject]);
    }];
    if (!ads.count) return items;
    // A header and a footer around ads only go too.
    for (NSUInteger i = 0; i < items.count; i++) {
        if (![names[i] hasSuffix:@"ModuleHeaderViewModel"]) continue;
        NSUInteger end = i + 1;
        while (end < items.count && ![names[end] hasSuffix:@"ModuleHeaderViewModel"] && ![names[end] hasSuffix:@"ModuleFooterViewModel"]) end++;
        if (end == i + 1 || ![ads containsIndexesInRange:NSMakeRange(i + 1, end - i - 1)]) continue;
        [ads addIndex:i];
        if (end < items.count && [names[end] hasSuffix:@"ModuleFooterViewModel"]) [ads addIndex:end];
    }
    NSMutableArray *kept = [items mutableCopy];
    [kept removeObjectsAtIndexes:ads];
    return kept;
}

static NSArray *Clean(NSArray *sections) {
    if (![sections isKindOfClass:NSArray.class]) return sections;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:sections.count];
    BOOL changed = NO;
    for (id section in sections) {
        id clean = [section isKindOfClass:NSArray.class] ? CleanSection(section) : section;
        if (clean != section) changed = YES;
        if (clean == section || [clean count]) [out addObject:clean];
    }
    return changed ? out : sections;                 // without ads the list stays untouched
}

// The full-screen video feed takes its list from the server's answer.
static id CleanJSON(id node, BOOL *changed) {
    if ([node isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:[node count]];
        for (id value in node) {
            id entry = [value isKindOfClass:NSDictionary.class] ? value[@"entry_id"] ?: value[@"entryId"] : nil;
            if ([entry isKindOfClass:NSString.class] && [entry hasPrefix:@"promoted-"]) *changed = YES;
            else [out addObject:CleanJSON(value, changed)];
        }
        return out;
    }
    if ([node isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionaryWithCapacity:[node count]];
        for (id key in node) out[key] = CleanJSON(node[key], changed);
        return out;
    }
    return node;
}

static NSData *CleanAnswer(NSURLRequest *request, NSData *data) {
    if (![request isKindOfClass:NSURLRequest.class] || ![data isKindOfClass:NSData.class] || !data.length) return data;
    NSString *path = request.URL.path;
    if (![path containsString:@"/graphql/"] || ![path.lastPathComponent containsString:@"Immersive"]) return data;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    BOOL changed = NO;
    id clean = json ? CleanJSON(json, &changed) : nil;
    if (!changed) return data;
    NALog(@"removed from video feed");
    return [NSJSONSerialization dataWithJSONObject:clean options:0 error:nil] ?: data;
}

// Older versions of X, the ones that iOS 14 to 16 can still run, do not hand their lists over in one piece.
// There an ad row is hidden and gets no height.
static BOOL IsAdAt(id me, id item, NSIndexPath *path) {
    SEL sel = NSSelectorFromString(@"itemAtIndexPath:");
    if (path && [me respondsToSelector:sel]) item = ((id (*)(id, SEL, id))[me methodForSelector:sel])(me, sel, path) ?: item;
    return item && IsAd(Unwrap(item));
}

static void InstallRows(NSString *list) {
    NAHook(list, @"tableViewCellForItem:atIndexPath:", "@@@", ^id(IMP orig, SEL sel) {
        return ^id(id me, id item, NSIndexPath *path) {
            static const void *kHidden = &kHidden;
            UIView *cell = ((id (*)(id, SEL, id, id))orig)(me, sel, item, path);
            if (![cell isKindOfClass:UIView.class]) return cell;
            BOOL ad = IsAdAt(me, item, path);
            // Rows are reused for real posts, so show again what was hidden here.
            if (ad) cell.hidden = YES;
            else if (objc_getAssociatedObject(cell, kHidden)) cell.hidden = NO;
            objc_setAssociatedObject(cell, kHidden, ad ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (ad) NALog(@"hidden row");
            return cell;
        };
    });
    NAHook(list, @"tableView:heightForRowAtIndexPath:", "d@@", ^id(IMP orig, SEL sel) {
        return ^double(id me, id table, NSIndexPath *path) {
            return IsAdAt(me, nil, path) ? 0 : ((double (*)(id, SEL, id, id))orig)(me, sel, table, path);
        };
    });
}

void NAInstall(int level) {
    NSString *list = @"TFNItemsDataViewController";
    BOOL set = NAHook(list, @"setSections:restoreScrollPosition:", "v@B", ^id(IMP orig, SEL sel) {
        return ^(id me, NSArray *sections, BOOL restore) {
            ((void (*)(id, SEL, id, BOOL))orig)(me, sel, Clean(sections), restore);
        };
    });
    BOOL update = NAHook(list, @"updateSections:reconfigureItemIdentifiers:withRowAnimation:completion:", "v@@q@", ^id(IMP orig, SEL sel) {
        return ^(id me, NSArray *sections, id identifiers, long long animation, id completion) {
            ((void (*)(id, SEL, id, id, long long, id))orig)(me, sel, Clean(sections), identifiers, animation, completion);
        };
    });
    if (!set || !update) InstallRows(list);
    if (level != NA_FULL) return;
    NABool(@"TFNTwitterAPICommandContext", @"allowPromotedContent", NO);
    NABool(@"TFNTwitterAccount", @"isVideoDynamicAdEnabled", NO);
    NAHook(@"TNLResponseInfo", @"initWithFinalURLRequest:URLResponse:source:data:temporarySavedFile:", "@@@q@@", ^id(IMP orig, SEL sel) {
        // Plain pointers, so that the ownership rules of init methods stay with the original.
        return ^void *(void *me, void *request, void *response, long long source, void *data, void *file) {
            __attribute__((objc_precise_lifetime)) NSData *clean = CleanAnswer((__bridge NSURLRequest *)request, (__bridge NSData *)data);
            return ((void *(*)(void *, SEL, void *, void *, long long, void *, void *))orig)(me, sel, request, response, source, (__bridge void *)clean, file);
        };
    });
}
