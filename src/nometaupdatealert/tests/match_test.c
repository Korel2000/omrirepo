/*
 * nometaupdatealert — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

// clang -fshort-wchar tests/match_test.c Match.c -o /tmp/t && /tmp/t
#include "../Match.h"
#include <assert.h>
#include <stdio.h>
#include <time.h>
#define C(x) nmu_classify((const uint16_t *)(x), sizeof(x) / 2 - 1)
#define ALL(a, b, c) nmu_is_prompt(C(a) | C(b) | C(c))
int main(void) {
    // the screen as seen in English, and its parts
    uint64_t t = C(u"Security alert: Update your iPhone"), body = C(u"We’ve seen hackers exploiting a security issue in the iPhone software version you have. Updating will help protect your profile and private messages from hackers. Learn more"),
        h = C(u"What you need to do"), s1 = C(u"Open your iPhone Settings"), s2 = C(u"Go to General, then Software Update"), s3 = C(u"Tap Update Now to install the latest version"), btn = C(u"Update your iPhone");
    assert(t && body && h && s1 && s2 && s3 && btn);
    assert(nmu_is_prompt(t | body | h | s1 | s2 | s3 | btn) && nmu_is_prompt(t | h | s3) && nmu_is_prompt(t | s1 | s2));
    assert(!nmu_is_prompt(t) && !nmu_is_prompt(t | btn) && !nmu_is_prompt(body | h | s1 | s2 | s3 | btn));
    assert(ALL(u"Security alert: Update your iPad", u"Open your iPad Settings", u"What you need to do"));
    assert(C(u"\u200f Security alert:\u00a0Update your iPhone\n") == t);
    // Messenger's sheet: the same text without "What you need to do", and Cancel instead of an X
    assert(nmu_is_prompt(t | body | s1 | s2 | s3 | btn | C(u"Cancel")) && nmu_is_prompt(t | s2 | s3) && !C(u"Cancel"));
    // other languages (plausible wordings; Meta's real ones are unknown)
    assert(ALL(u"התראת אבטחה: יש לעדכן את ה-iPhone", u"פותחים את ההגדרות ב-iPhone", u"עוברים אל ״כללי״ ואז אל ״עדכון תוכנה״"));
    assert(ALL(u"تنبيه أمان: حدِّث iPhone", u"افتح إعدادات iPhone", u"انتقل إلى عام، ثم تحديث البرامج"));
    assert(ALL(u"Alerta de seguridad: actualiza tu iPhone", u"Abre los Ajustes del iPhone", u"Ve a General y luego a Actualización de software"));
    assert(ALL(u"Alerta de segurança: atualize seu iPhone", u"Abra os Ajustes do iPhone", u"Acesse Geral e depois Atualização de Software"));
    assert(ALL(u"Alerte de sécurité : mettez à jour votre iPhone", u"Ouvrez les Réglages de votre iPhone", u"Accédez à Général, puis à Mise à jour logicielle"));
    assert(ALL(u"Sicherheitswarnung: Aktualisiere dein iPhone", u"Öffne die Einstellungen auf deinem iPhone", u"Gehe zu „Allgemein“ und dann zu „Softwareupdate“"));
    assert(ALL(u"Avviso di sicurezza: aggiorna il tuo iPhone", u"Apri le Impostazioni dell'iPhone", u"Vai su Generali, poi su Aggiornamento Software"));
    assert(ALL(u"Предупреждение о безопасности: обновите iPhone", u"Откройте Настройки iPhone", u"Перейдите в «Основные», затем «Обновление ПО»"));
    assert(ALL(u"GÜVENLİK uyarısı: iPhone'unu güncelle", u"iPhone Ayarlar bölümünü aç", u"Genel'e, ardından Yazılım Güncelleme'ye git"));
    assert(ALL(u"安全警告:更新你的 iPhone", u"開啟 iPhone 設定", u"前往「一般」,然後點選「軟體更新」"));
    assert(ALL(u"安全提醒:更新你的 iPhone", u"打开 iPhone 设置", u"前往“通用”,然后选择“软件更新”"));
    assert(ALL(u"セキュリティ警告: iPhoneをアップデート", u"iPhoneの設定を開く", u"[一般]、[ソフトウェアアップデート]の順に移動"));
    assert(ALL(u"Cảnh báo bảo mật: Cập nhật iPhone", u"Mở phần Cài đặt trên iPhone", u"Chọn Cài đặt chung, rồi chọn Cập nhật phần mềm"));
    // must not trigger: a post quoting everything, comments, mixed languages, one line in all roles
    assert(!nmu_is_prompt(C(u"Security alert: Update your iPhone. Open your iPhone Settings, go to General, then Software Update and tap Update Now")));
    assert(!nmu_is_prompt(C(u"iPhone security settings: General, Software Update")));
    assert(!ALL(u"My iPhone security is fine", u"where are the iPhone settings?", u"just install the software update"));
    assert(!ALL(u"התראת אבטחה: יש לעדכן את ה-iPhone", u"Open your iPhone Settings", u"Ve a General y luego a Actualización de software"));
    assert(!C(u"") && !C(u"iPhone") && !C(u"שלום, מה שלומך היום?"));
    static uint16_t big[NMU_MAX_LEN];
    for (int i = 0; i < NMU_MAX_LEN; i++) big[i] = u"ipad"[i % 4];
    nmu_classify(big, NMU_MAX_LEN);
    assert(nmu_allow_close(0, 5) && nmu_allow_close(0, 6) && nmu_allow_close(0, 7) && !nmu_allow_close(0, 8) && !nmu_allow_close(0, 60) && nmu_allow_close(0, 66));
    nmu_reset_closes(); assert(nmu_allow_close(0, 67) && nmu_allow_close(0, 68) && nmu_allow_close(0, 69) && !nmu_allow_close(0, 70));
#define X(x) nmu_hash((const uint16_t *)(x), sizeof(x) / 2 - 1)
    assert(X(u"Turn on notifications") && X(u"Turn on notifications") == X(u" turn on\u00a0Notifications\n") && X(u"Turn on notifications") != X(u"Turn off notifications"));
    assert(!X(u"5 new posts") && !X(u"OK") && X(u"הפעלת התראות") && X(u"הפעלת התראות") == X(u"\u200fהפעלת  התראות"));
    assert(!nmu_allow_close(0, 71) && nmu_allow_close(1, 71));       // independent channels
    clock_t c0 = clock(); volatile uint64_t x = 0;
    for (int i = 0; i < 1000000; i++) x += C(u"Someone commented on your photo from last summer at the beach");
    printf("ok, %.2f us per string\n", (double)(clock() - c0) / CLOCKS_PER_SEC);
}
