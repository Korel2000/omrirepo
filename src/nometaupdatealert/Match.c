/*
 * nometaupdatealert — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "Match.h"
#include <string.h>

typedef uint16_t char16_t;     // the type of u"" literals; iOS has no <uchar.h>

#define EXACT 7
static const struct { const char *text; int prefix; } kParts[EXACT] = {
    { "security alert: update your iphone", 0 },   // must stay first: the title
    { "we've seen hackers exploiting a security issue", 1 },
    { "what you need to do", 0 },
    { "open your iphone settings", 0 },
    { "go to general, then software update", 0 },
    { "tap update now to install the latest version", 0 },
    { "update your iphone", 0 },
};

// The words iOS itself uses, lowercase. The steps have to name these menus in every language,
// so this works without knowing Meta's exact wording. Two forms where usage differs.
static const struct { const char16_t *general, *update[2], *settings[2], *security[2]; } kLangs[] = {
    { u"general",    { u"software update" },                 { u"settings" },                    { u"security" } },
    { u"כללי",       { u"עדכון תוכנה", u"עדכוני תוכנה" },    { u"הגדרות" },                      { u"אבטחה" } },
    { u"عام",        { u"تحديث البرامج", u"تحديث البرنامج" }, { u"إعدادات" },                    { u"أمان", u"أمني" } },
    { u"general",    { u"actualización de software" },       { u"ajustes", u"configuración" },   { u"seguridad" } },
    { u"geral",      { u"atualização de software" },         { u"ajustes", u"definições" },      { u"segurança" } },
    { u"général",    { u"mise à jour logicielle" },          { u"réglages", u"paramètres" },     { u"sécurité" } },
    { u"allgemein",  { u"softwareupdate" },                  { u"einstellungen" },               { u"sicherheit" } },
    { u"generali",   { u"aggiornamento software" },          { u"impostazioni" },                { u"sicurezza" } },
    { u"основн",     { u"обновление по" },                   { u"настройк" },                    { u"безопасност" } },
    { u"genel",      { u"yazılım güncelleme" },              { u"ayarlar" },                     { u"güvenlik" } },
    { u"algemeen",   { u"software-update" },                 { u"instellingen" },                { u"beveiliging" } },
    { u"ogólne",     { u"uaktualnienia", u"aktualizacja oprogramowania" }, { u"ustawienia" },    { u"bezpieczeństw" } },
    { u"一般",       { u"ソフトウェアアップデート" },          { u"設定" },                        { u"セキュリティ" } },
    { u"일반",       { u"소프트웨어 업데이트" },              { u"설정" },                        { u"보안" } },
    { u"通用",       { u"软件更新" },                        { u"设置" },                        { u"安全" } },
    { u"一般",       { u"軟體更新", u"軟件更新" },            { u"設定" },                        { u"安全" } },
    { u"umum",       { u"pembaruan perangkat lunak" },       { u"pengaturan" },                  { u"keamanan" } },
    { u"cài đặt chung", { u"cập nhật phần mềm" },            { u"cài đặt" },                     { u"bảo mật" } },
};
#define LANGS (sizeof kLangs / sizeof *kLangs)
_Static_assert(EXACT + 3 * LANGS <= 64, "mask is full");
#define ROLE(lang, role) (1ull << (EXACT + 3 * (lang) + (role)))     // roles: 0 title, 1 settings, 2 menu
#define LINE_MAX 80                                                  // a title or a step is one short line

static uint16_t lower(uint16_t c) {
    if ((c >= 'A' && c <= 'Z') || (c >= 0xC0 && c <= 0xDE && c != 0xD7) || (c >= 0x410 && c <= 0x42F)) return c + 32;
    if (c >= 0x400 && c <= 0x40F) return c + 80;
    if (c == 0x130) return 'i';                                      // Turkish dotted capital I
    if (c == 0x1A0 || c == 0x1AF) return c + 1;                      // Vietnamese O and U with horn
    if ((c >= 0x100 && c <= 0x137) || (c >= 0x14A && c <= 0x177) || (c >= 0x1EA0 && c <= 0x1EF9)) return c | 1;
    if (c >= 0x139 && c <= 0x148 && (c & 1)) return c + 1;
    return c;
}

static int has(const uint16_t *b, size_t n, const char16_t *w) {
    if (!w) return 0;
    size_t l = 0;
    while (w[l]) l++;
    for (size_t i = 0; i + l <= n; i++)
        if (b[i] == w[0] && !memcmp(b + i, w, l * 2)) return 1;
    return 0;
}
static int either(const uint16_t *b, size_t n, const char16_t *const w[2]) { return has(b, n, w[0]) || has(b, n, w[1]); }

static int is_ascii(const uint16_t *b, size_t n, const char *t, int prefix) {
    size_t l = strlen(t);
    if (prefix ? n < l : n != l) return 0;
    for (size_t i = 0; i < l; i++) if (b[i] != (unsigned char)t[i]) return 0;
    return 1;
}

uint64_t nmu_classify(const uint16_t *s, size_t len) {
    if (!s || len < NMU_MIN_LEN || len > NMU_MAX_LEN) return 0;
    uint16_t b[NMU_MAX_LEN * 3 / 2 + 2];                             // "ipad" grows to "iphone"
    size_t n = 0;
    int device = 0;
    for (size_t i = 0; i < len; i++) {
        uint16_t c = s[i];
        // invisible direction marks, joiners, BOM
        if ((c >= 0x200B && c <= 0x200F) || (c >= 0x202A && c <= 0x202E) ||
            c == 0x2060 || (c >= 0x2066 && c <= 0x2069) || c == 0xFEFF) continue;
        if (c == 0x2018 || c == 0x2019) c = '\'';
        if (c == 0x2010 || c == 0x2011) c = '-';
        if (c == 0xA0 || c == 0x202F || c == '\n' || c == '\r' || c == '\t') c = ' ';
        if (c == ' ' && (n == 0 || b[n - 1] == ' ')) continue;
        b[n++] = lower(c);
        if (n >= 4 && b[n-4] == 'i' && b[n-3] == 'p' && b[n-2] == 'a' && b[n-1] == 'd') {
            memcpy(b + n - 4, u"iphone", 12);
            n += 2;
        }
        if (n >= 6 && b[n-1] == 'e' && !memcmp(b + n - 6, u"iphone", 12)) device = 1;
    }
    if (n && b[n - 1] == ' ') n--;

    uint64_t mask = 0;
    for (size_t i = 0; i < EXACT; i++)
        if (is_ascii(b, n, kParts[i].text, kParts[i].prefix)) { mask = 1ull << i; break; }
    if (n > LINE_MAX) return mask;
    for (size_t i = 0; i < LANGS; i++) {
        // One role per string, so that a single line can never satisfy the rule alone.
        if (either(b, n, kLangs[i].update)) {
            if (has(b, n, kLangs[i].general)) mask |= ROLE(i, 2);
        } else if (device) {
            if (either(b, n, kLangs[i].settings)) mask |= ROLE(i, 1);
            else if (either(b, n, kLangs[i].security)) mask |= ROLE(i, 0);
        }
    }
    return mask;
}

int nmu_is_prompt(uint64_t mask) {
    uint64_t exact = mask & ((1ull << EXACT) - 1);
    if ((exact & 1) && __builtin_popcountll(exact) >= 3) return 1;
    for (size_t i = 0; i < LANGS; i++) {
        uint64_t all = ROLE(i, 0) | ROLE(i, 1) | ROLE(i, 2);
        if ((mask & all) == all) return 1;
    }
    return 0;
}

uint64_t nmu_hash(const uint16_t *s, size_t len) {
    if (!s || len < 4 || len > 120) return 0;
    uint64_t h = 1469598103934665603ull;
    size_t n = 0;
    int space = 0;
    for (size_t i = 0; i < len; i++) {
        uint16_t c = s[i];
        if (c >= '0' && c <= '9') return 0;
        if ((c >= 0x200B && c <= 0x200F) || (c >= 0x202A && c <= 0x202E) || (c >= 0x2066 && c <= 0x2069) || c == 0xFEFF) continue;
        if (c == ' ' || c == 0xA0 || c == 0x202F || c == '\n' || c == '\r' || c == '\t') { space = n > 0; continue; }
        if (space) { h = (h ^ ' ') * 1099511628211ull; space = 0; n++; }
        h = (h ^ lower(c)) * 1099511628211ull;
        n++;
    }
    h &= INT64_MAX;                                     // survives being saved in preferences
    return n < 4 ? 0 : h ? h : 1;
}

static double gCloseTimes[2][3] = { { -1e9, -1e9, -1e9 }, { -1e9, -1e9, -1e9 } };
static unsigned gCloseIndex[2];
void nmu_reset_closes(void) {
    for (int c = 0; c < 2; c++) for (int k = 0; k < 3; k++) gCloseTimes[c][k] = -1e9;
}

int nmu_allow_close(int channel, double now) {
    channel = channel != 0;
    double *oldest = &gCloseTimes[channel][gCloseIndex[channel] % 3];
    if (now - *oldest < 60) return 0;
    *oldest = now;
    gCloseIndex[channel]++;
    return 1;
}
