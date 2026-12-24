#!/usr/bin/env python3
"""Rebuilds the package list in index.html from the Packages file."""
import html, json, os, re, sys

COLORS = {"Localization": "#a78bfa", "Tweaks": "#60a5fa", "Utilities": "#34d399"}
ARCH = {"iphoneos-arm64": "Rootless", "iphoneos-arm": "Rootful"}

# Written by tools/downloads.py; absent when building locally.
counts = json.load(open("downloads.json")) if os.path.exists("downloads.json") else None

def downloads(n):
    return f"{n:,} download" + ("" if n == 1 else "s")

packages = {}
for block in open("Packages", encoding="utf-8").read().strip().split("\n\n"):
    fields = dict(re.findall(r"^([A-Za-z0-9-]+): ?(.*)$", block, re.M))
    if "Package" not in fields:
        continue
    entry = packages.setdefault(fields["Package"], {**fields, "arches": []})
    entry["arches"].append(ARCH.get(fields["Architecture"], fields["Architecture"]))
if not packages:
    sys.exit("Packages is empty, index.html left unchanged")

def card(p):
    e, section = html.escape, p.get("Section", "Tweaks")
    color, name = COLORS.get(section, "#60a5fa"), p.get("Name", p["Package"])
    tags = "".join(f'<span class="tag">{e(a)}</span>' for a in p["arches"])
    count = "" if counts is None else f'<span class="ver">{downloads(counts.get(p["Package"], 0))}</span>'
    return f'''    <article class="pkg" data-sec="{e(section)}">
      <div class="pkg-glow" style="--g:{color}"></div>
      <div class="pkg-top">
        <div class="icon" style="--c:{color}"><span>{e(name[0].upper())}</span></div>
        <div class="pkg-info">
          <h3>{e(name)}</h3>
          <p class="desc">{e(p.get("Description", ""))}</p>
          <div class="row"><span class="free">Free</span><span class="ver">Version {e(p["Version"])}</span>{count}</div>
          <div class="tags"><span class="tag" style="--t:{color}">{e(section)}</span>{tags}</div>
        </div>
      </div>
    </article>'''

order = {"Tweaks": 0, "Utilities": 1, "Localization": 2}
items = sorted(packages.values(), key=lambda p: (order.get(p.get("Section"), 3), p.get("Name", "").lower()))
page = open("index.html", encoding="utf-8").read()
start = page.index('<div class="pkg-list" id="list">') + len('<div class="pkg-list" id="list">')
end = page.index("</div>\n  <footer>")
page = page[:start] + "\n" + "\n".join(map(card, items)) + "\n  " + page[end:]
page = re.sub(r"\d+ packages</span>", f"{len(items)} packages</span>", page)
if counts is not None:
    page = page.replace(f"{len(items)} packages</span>", f"{len(items)} packages</span>\n          <span class=\"pill\">{downloads(sum(counts.values()))}</span>")
page = re.sub(r'(<span id="count">)\d+', rf"\g<1>{len(items)}", page)
open("index.html", "w", encoding="utf-8").write(page)
print(len(items), "packages")
