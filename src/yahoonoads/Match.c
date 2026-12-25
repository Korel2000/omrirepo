/*
 * yahoonoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "Match.h"
#include <ctype.h>
#include <string.h>
#include <strings.h>

// Exact host or any subdomain. Mail, sign-in and sync hosts must never be listed here.
// Left out on purpose: bats.video.yahoo.com (AdGuard exempts it for the Yahoo Mail app).
static const char *const kDomains[] = {
    "gemini.yahoo.com", "ads.yahoo.com", "adserver.yahoo.com", "yap.yahoo.com", "adss.yahoo.com",
    "adx.yahoo.com", "ybp.yahoo.com", "pubgw.yahoo.com", "ssp.yahoo.com", "ads.auctions.yahoo.com",
    "beap-bc.yahoo.com", "pclick.yahoo.com", "gpt.mail.yahoo.net",                  // Yahoo
    "taboola.com", "debutfiddle.com", "advertising.com", "adnxs.com",               // partners
    "doubleclick.net", "googlesyndication.com", "googleadservices.com",             // Google ads
};
static const char *const kPaths[] = { "/gemini_api/", "/NativeAdService" };         // on *.yahoo.com

static bool under(const char *host, size_t h, const char *domain) {
    size_t d = strlen(domain);
    return h >= d && !strncasecmp(host + h - d, domain, d) && (h == d || host[h - d - 1] == '.');
}

bool yna_blocked(const char *host, const char *path) {
    if (!host) return false;
    size_t h = strlen(host);
    if (h && host[h - 1] == '.') h--;
    for (size_t i = 0; i < sizeof kDomains / sizeof *kDomains; i++)
        if (under(host, h, kDomains[i])) return true;
    if (path && under(host, h, "yahoo.com"))
        for (size_t i = 0; i < sizeof kPaths / sizeof *kPaths; i++)
            if (strstr(path, kPaths[i])) return true;
    return false;
}

bool yna_ad_class(const char *n) {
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

bool yna_ad_label(const unsigned short *t, unsigned long n) {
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
