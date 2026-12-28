/*
 * nometaupdatealert — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include <stddef.h>
#include <stdint.h>
// Longest string worth examining (the prompt's body text is ~150 characters).
#define NMU_MAX_LEN 240
#define NMU_MIN_LEN 6
// Bits for the pieces of the prompt that this whole string can be, or 0.
uint64_t nmu_classify(const uint16_t *s, size_t len);
// English: the exact title plus at least two other exact pieces.
// Any known language: a title, a "Settings" step and a "General > Software Update" step,
// each as a string of its own. News stories and posts that quote the prompt are one long string.
int nmu_is_prompt(uint64_t mask);
// Fingerprint of a short line, for screens the user chose to block. 0 for anything unsuitable:
// too short, too long, or with digits (times and counters change).
uint64_t nmu_hash(const uint16_t *s, size_t len);
// NO once the prompt was already closed 3 times in the last minute.
// Channels are independent: 0 the update alert, 1 screens the user blocked.
int nmu_allow_close(int channel, double now);
// Forget earlier closes (used by the built-in test).
void nmu_reset_closes(void);
