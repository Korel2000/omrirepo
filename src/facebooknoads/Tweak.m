/*
 * facebooknoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// FacebookNoAds - removes the ads in Facebook.
// by Omri Guez
// Names of Facebook components based on Facebook Plus and facebook-no-ads.
#import "../noadscore/Core.h"
#import "../noadscore/Guard.h"

static BOOL IsAd(id model) {
    NSString *category = NAGet(model, @"category");
    if ([category isKindOfClass:NSString.class] && [category isEqualToString:@"SPONSORED"]) return YES;
    return NAGet(model, @"sponsoredData") != nil;
}

// Every feed item is built here; an ad is not built at all, so no gap is left.
static void HookBuilder(NSString *className, NSString *selector) {
    NAHook(className, selector, "@^", ^id(IMP orig, SEL sel) {
        // Plain pointers: these methods hand over an owned object, and a dropped one has to be released.
        return ^void *(void *me, void *tree) {
            void *model = ((void *(*)(void *, SEL, void *))orig)(me, sel, tree);
            if (!model) return NULL;
            BOOL ad;
            @autoreleasepool {
                ad = IsAd((__bridge id)model);
                if (ad) NALog([@"removed " stringByAppendingString:NSStringFromClass([(__bridge id)model class])]);
            }
            if (!ad) return model;
            CFRelease(model);
            return NULL;
        };
    });
}

void NAInstall(int level) {
    HookBuilder(@"FBMemModelObject", @"initWithFBPandoTree:");
    HookBuilder(@"FBMemModelObject", @"initWithFBTree:");
    // Older versions, the ones that iOS 14 to 16 can still run, build feed items in these classes themselves.
    for (NSString *name in @[@"FBMemNewsFeedEdge", @"FBMemFeedStory"]) {
        HookBuilder(name, @"initWithFBTree:");
        HookBuilder(name, @"initWithFBPandoTree:");
    }
    if (level != NA_FULL) return;
    HookBuilder(@"FBMemModelObjectFactory", @"newFromFBPandoTree:");
    HookBuilder(@"FBMemModelObjectFactory", @"newFromGSPandoTree:");
    // Video: Watch, and breaks inside a video.
    NAHook(@"FBVideoFeedAdsPool", @"insertedItems", "@", ^id(__unused IMP orig, __unused SEL sel) {
        return ^NSArray *(__unused id me) { return @[]; };
    });
    NABool(@"FBInstreamAdController", @"disableInstreamAd", YES);
    NABool(@"FBInstreamAdController", @"shouldShowAdPod", NO);
    // Stories: ads are never asked for.
    NADrop(@"FBSnacksAdsPaginatingFetcher", @"startFetch:organicConsumption:");
    NADrop(@"FBSnacksAdsPaginatingFetcher", @"fetchAdsForStoryWithRequestPayload:");
    NADrop(@"FBSnacksAdsPaginatingFetcher", @"fetchAdsForStoryWithRequestPayloadAsync:");
}
