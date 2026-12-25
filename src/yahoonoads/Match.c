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
