#!/usr/bin/env python3
# omrirepo — part of omrirepo by Omri Guez.
# Copyright (c) 2026 Omri Guez. All rights reserved.
# Source-available: no redistribution or republishing without written
# permission; credit to Omri Guez must be retained. See LICENSE.

"""Draws icons/ for packages in the catalog that have none, and the Sileo banners. Needs playwright (run by hand)."""
import base64, os, sys
from playwright.sync_api import sync_playwright
sys.path.insert(0, os.path.dirname(__file__))
from catalog import CATALOG
FONT = "".join(f"@font-face{{font-family:Rubik;font-weight:300 900;src:url(data:font/woff2;base64,{base64.b64encode(open(f'assets/fonts/rubik-{s}-wght-normal.woff2','rb').read()).decode()});unicode-range:{r}}}"
               for s, r in (("latin", "U+0000-024F,U+2000-206F"), ("hebrew", "U+0590-05FF")))
MARKS = {
 "tags": '<rect x="50" y="56" width="156" height="42" rx="14" fill="#fff"/><rect x="50" y="108" width="156" height="42" rx="14" fill="#fff" opacity=".8"/><rect x="50" y="160" width="156" height="42" rx="14" fill="#fff" opacity=".6"/><g stroke="C" stroke-width="10" stroke-linecap="round"><path d="M98 77h84M98 129h64M98 181h76"/></g><g fill="C"><circle cx="74" cy="77" r="8"/><circle cx="74" cy="129" r="8"/><circle cx="74" cy="181" r="8"/></g>',
 "film": '<rect x="48" y="62" width="160" height="132" rx="20" fill="#fff"/><path d="M108 98v60l52-30z" fill="C" stroke="C" stroke-width="8" stroke-linejoin="round"/>',
 "data": '<path d="M60 78v100c0 16 30 28 68 28s68-12 68-28V78z" fill="#fff"/><ellipse cx="128" cy="78" rx="68" ry="28" fill="#fff"/><path d="M60 84c4 14 32 24 68 24s64-10 68-24M60 126c4 14 32 24 68 24s64-10 68-24" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="10"/>',
 "files": '<path d="M52 116h152v66a18 18 0 01-18 18H70a18 18 0 01-18-18z" fill="#fff"/><path d="M42 66h172a10 10 0 0110 10v28H32V76a10 10 0 0110-10z" fill="#fff"/><path d="M104 138h48" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="14"/>',
 "unlock": '<rect x="58" y="112" width="140" height="96" rx="20" fill="#fff"/><path d="M88 112V86a40 40 0 0178-12" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="20"/><circle cx="128" cy="152" r="14" fill="C"/><path d="M128 156v24" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="12"/>',
 "chats": '<path d="M66 50h92a22 22 0 0122 22v46a22 22 0 01-22 22h-52l-34 28v-28h-6a22 22 0 01-22-22V72a22 22 0 0122-22z" fill="#fff"/><path d="M196 92a22 22 0 0118 22v50a22 22 0 01-22 22h-4v26l-32-26h-34l22-28h36a16 16 0 0016-16z" fill="#fff" opacity=".7"/>',
 "moon": '<path d="M150 48a82 82 0 1058 118 70 70 0 01-58-118z" fill="#fff"/><path d="M190 58l7 17 17 7-17 7-7 17-7-17-17-7 17-7z" fill="#fff"/>',
 "globe": '<circle cx="128" cy="128" r="78" fill="#fff"/><path d="M50 128h156M128 50c-46 46-46 110 0 156M128 50c46 46 46 110 0 156" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="11"/>',
 "crop": '<path d="M50 92V68a18 18 0 0118-18h24M164 50h24a18 18 0 0118 18v24M206 164v24a18 18 0 01-18 18h-24M92 206H68a18 18 0 01-18-18v-24" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="20"/><rect x="86" y="86" width="84" height="84" rx="14" fill="#fff"/>',
 "cloud": '<path d="M84 194a44 44 0 01-6-87 56 56 0 01107-9 48 48 0 013 96z" fill="#fff"/><path d="M130 174v-46M108 146l22-22 22 22" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="13"/>',
 "sliders": '<path d="M52 80h152M52 128h152M52 176h152" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="14"/><circle cx="162" cy="80" r="20" fill="#fff"/><circle cx="92" cy="128" r="20" fill="#fff"/><circle cx="146" cy="176" r="20" fill="#fff"/><g fill="C"><circle cx="162" cy="80" r="8"/><circle cx="92" cy="128" r="8"/><circle cx="146" cy="176" r="8"/></g>',
 "toggles": '<rect x="50" y="58" width="156" height="62" rx="31" fill="#fff"/><circle cx="174" cy="89" r="21" fill="C"/><rect x="50" y="136" width="156" height="62" rx="31" fill="#fff" opacity=".7"/><circle cx="82" cy="167" r="21" fill="C"/>',
 "wave": '<path d="M52 110v36M84 82v92M116 56v144M148 90v76M180 70v116M212 112v32" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="16"/>',
 "tunnel": '<path d="M44 200v-60a84 84 0 01168 0v60" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="20"/><path d="M84 200v-58a44 44 0 0188 0v58z" fill="#fff"/><path d="M128 186v-44M110 158l18-18 18 18" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="12"/>',
 "code": '<path d="M92 76l-50 52 50 52M164 76l50 52-50 52M146 60l-36 136" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="20"/>',
 "phone": '<path d="M84 50l28 44-20 20c12 26 28 42 52 52l20-20 44 28c4 26-14 36-36 36C104 206 48 146 48 88c0-22 12-40 36-38z" fill="#fff"/>',
 "route": '<path d="M76 184h76a30 30 0 000-60h-48a30 30 0 010-60h60" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="18"/><circle cx="66" cy="184" r="24" fill="#fff"/><circle cx="66" cy="184" r="9" fill="C"/><circle cx="184" cy="64" r="24" fill="#fff"/><circle cx="184" cy="64" r="9" fill="C"/>',
 "sign": '<path d="M164 48l40 40-94 94-52 12 12-52z" fill="#fff"/><path d="M144 70l40 40" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="10"/><path d="M62 212h132" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="14"/>',
 "hidden": '<path d="M36 128c40-68 144-68 184 0-40 68-144 68-184 0z" fill="#fff"/><circle cx="128" cy="128" r="28" fill="C"/><path d="M66 198L190 58" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="32"/><path d="M66 198L190 58" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="14"/>',
 "bag": '<path d="M60 92h136l12 100a16 16 0 01-16 18H64a16 16 0 01-16-18z" fill="#fff"/><path d="M94 92V80a34 34 0 0168 0v12" fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" stroke-width="16"/><path d="M96 118a32 32 0 0064 0" fill="none" stroke="C" stroke-linecap="round" stroke-linejoin="round" stroke-width="12"/>',
 "picture": '<rect x="56" y="62" width="144" height="132" rx="20" fill="#fff"/><circle cx="96" cy="100" r="13" fill="C"/><path d="M70 176l38-42 24 24 22-26 32 44z" fill="C"/><path d="M60 204L196 52" stroke="C" stroke-width="34" stroke-linecap="round"/><path d="M60 204L196 52" stroke="#fff" stroke-width="15" stroke-linecap="round"/>',
 "post": '<path d="M78 58h100a26 26 0 0126 26v68a26 26 0 01-26 26h-46l-40 32v-32H78a26 26 0 01-26-26V84a26 26 0 0126-26z" fill="#fff"/><path d="M82 98h92M82 134h60" stroke="C" stroke-width="13" stroke-linecap="round"/><path d="M60 204L196 52" stroke="C" stroke-width="34" stroke-linecap="round"/><path d="M60 204L196 52" stroke="#fff" stroke-width="15" stroke-linecap="round"/>',
 "feed": '<rect x="54" y="52" width="148" height="88" rx="18" fill="#fff"/><rect x="54" y="152" width="148" height="52" rx="18" fill="#fff" opacity=".75"/><circle cx="84" cy="80" r="12" fill="C"/><path d="M108 80h66M78 114h96" stroke="C" stroke-width="12" stroke-linecap="round"/><path d="M60 204L196 52" stroke="C" stroke-width="34" stroke-linecap="round"/><path d="M60 204L196 52" stroke="#fff" stroke-width="15" stroke-linecap="round"/>',
 "spool": '<rect x="64" y="52" width="128" height="28" rx="12" fill="#fff"/><rect x="64" y="176" width="128" height="28" rx="12" fill="#fff"/><rect x="82" y="88" width="92" height="80" rx="8" fill="#fff"/><path d="M84 116l88-16M84 138l88-16M84 160l88-16" stroke="C" stroke-width="9"/><path d="M60 204L196 52" stroke="C" stroke-width="34" stroke-linecap="round"/><path d="M60 204L196 52" stroke="#fff" stroke-width="15" stroke-linecap="round"/>',
 "letter": '<path d="M52 112l76-60 76 60v82a16 16 0 01-16 16H68a16 16 0 01-16-16z" fill="#fff"/><rect x="82" y="78" width="92" height="84" rx="8" fill="#fff" stroke="C" stroke-width="9"/><path d="M100 104h56M100 128h34" stroke="C" stroke-width="10" stroke-linecap="round"/><path d="M54 132l74 48 74-48" fill="none" stroke="C" stroke-width="11" stroke-linejoin="round"/>',
 "mail": '<rect x="50" y="74" width="156" height="112" rx="18" fill="#fff"/><path d="M62 92l66 50 66-50" fill="none" stroke="C" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/><path d="M60 204L196 52" stroke="C" stroke-width="34" stroke-linecap="round"/><path d="M60 204L196 52" stroke="#fff" stroke-width="15" stroke-linecap="round"/>',
 "shield": '<path d="M128 50l66 24v50c0 42-28 70-66 84-38-14-66-42-66-84V74z" fill="#fff"/><path d="M98 128l22 22 40-44" fill="none" stroke="C" stroke-width="16" stroke-linecap="round" stroke-linejoin="round"/>',
 "bubble": '<path d="M76 58h104a26 26 0 0126 26v62a26 26 0 01-26 26h-52l-42 34v-34H76a26 26 0 01-26-26V84a26 26 0 0126-26z" fill="#fff"/><path d="M158 100a34 34 0 10 4 28" fill="none" stroke="C" stroke-width="14" stroke-linecap="round"/><path d="M164 84v24h-24" fill="none" stroke="C" stroke-width="14" stroke-linecap="round" stroke-linejoin="round"/>',
 "box": '<path d="M128 56l70 35-70 35-70-35z" fill="#fff"/><path d="M58 102l64 32v72l-64-32z" fill="#fff" opacity=".82"/><path d="M198 102l-64 32v72l64-32z" fill="#fff" opacity=".62"/>',
 "down": '<path d="M128 56v88M88 108l40 40 40-40" fill="none" stroke="#fff" stroke-width="24" stroke-linecap="round" stroke-linejoin="round"/><path d="M66 158v20a18 18 0 0018 18h88a18 18 0 0018-18v-20" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round"/>',
 "pin": '<path d="M128 46c36 0 62 27 62 61 0 45-62 103-62 103S66 152 66 107c0-34 26-61 62-61z" fill="#fff"/><circle cx="128" cy="108" r="24" fill="C"/>',
 "folder": '<path d="M52 84a18 18 0 0118-18h38l20 22h58a18 18 0 0118 18v70a18 18 0 01-18 18H70a18 18 0 01-18-18z" fill="#fff"/><path d="M84 132h88M84 160h56" stroke="C" stroke-width="13" stroke-linecap="round"/>',
}
def icon(c):
    h = c["hue"]; color = f"hsl({h} 72% 40%)"
    bg = f'<defs><linearGradient id="g" x2="0" y2="1"><stop stop-color="hsl({h} 78% 52%)"/><stop offset="1" stop-color="hsl({h} 74% 32%)"/></linearGradient></defs><rect width="256" height="256" fill="url(#g)"/>'
    if c.get("group") == "adblock":       # the subject without the slash, and "NO ADS" under it
        mark = MARKS[c["mark"]].split('<path d="M60 204L196 52"')[0].replace('"C"', f'"{color}"')
        return bg + f'''<g transform="translate(128 90) scale(.86) translate(-128 -128)">{mark}</g>
<rect y="176" width="256" height="80" fill="#fff"/><text x="128" y="219" font-family="Rubik" font-weight="800" font-size="54" letter-spacing="1" fill="{color}" text-anchor="middle" dominant-baseline="central">NO ADS</text>'''
    if "mark" in c:
        return bg + MARKS[c["mark"]].replace('"C"', f'"{color}"')
    # Hebrew packages: what the app is about, and the letter alef.
    mark = MARKS[c["icon"]].replace('"C"', f'"{color}"')
    return bg + f'''<g transform="translate(108 106) scale(.84) translate(-128 -128)">{mark}</g>
<circle cx="192" cy="192" r="50" fill="#fff"/><circle cx="192" cy="192" r="42" fill="#16a34a"/><text x="192" y="195" font-family="Rubik" font-weight="600" font-size="58" fill="#fff" text-anchor="middle" dominant-baseline="central">א</text>'''
def data(path): return "data:image/png;base64," + base64.b64encode(open(path, "rb").read()).decode()
def main():
    force = "--all" in sys.argv
    with sync_playwright() as p:
        b = p.chromium.launch()
        def shot(html, w, h, path, scale=1):
            pg = b.new_page(viewport={"width": w, "height": h}, device_scale_factor=scale)
            pg.set_content(f"<style>{FONT}*{{margin:0;box-sizing:border-box}}body{{width:{w}px;height:{h}px;overflow:hidden;font-family:Rubik}}</style>{html}")
            pg.evaluate("document.fonts.ready"); pg.wait_for_timeout(120); pg.screenshot(path=path); pg.close()
        svg = lambda inner: f'<svg width="256" height="256" viewBox="0 0 256 256" xmlns="http://www.w3.org/2000/svg" style="display:block">{inner}</svg>'
        for pid, c in CATALOG.items():
            path = f"icons/{pid}.png"
            if "hue" in c and (force or not os.path.exists(path)): shot(svg(icon(c)), 256, 256, path)
        shot(svg(icon(dict(hue=218, mark="box"))), 256, 256, "icons/default.png")
        shot(svg(icon(dict(hue=218, icon="box")).split('<g transform')[0] + '<text x="128" y="134" font-family="Rubik" font-weight="600" font-size="170" fill="#fff" text-anchor="middle" dominant-baseline="central">א</text>'), 256, 256, "icons/default-hebrew.png")
        ban = lambda bg, img, t, s, d="ltr": f'<div dir="{d}" style="width:100%;height:100%;background:{bg};color:#fff;padding:0 18px;display:flex;align-items:center;gap:15px">{img}<div><div style="font-weight:700;font-size:{21 if len(t)<16 else 16}px;line-height:1.15">{t}</div><div style="font-size:13px;line-height:1.35;margin-top:6px;opacity:.92">{s}</div></div></div>'
        im = lambda f: f'<img src="{data(f)}" style="width:76px;height:76px;border-radius:18px;flex:none;box-shadow:0 4px 14px rgba(0,0,0,.25)">'
        shot(ban("#2a1f8f", im("icons/onlinetranslator.png"), "OnlineTranslator", "Any app, in any language"), 290, 150, "banners/onlinetranslator.png", 3)
        shot(ban("#5c1230", im("icons/nometaupdatealert.png"), "NoMetaUpdateAlert", "Closes Meta’s update screen"), 290, 150, "banners/nometaupdatealert.png", 3)
        some = ["com.korel2000.messengerhebrew","com.korel2000.watusi3hebrew","com.omrirepo.mimohebrew","com.korel2000.boxhebrew"]
        grid = '<div style="display:grid;grid-template-columns:44px 44px;gap:6px;flex:none">' + "".join(f'<img src="{data(f"icons/{x}.png")}" style="width:44px;height:44px;border-radius:10px">' for x in some) + "</div>"
        shot(ban("#0b4fd0", grid, "תרגומים לעברית", "לאפליקציות ולטוויקים", "rtl"), 290, 150, "banners/hebrew.png", 3)
        b.close()
main()
