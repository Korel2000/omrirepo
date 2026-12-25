#include "Guard.h"
void ina_guard_launch(ina_guard *g) {
    if (g->level < INA_FULL || g->level > INA_OFF) g->level = INA_OFF;
    if (g->pending && ++g->strikes >= 2) {
        g->strikes = 0;
        if (g->level < INA_OFF) g->level++;
    }
    g->pending = 1;
}
void ina_guard_ok(ina_guard *g) { g->strikes = g->pending = 0; }
