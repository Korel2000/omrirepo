/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "Match.h"
#include <ctype.h>
#include <string.h>

bool na_ad_class(const char *n) {
    if (!n) return false;
    for (const char *p = n; (p = strstr(p, "Ad")); p += 2) {
        const char *r = p + 2;
        if (!strncmp(r, "vert", 4)) return true;
        if (*r == 's') r++;
        if (!islower((unsigned char)*r)) return true;          // end of the word
    }
    return false;
}

bool na_types_match(const char *want, const char *const *have, int count) {
    if ((int)strlen(want) != count) return false;
    for (int i = 0; i < count; i++) {
        const char *h = have[i];
        while (*h && strchr("rnNoORVA", *h)) h++;              // const, in, out...
        const char *ok = want[i] == 'B' ? "Bc" : want[i] == 'q' ? "qQlL" : want[i] == '^' ? "^{*" : NULL;
        if (!*h || (ok ? !strchr(ok, *h) : *h != want[i])) return false;
    }
    return true;
}
