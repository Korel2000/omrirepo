#include <stddef.h>
#include <stdint.h>
// Longest string worth examining (the prompt's body text is ~150 characters).
#define NMU_MAX_LEN 240
#define NMU_TITLE 1u
// Bit for the piece of the prompt that this whole string is, or 0.
unsigned nmu_classify(const uint16_t *s, size_t len);
// The title plus at least two other pieces: news stories and posts that merely
// quote the prompt do not have it as separate, exact strings.
int nmu_is_prompt(unsigned mask);
// NO once the prompt was already closed 3 times in the last minute.
int nmu_allow_close(double now);
