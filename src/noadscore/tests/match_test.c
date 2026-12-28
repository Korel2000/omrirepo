/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Match.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    assert(na_ad_class("_TtC15IGBCNAdsManager15IGBCNAdsManager") && na_ad_class("FBInstreamAdController") && na_ad_class("XAd"));
    assert(!na_ad_class("FBAddFriend") && !na_ad_class("Address") && !na_ad_class("IGListAdapter") && !na_ad_class(NULL));
    const char *a[] = {"v", "@\"NSArray\"", "B"}, *b[] = {"@", "^v"}, *c[] = {"v", "@", "Q", "r^v"}, *d[] = {"@", "{shared_ptr=^v}"}, *e[] = {"v", ""};
    assert(na_types_match("v@B", a, 3) && na_types_match("@^", b, 2) && na_types_match("v@q^", c, 4) && na_types_match("@^", d, 2));
    assert(!na_types_match("v@", a, 3) && !na_types_match("v@q", a, 3) && !na_types_match("v@", b, 2) && !na_types_match("v@", e, 2));
    const char *h[] = {"d", "@", "@"};
    assert(na_types_match("d@@", h, 3) && !na_types_match("q@@", h, 3) && !na_types_match("d@@", (const char *[]){"f", "@", "@"}, 3));
    puts("match ok");
}
