#pragma once
#include <stdbool.h>
bool yna_blocked(const char *host, const char *path);   // ad servers, and ad calls on Yahoo's own hosts
bool yna_ad_class(const char *className);     // class name has the whole word "Ad", "Ads" or "Advert..."
