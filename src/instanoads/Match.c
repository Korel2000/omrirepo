#include "Match.h"
#include <ctype.h>
#include <string.h>

bool ina_ad_class(const char *n) {
    if (!n) return false;
    for (const char *p = n; (p = strstr(p, "Ad")); p += 2) {
        const char *r = p + 2;
        if (!strncmp(r, "vert", 4)) return true;
        if (*r == 's') r++;
        if (!islower((unsigned char)*r)) return true;   // end of the word
    }
    return false;
}
