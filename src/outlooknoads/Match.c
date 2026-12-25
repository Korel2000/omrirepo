/*
 * outlooknoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "Match.h"
#include <ctype.h>
#include <string.h>
#include <strings.h>

// Exact host or any subdomain. Mail, sign-in and sync hosts must never be listed here.
static const char *const kDomains[] = {
    "adnxs.com", "adnxs-simple.com",                // Microsoft Monetize (Xandr / AppNexus)
    "adsdk.bing.net", "mobileads.microsoft.com", "outlookads.live.com",
    "doubleclick.net", "googlesyndication.com",
    "skan.singular.net",                            // ad attribution
};

bool ona_blocked_host(const char *host) {
    if (!host) return false;
    size_t h = strlen(host);
    if (h && host[h - 1] == '.') h--;
    for (size_t i = 0; i < sizeof kDomains / sizeof *kDomains; i++) {
        size_t d = strlen(kDomains[i]);
        if (h < d || strncasecmp(host + h - d, kDomains[i], d)) continue;
        if (h == d || host[h - d - 1] == '.') return true;
    }
    return false;
}

bool ona_ad_class(const char *n) {
    if (!n) return false;
    for (const char *p = n; (p = strstr(p, "Ad")); p += 2) {
        const char *r = p + 2;
        if (!strncmp(r, "vert", 4)) return true;
        if (*r == 's') r++;
        if (!islower((unsigned char)*r)) return true;   // end of the word
    }
    return false;
}

static bool skip(unsigned short c) {        // spaces, separators and direction marks around the label
    return c <= ' ' || c == 0xA0 || c == 0xB7 || c == 0x2022 || c == '|' || c == '.' || c == ':' ||
           (c >= 0x200B && c <= 0x200F) || (c >= 0x202A && c <= 0x202E) || (c >= 0x2066 && c <= 0x2069);
}

bool ona_ad_label(const unsigned short *t, unsigned long n) {
    static const unsigned short *const kLabels[] = {
        u"\u05DE\u05D5\u05D3\u05E2\u05D4",             // Hebrew: moda'a
        u"\u05DE\u05DE\u05D5\u05DE\u05DF",             // Hebrew: memuman
        u"\u05E4\u05E8\u05E1\u05D5\u05DE\u05EA",       // Hebrew: pirsomet
        u"ad", u"ads", u"sponsored", u"advertisement",
    };
    if (!t || n > 40) return false;
    while (n && skip(t[0])) { t++; n--; }
    while (n && skip(t[n - 1])) n--;
    if (!n) return false;
    for (unsigned long i = 0; i < sizeof kLabels / sizeof *kLabels; i++) {
        const unsigned short *k = kLabels[i];
        unsigned long j = 0;
        while (j < n && k[j] && k[j] == (t[j] >= 'A' && t[j] <= 'Z' ? t[j] + 32 : t[j])) j++;
        if (j == n && !k[j]) return true;
    }
    return false;
}
