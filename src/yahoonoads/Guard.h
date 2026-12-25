#pragma once
// Crash guard: after 2 failed launches in a row the tweak drops one feature level.
enum { YNA_FULL = 0, YNA_NETWORK_ONLY = 1, YNA_OFF = 2 };
typedef struct { int level, strikes, pending; } yna_guard;
void yna_guard_launch(yna_guard *g);     // at launch; save the state right after it
void yna_guard_ok(yna_guard *g);         // the app has survived its launch
