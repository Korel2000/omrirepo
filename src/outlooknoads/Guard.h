#pragma once
// Crash guard: after 2 failed launches in a row the tweak drops one feature level.
enum { ONA_FULL = 0, ONA_NETWORK_ONLY = 1, ONA_OFF = 2 };
typedef struct { int level, strikes, pending; } ona_guard;
void ona_guard_launch(ona_guard *g);     // at launch; save the state right after it
void ona_guard_ok(ona_guard *g);         // the app has survived its launch
