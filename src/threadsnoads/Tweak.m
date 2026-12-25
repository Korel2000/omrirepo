/*
 * threadsnoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// ThreadsNoAds - removes the ads in Threads.
// by Omri Guez
// Names of Threads components based on ThreadsPulse.
#import <string.h>
#import "../noadscore/Core.h"
#import "../noadscore/Guard.h"
#import "../noadscore/Match.h"

void NAInstall(int level) {
    // The ads that arrive, and putting them into the feed or between replies. Threads changes the
    // names of these classes, so look for them by what they do.
    NSArray *steps = @[
        @"processSponsoredItems:projectedItems:analyticsModule:",
        @"receivedSponsoredItems:intentAwareData:",
        @"adPlatformDidDeliverSponsoredItem:atAdRequestIndex:",
        @"adInsertionHandler:shouldTryToInsertSponsoredItem:atInsertionIndex:focusedIndex:insertionContext:",
        @"adInsertionHandler:shouldTryToInsertSponsoredItem:atInsertionIndex:focusedIndex:validationResultString:insertionContext:",
    ];
    NSArray *names = NAAppClasses(^BOOL(const char *n) { return strstr(n, "BCN") && na_ad_class(n); });
    NALog([NSString stringWithFormat:@"%lu ad classes", (unsigned long)names.count]);
    for (NSString *name in names) {
        Class cls = NSClassFromString(name);
        for (NSString *step in steps)
            if (cls && class_getInstanceMethod(cls, NSSelectorFromString(step))) NADrop(name, step);
    }
    NADrop(@"IGAdInsertionHandler", @"deliverSponsoredItemsWithPosts:deliveryContext:containerModule:surfaceExtraLoggingDicts:extraLoggingDict:requestMetadata:adRequestExtraInfo:acpContext:");
    if (level != NA_FULL) return;
    // Asking the server for ads.
    for (NSString *name in names) {
        Class cls = NSClassFromString(name);
        for (NSString *step in @[@"startNewAdDeliveryWithSurfaceDelegate:sessionId:analyticsModule:",
                                 @"fetchSponsoredItemsForHostUnitItemId:hostPosition:adRequestType:"])
            if (cls && class_getInstanceMethod(cls, NSSelectorFromString(step))) NADrop(name, step);
    }
    NADrop(@"IGAdFetcherManager", @"adFetcher:didReturnAdsResponse:paginationInfo:requestMetadata:isFromCache:adRequestExtraInfo:");
}
