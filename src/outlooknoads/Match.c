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
    size_t len = strlen(n);
    for (size_t i = 0; i + 1 < len; i++) {
        if (n[i] != 'A' || n[i + 1] != 'd') continue;
        if (i && isupper((unsigned char)n[i - 1])) continue;
        const char *r = n + i + 2;
        if (!strncmp(r, "vert", 4)) return true;
        if (*r == 's') r++;
        if (!islower((unsigned char)*r)) return true;   // end of the word
    }
    return false;
}
