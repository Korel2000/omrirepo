#include "Match.h"
#include <string.h>

static const struct { const char *text; int prefix; } kParts[] = {
    { "security alert: update your iphone", 0 },   // must stay first: NMU_TITLE
    { "we've seen hackers exploiting a security issue", 1 },
    { "what you need to do", 0 },
    { "open your iphone settings", 0 },
    { "go to general, then software update", 0 },
    { "tap update now to install the latest version", 0 },
    { "update your iphone", 0 },
};

unsigned nmu_classify(const uint16_t *s, size_t len) {
    if (!s || len < 18 || len > NMU_MAX_LEN) return 0;
    char b[NMU_MAX_LEN + 1];
    size_t n = 0;
    for (size_t i = 0; i < len; i++) {
        uint16_t c = s[i];
        // invisible direction marks, joiners, BOM
        if ((c >= 0x200B && c <= 0x200F) || (c >= 0x202A && c <= 0x202E) ||
            c == 0x2060 || (c >= 0x2066 && c <= 0x2069) || c == 0xFEFF) continue;
        if (c == 0x2018 || c == 0x2019) c = '\'';
        if (c == 0xA0 || c == 0x202F || c == '\n' || c == '\r' || c == '\t') c = ' ';
        if (c >= 0x80 || c == 0) c = 1;            // cannot match anything
        if (c >= 'A' && c <= 'Z') c += 32;
        if (c == ' ' && (n == 0 || b[n - 1] == ' ')) continue;
        b[n++] = (char)c;
    }
    if (n && b[n - 1] == ' ') n--;
    b[n] = 0;
    for (char *p = b; (p = strstr(p, "ipad")); ) {      // the iPad wording, as "iphone"
        if (n + 2 > NMU_MAX_LEN) break;
        memmove(p + 6, p + 4, n - (size_t)(p - b) - 4 + 1);
        memcpy(p, "iphone", 6);
        n += 2; p += 6;
    }
    for (size_t i = 0; i < sizeof kParts / sizeof *kParts; i++) {
        size_t l = strlen(kParts[i].text);
        if ((kParts[i].prefix ? n >= l : n == l) && !memcmp(b, kParts[i].text, l))
            return 1u << i;
    }
    return 0;
}

int nmu_is_prompt(unsigned mask) {
    return (mask & NMU_TITLE) && __builtin_popcount(mask & ~NMU_TITLE) >= 2;
}

int nmu_allow_close(double now) {
    static double t[3] = { -1e9, -1e9, -1e9 };
    static unsigned i;
    if (now - t[i % 3] < 60) return 0;                  // the oldest of the last three
    t[i++ % 3] = now;
    return 1;
}
