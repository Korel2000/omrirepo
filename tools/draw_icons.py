#!/usr/bin/env python3
"""Draws icons/ for packages in the catalog that have none, and the Sileo banners. Needs playwright (run by hand)."""
import base64, os, sys
from playwright.sync_api import sync_playwright
sys.path.insert(0, os.path.dirname(__file__))
from catalog import CATALOG
FONT = "".join(f"@font-face{{font-family:Rubik;font-weight:300 900;src:url(data:font/woff2;base64,{base64.b64encode(open(f'assets/fonts/rubik-{s}-wght-normal.woff2','rb').read()).decode()});unicode-range:{r}}}"
               for s, r in (("latin", "U+0000-024F,U+2000-206F"), ("hebrew", "U+0590-05FF")))
MARKS = {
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
    name = c["title"]
    letter = name[:4] if name.isdigit() else name[0]
    size = 74 if len(letter) > 1 else 150
    return bg + f'''<text x="{100 if len(letter)==1 else 108}" y="{112 if len(letter)==1 else 104}" font-family="Rubik" font-weight="600" font-size="{size}" fill="#fff" text-anchor="middle" dominant-baseline="central">{letter}</text>
<circle cx="184" cy="184" r="54" fill="#fff"/><circle cx="184" cy="184" r="46" fill="#16a34a"/><text x="184" y="187" font-family="Rubik" font-weight="600" font-size="62" fill="#fff" text-anchor="middle" dominant-baseline="central">א</text>'''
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
        shot(svg(icon(dict(hue=218, title=" א")).split('<text x="100"')[0] + '<text x="128" y="134" font-family="Rubik" font-weight="600" font-size="170" fill="#fff" text-anchor="middle" dominant-baseline="central">א</text>'), 256, 256, "icons/default-hebrew.png")
        ban = lambda bg, img, t, s, d="ltr": f'<div dir="{d}" style="width:100%;height:100%;background:{bg};color:#fff;padding:0 18px;display:flex;align-items:center;gap:15px">{img}<div><div style="font-weight:700;font-size:{21 if len(t)<16 else 16}px;line-height:1.15">{t}</div><div style="font-size:13px;line-height:1.35;margin-top:6px;opacity:.92">{s}</div></div></div>'
        im = lambda f: f'<img src="{data(f)}" style="width:76px;height:76px;border-radius:18px;flex:none;box-shadow:0 4px 14px rgba(0,0,0,.25)">'
        shot(ban("#2a1f8f", im("icons/onlinetranslator.png"), "OnlineTranslator", "Any app, in any language"), 290, 150, "banners/onlinetranslator.png", 3)
        shot(ban("#5c1230", im("icons/nometaupdatealert.png"), "NoMetaUpdateAlert", "Closes Meta’s update screen"), 290, 150, "banners/nometaupdatealert.png", 3)
        some = ["com.korel2000.messengerhebrew","com.korel2000.watusi3hebrew","com.omrirepo.mimohebrew","com.korel2000.boxhebrew"]
        grid = '<div style="display:grid;grid-template-columns:44px 44px;gap:6px;flex:none">' + "".join(f'<img src="{data(f"icons/{x}.png")}" style="width:44px;height:44px;border-radius:10px">' for x in some) + "</div>"
        shot(ban("#0b4fd0", grid, "תרגומים לעברית", "לאפליקציות ולטוויקים", "rtl"), 290, 150, "banners/hebrew.png", 3)
        b.close()
main()
