/*
 * outlooknoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "Guard.h"
void ona_guard_launch(ona_guard *g) {
    if (g->level < ONA_FULL || g->level > ONA_OFF) g->level = ONA_OFF;
    if (g->pending && ++g->strikes >= 2) {
        g->strikes = 0;
        if (g->level < ONA_OFF) g->level++;
    }
    g->pending = 1;
}
void ona_guard_ok(ona_guard *g) { g->strikes = g->pending = 0; }
