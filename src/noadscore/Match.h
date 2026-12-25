/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#pragma once
#include <stdbool.h>
bool na_ad_class(const char *className);                       // has the whole word "Ad", "Ads" or "Advert..."
bool na_types_match(const char *want, const char *const *have, int count);   // see NAHook in Core.h
