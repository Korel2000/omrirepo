#pragma once
// Crash guard: after 2 failed launches in a row the tweak drops one feature level.
enum { INA_FULL = 0, INA_LISTS_ONLY = 1, INA_OFF = 2 };
typedef struct { int level, strikes, pending; } ina_guard;
void ina_guard_launch(ina_guard *g);     // at launch; save the state right after it
void ina_guard_ok(ina_guard *g);         // the app has survived its launch
