/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "Guard.h"
void na_guard_launch(na_guard *g) {
    if (g->level < NA_FULL || g->level > NA_OFF) g->level = NA_OFF;
    if (g->pending && ++g->strikes >= 2) {
        g->strikes = 0;
        if (g->level < NA_OFF) g->level++;
    }
    g->pending = 1;
}
void na_guard_ok(na_guard *g) { g->strikes = g->pending = 0; }
