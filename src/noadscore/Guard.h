/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#pragma once
// Crash guard: after 2 failed launches in a row the tweak drops one feature level.
enum { NA_FULL = 0, NA_BASIC = 1, NA_OFF = 2 };
typedef struct { int level, strikes, pending; } na_guard;
void na_guard_launch(na_guard *g);     // at launch; save the state right after it
void na_guard_ok(na_guard *g);         // the app has survived its launch
