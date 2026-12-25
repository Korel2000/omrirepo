#pragma once
#include <stdbool.h>
bool ona_blocked_host(const char *host);      // ad / ad-attribution servers only
bool ona_ad_class(const char *className);     // class name has the whole word "Ad", "Ads" or "Advert..."
bool ona_ad_label(const unsigned short *text, unsigned long length);   // UTF-16: the text is exactly an ad label
