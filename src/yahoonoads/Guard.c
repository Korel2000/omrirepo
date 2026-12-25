#include "Guard.h"
void yna_guard_launch(yna_guard *g) {
    if (g->level < YNA_FULL || g->level > YNA_OFF) g->level = YNA_OFF;
    if (g->pending && ++g->strikes >= 2) {
        g->strikes = 0;
        if (g->level < YNA_OFF) g->level++;
    }
    g->pending = 1;
}
void yna_guard_ok(yna_guard *g) { g->strikes = g->pending = 0; }
