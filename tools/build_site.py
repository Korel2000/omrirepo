#!/usr/bin/env python3
# omrirepo — part of omrirepo by Omri Guez.
# Copyright (c) 2026 Omri Guez. All rights reserved.
# Source-available: no redistribution or republishing without written
# permission; credit to Omri Guez must be retained. See LICENSE.

"""Completes the package index and builds the website from it. Runs after dpkg-scanpackages, on every push.

- Packages: adds an icon and a package page to packages that have none (the .deb files stay as they are).
- depictions/auto/: those package pages, in Hebrew and English.
- index.html and p/<package>.html: the website.
Texts come from tools/catalog.py; a package that is not there uses its own name and description.
"""
import hashlib, html, json, os, re, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from catalog import CATALOG, SHOTS
from prepare_debs import is_own, what

BASE = "https://korel2000.github.io/omrirepo/"
SOURCE = "https://omrirepo.vercel.app/"   # the address people add to Sileo: downloads through it are counted
SUPPORT_URL = "https://github.com/Korel2000/omrirepo/issues"
def copyright_view(pid):
    en = "\u00a9 2026 Omri Guez. This " + ("translation" if "hebrew" in pid or "he-locale" in pid else "tweak") + " is the work of Omri Guez; it may not be uploaded to another repository or republished without his written permission."
    he = "\u00a9 2026 \u05e2\u05d5\u05de\u05e8\u05d9 \u05d2\u05d5\u05d0\u05d6. \u05d0\u05e1\u05d5\u05e8 \u05dc\u05d4\u05e2\u05dc\u05d5\u05ea \u05dc\u05e1\u05d5\u05e8\u05e1 \u05d0\u05d7\u05e8 \u05d0\u05d5 \u05dc\u05e4\u05e8\u05e1\u05dd \u05de\u05d7\u05d3\u05e9 \u05d1\u05dc\u05d9 \u05d0\u05d9\u05e9\u05d5\u05e8 \u05d1\u05db\u05ea\u05d1 \u05de\u05de\u05e0\u05d5."
    return en, he

FEEDBACK_URL = BASE + "feedback.html?p="
FEEDBACK_TITLE = "Send feedback \u00b7 \u05e9\u05dc\u05d9\u05d7\u05ea \u05e4\u05d9\u05d3\u05d1\u05e7"
SUPPORT_TITLE = "Support \u00b7 \u05ea\u05de\u05d9\u05db\u05d4"
e = lambda s: html.escape(str(s), quote=True)

def field(block, name):
    m = re.search(rf"^{name}: *(.*(?:\n[ \t].*)*)", block, re.M | re.I)
    return m.group(1).strip() if m else ""

def both(en, he, tag="span"):
    return f'<{tag} class="t" lang="en" dir="ltr">{en}</{tag}><{tag} class="t" lang="he" dir="rtl">{he}</{tag}>'

def page(title, description, image, body, up, path=""):
    return f'''<!DOCTYPE html>
<html lang="en" data-lang="en" data-theme="light">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(title)}</title>
<meta name="description" content="{e(description)}">
<meta name="theme-color" content="#0b4fd0">
<meta property="og:title" content="{e(title)}">
<meta property="og:description" content="{e(description)}">
<meta property="og:image" content="{e(image)}">
<meta property="og:url" content="{BASE}{path}">
<meta name="twitter:card" content="summary">
<link rel="icon" href="{up}CydiaIcon.png">
<link rel="apple-touch-icon" href="{up}CydiaIcon.png">
<script>(()=>{{const r=document.documentElement,g=k=>{{try{{return localStorage.getItem(k)}}catch{{}}}};const l=g("lang")||((navigator.language||"").startsWith("he")?"he":"en");r.dataset.lang=r.lang=l;r.dir=l==="he"?"rtl":"ltr";r.dataset.theme=g("theme")||(matchMedia("(prefers-color-scheme:dark)").matches?"dark":"light")}})()</script>
<link rel="stylesheet" href="{up}assets/site.css">
</head>
<body>
{body}
<footer><div class="wrap">
{both("Maintained by Omri Guez. Every package belongs to its author.", "מתוחזק על ידי עומרי גואז. כל חבילה שייכת ליוצר שלה.", "p")}
{both('© Omri Guez. Do not upload his tweaks and translations to another repository without written permission. <a href="https://github.com/Korel2000/omrirepo/blob/main/COPYRIGHT.md">Copyright notice</a>', '© עומרי גואז. אין להעלות את הטוויקים והתרגומים שלו לסורס אחר בלי אישור בכתב. <a href="https://github.com/Korel2000/omrirepo/blob/main/COPYRIGHT.md">הודעת זכויות יוצרים</a>', "p")}
<p><a href="https://github.com/Korel2000/omrirepo">GitHub</a></p>
</div></footer>
<script src="{up}assets/site.js"></script>
</body>
</html>
'''

SWITCHES = f'''<div class="switches"><button id="theme" type="button">{both("Light / dark", "בהיר / כהה")}</button><button id="lang" type="button">{both('<span lang="he">עברית</span>', '<span lang="en">English</span>')}</button></div>'''

def install_page(p, up="../"):
    parts = [("Version", "גרסה", e(p["version"])), ("Author", "יוצר", e(p["author"]) if p["author"] else "")]
    if p["ios"]:
        parts.append(("Requires", "דורש", f'<bdi>iOS {e(p["ios"])}+</bdi>'))
    parts.append(("Jailbreak", "ג׳יילברייק", e(", ".join(p["kinds"]))))
    parts.append(("Size", "גודל", f'<bdi>{size(p["size"])}</bdi>'))
    parts.append(("Package", "מזהה", f'<bdi>{e(p["id"])}</bdi>'))
    rows = "".join(f"<div><dt>{both(en, he)}</dt><dd>{v}</dd></div>" for en, he, v in parts if v)
    files = ""  # no direct .deb download button on the package page; the package is installed through Sileo
    heading = both(e(p["title"]) + " in Hebrew", f'תרגום לעברית: <bdi style="white-space:nowrap">{e(p["title"])}</bdi>') if p["group"] == "hebrew" else e(p["title"])
    author = f'<p>{e(p["author"])}</p>' if p["author"] else ""
    shots = "".join(f'<img src="{e(u)}" alt="" loading="lazy" style="height:380px;width:auto;border-radius:18px;flex:none">' for u in SHOTS.get(p["id"], []))
    shots = shots and f'<div style="display:flex;gap:12px;overflow-x:auto;margin:20px 0">{shots}</div>'
    return page(p["name"], p["en"], p["og"], f'''<header class="top"><div class="wrap bar"><a href="{up}">{both("All packages", "כל החבילות")}</a>{SWITCHES}</div></header>
<main class="wrap pkg">
<div class="id"><img class="ic" src="{e(p["icon_page"])}" onerror="this.onerror=null;this.src='../icons/default.png'" alt="" width="96" height="96"><div><h1>{heading}</h1>{author}</div></div>
<div class="cta"><a class="btn main" href="sileo://package/{e(p["id"])}">{both("Open in Sileo", "פתיחה ב-Sileo")}</a>{files}<a class="btn second" style="background:var(--deep);color:#fff" href="{up}feedback.html?p={e(p["id"])}">{both("Send feedback", "שליחת פידבק")}</a></div>
<p class="hint">{both(f'Not opening? <a href="sileo://source/{SOURCE}">Add the source to Sileo</a> first.', f'לא נפתח? קודם <a href="sileo://source/{SOURCE}">מוסיפים את הסורס ל-Sileo</a>.')}</p>
<div class="about">{both(e(p["en"]), e(p["he"]), "p")}</div>
{shots}<dl>{rows}</dl>
{(lambda c: both(e(c[0]), e(c[1]), "p"))(copyright_view(p["id"])) if is_own(p["id"]) else ""}
</main>''', up, f'p/{p["id"]}.html')

def size(n):
    return f"{n / 1048576:.1f} MB" if n >= 1048576 else f"{max(1, round(n / 1024))} KB"

def item(p):
    words = " ".join((p["id"], p["name"], p["title"], p["en"], p["he"], p["author"])).lower()
    return f'''<li data-s="{e(words)}"><a href="p/{e(p["id"])}.html"><img class="ic" src="{e(p["icon"])}" onerror="this.onerror=null;this.src='icons/default.png'" alt="" width="58" height="58" loading="lazy"><div><h3><bdi>{e(p["title"])}</bdi></h3>{both(e(p["en"]), e(p["he"]), "p")}</div></a></li>'''

GROUPS = (("adblock", "Ad Blockers", "חוסמי פרסומות"), ("tweaks", "Tweaks", "טוויקים"), ("apps", "Apps", "אפליקציות"), ("hebrew", "Hebrew translations", "תרגומים לעברית"))
SECTIONS = {"adblock": "Ad Blockers"}
# Icons rising out of the box in the header: file, left %, top %, tilt.
RISING = (("com.korel2000.messengerhebrew", 6, 20, -12), ("onlinetranslator", 37, 0, 4), ("com.korel2000.watusi3hebrew", 69, 19, 13),
          ("nometaupdatealert", 23, 31, -4), ("com.korel2000.regitela", 53, 32, 7))

def home(packages):
    rising = "".join(f'<img src="icons/{f}.png" alt="" style="left:{x}%;top:{y}%;transform:rotate({r}deg)">' for f, x, y, r in RISING if os.path.exists(f"icons/{f}.png"))
    groups = "".join(f'<section class="group"><h2>{both(en, he)} <span class="n">{len(own)}</span></h2><ul class="list">{"".join(map(item, own))}</ul></section>'
                     for key, en, he in GROUPS if (own := [p for p in packages if p["group"] == key]))
    en, he = "Jailbreak tweaks, apps and Hebrew translations for iPhone.", "טוויקים, אפליקציות ותרגומים לעברית לאייפון עם ג׳יילברייק."
    return page("Omri’s Repository", en, BASE + "CydiaIcon.png", f'''<header class="top"><div class="wrap">
<div class="bar">{SWITCHES}</div>
<div class="hero"><div>
<h1>{both("Omri’s Repository", "הסורס של עומרי")}</h1>
{both(en, he, "p").replace('class="t"', 'class="t lead"')}
<div class="cta"><a class="btn main" href="sileo://source/{SOURCE}">{both("Add to Sileo", "הוספה ל-Sileo")}</a><a class="btn second" href="zbra://sources/add/{SOURCE}">{both("Add to Zebra", "הוספה ל-Zebra")}</a></div>
<div class="copy"><bdi>{SOURCE.removeprefix("https://").rstrip("/")}</bdi><button id="copy" type="button" data-url="{SOURCE}"><span class="t" lang="en" data-done="Copied">Copy address</span><span class="t" lang="he" data-done="הועתק">העתקת הכתובת</span></button></div>
</div>
<div class="parcel" aria-hidden="true"><svg viewBox="0 0 320 150"><path d="M160 0L300 44 160 88 20 44z" fill="#052266"/></svg>{rising}<svg viewBox="0 0 320 150"><path d="M20 44l140 44v62L20 106z" fill="#dbe6ff"/><path d="M300 44L160 88v62l140-44z" fill="#fff"/></svg></div>
</div></div></header>
<main>
<div class="tools"><div class="wrap"><input id="q" type="search" autocomplete="off" aria-label="Search packages" data-en="Search packages" data-he="חיפוש חבילה" placeholder="Search packages"></div></div>
<div class="wrap">{groups}<p class="none" id="none" hidden>{both("No package matches. Try the name of the app.", "אין חבילה מתאימה. נסו לחפש לפי שם האפליקציה.")}</p></div>
</main>''', "")

def sileo_page(p):
    def tab(name, text, version, author):
        shots = [{"url": u, "accessibilityText": p["title"]} for u in SHOTS.get(p["id"], [])]
        shots = [{"class": "DepictionScreenshotsView", "itemCornerRadius": 12, "itemSize": "{160, 346}", "screenshots": shots}] if shots else []
        views = [{"class": "DepictionMarkdownView", "markdown": text, "useSpacing": True}, *shots, {"class": "DepictionSeparatorView"},
                 {"class": "DepictionTableTextView", "title": version, "text": p["version"]}]
        if p["author"]:
            views.append({"class": "DepictionTableTextView", "title": author, "text": p["author"]})
        views.append({"class": "DepictionTableButtonView", "title": FEEDBACK_TITLE,
                      "action": FEEDBACK_URL + p["id"], "openExternal": True})
        if is_own(p["id"]):
            views.append({"class": "DepictionMarkdownView", "markdown": copyright_view(p["id"])[0 if name == "English" else 1], "useSpacing": True})
        views.append({"class": "DepictionTableButtonView", "title": SUPPORT_TITLE,
                      "action": SUPPORT_URL, "openExternal": True})
        return {"tabname": name, "class": "DepictionStackView", "views": views}
    return {"minVersion": "0.1", "class": "DepictionTabView", "tintColor": "#0B4FD0",
            "tabs": [tab("עברית", p["he"], "גרסה", "יוצר"), tab("English", p["en"], "Version", "Author")]}

def add_feedback(path, pid):
    """Adds a feedback button to a hand-made depiction (build output only; the source file is kept as is)."""
    try:
        d = json.load(open(path, encoding="utf-8"))
    except (OSError, ValueError):
        return
    btn = {"class": "DepictionTableButtonView", "title": FEEDBACK_TITLE, "action": FEEDBACK_URL + pid, "openExternal": True}
    stacks = [t for t in d.get("tabs", []) if isinstance(t, dict)] if d.get("class") == "DepictionTabView" else [d]
    for st in stacks:
        views = st.get("views")
        if st.get("class") == "DepictionStackView" and isinstance(views, list) and not any(isinstance(x, dict) and x.get("action", "").startswith(FEEDBACK_URL) for x in views):
            views.append(dict(btn))
            if is_own(pid):
                views.append({"class": "DepictionMarkdownView", "markdown": copyright_view(pid)[1 if st.get("tabname") in ("עברית", "Hebrew") else 0], "useSpacing": True})
    json.dump(d, open(path, "w", encoding="utf-8"), ensure_ascii=False)

def main():
    blocks = [b for b in open("Packages", encoding="utf-8").read().strip().split("\n\n") if field(b, "Package")]
    if not blocks:
        sys.exit("Packages is empty")
    for folder in ("p", "depictions/auto"):
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder)

    packages, out = {}, []
    for b in blocks:
        pid = field(b, "Package")
        c = CATALOG.get(pid, {})
        name = field(b, "Name") or pid
        text = " ".join(field(b, "Description").split())
        group = c.get("group") or {"Localization": "hebrew", "Utilities": "apps"}.get(field(b, "Section"), "tweaks")
        if group in SECTIONS:                        # the category in Sileo, without touching the .deb
            b = re.sub(r"^Section:.*$", "Section: " + SECTIONS[group], b, flags=re.M)
        kind = {"iphoneos-arm64": "Rootless", "iphoneos-arm": "Rootful"}.get(field(b, "Architecture"), field(b, "Architecture"))
        icon = field(b, "Icon")
        if not icon:
            local = f"icons/{pid}.png"
            if not os.path.exists(local):
                local = "icons/default-hebrew.png" if group == "hebrew" else "icons/default.png"
            icon = BASE + local
            b += "\nIcon: " + icon
        file = icon.removeprefix(BASE).split("?")[0]
        if icon.startswith(BASE) and os.path.exists(file):   # Sileo keeps icons by address: a new picture gets a new one
            icon = BASE + file + "?v=" + hashlib.md5(open(file, "rb").read()).hexdigest()[:8]
            b = re.sub(r"^Icon:.*$", "Icon: " + icon, b, flags=re.M)
        ios = re.search(r"firmware \(>= ([\d.]+)\)", field(b, "Depends"))
        local = icon.removeprefix(BASE)
        p = packages.setdefault(pid, dict(id=pid, name=name, title=c.get("title", name), group=group, en=c.get("en", text), he=c.get("he", text),
            version=field(b, "Version"), author=re.sub(r"\s*<.*>", "", field(b, "Author")).replace("OmriRepo", "Omri Guez"),
            ios=ios.group(1) if ios else "", size=int(field(b, "Size") or 0), og=icon, icon=local,
            icon_page=local if local.startswith("http") else "../" + local, kinds=[], files=[]))
        p["kinds"].append(kind)
        p["files"].append((kind, field(b, "Filename")))
        own = field(b, "SileoDepiction")
        if own.startswith(BASE + "depictions/") and "/auto/" not in own:
            add_feedback(own.removeprefix(BASE), pid)
        if not field(b, "SileoDepiction"):
            json.dump(sileo_page(p), open(f"depictions/auto/{pid}.json", "w", encoding="utf-8"), ensure_ascii=False)
            b += f"\nSileoDepiction: {BASE}depictions/auto/{pid}.json"
        if not field(b, "Depiction"):
            b += f"\nDepiction: {BASE}p/{pid}.html"
        out.append(b)

    mine = ("com.omri.onlinetranslator", "com.omri.nometaupdatealert")
    items = sorted(packages.values(), key=lambda p: (p["id"] not in mine, p["title"].lower()))
    for p in items:
        open(f'p/{p["id"]}.html', "w", encoding="utf-8").write(install_page(p))
    open("index.html", "w", encoding="utf-8").write(home(items))
    open("Packages", "w", encoding="utf-8").write("\n\n".join(out) + "\n\n")

    banner = lambda f, title, **target: {"url": f"{BASE}banners/{f}.png", "title": title, "displayText": False, "hideShadow": True, "repoName": "Omri's Repository", **target}
    json.dump({"class": "FeaturedBannersView", "itemSize": "{290, 150}", "itemCornerRadius": 14, "banners": [
        banner("onlinetranslator", "OnlineTranslator", package="com.omri.onlinetranslator"),
        banner("nometaupdatealert", "NoMetaUpdateAlert", package="com.omri.nometaupdatealert"),
        banner("hebrew", "תרגומים לעברית", packages=[p["id"] for p in items if p["group"] == "hebrew"], controllerName="תרגומים לעברית")]},
        open("sileo-featured.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(len(items), "packages;", "not in catalog:", [p["id"] for p in items if p["id"] not in CATALOG] or "none")

main()
