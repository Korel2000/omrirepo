#pragma once
#include <stdbool.h>
bool yna_blocked(const char *host, const char *path);   // ad servers, and ad calls on Yahoo's own hosts
bool yna_ad_class(const char *className);     // class name has the whole word "Ad", "Ads" or "Advert..."
bool yna_ad_label(const unsigned short *text, unsigned long length);   // UTF-16: the text is exactly an ad label
