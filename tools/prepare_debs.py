#!/usr/bin/env python3
# omrirepo — part of omrirepo by Omri Guez.
# Copyright (c) 2026 Omri Guez. All rights reserved. See LICENSE.
"""Runs in CI before the index is built; nothing here is committed.

1. Puts a copyright notice inside every package that Omri Guez made (his tweaks and Hebrew translations),
   at <prefix>/usr/share/doc/<package>/copyright.
2. Makes a rootful twin (Architecture iphoneos-arm, files in the normal places) of every rootless package that
   has none yet, so that iOS 14 and up jailbreaks (checkra1n, unc0ver, Taurine, Odyssey, palera1n rootful) can install it too.
   A package that has native code with the /var/jb prefix compiled in cannot be converted, and is skipped (and reported).
"""
import glob, os, re, shutil, subprocess, sys, tempfile

OWN_EXTRA = {"com.guez.pantherbypass"}
NOTICE = """Package: {pkg}
Copyright: (c) 2026 Omri Guez (Korel2000). All rights reserved.
Source: https://github.com/Korel2000/omrirepo

This package is the work of Omri Guez: {what}.
Without written permission from Omri Guez you may not upload it to another repository,
publish it elsewhere, publish changed or renamed versions of it, or remove the author's name.
You may install it for your own use. See https://github.com/Korel2000/omrirepo/blob/main/COPYRIGHT.md

Apps, tweaks, original texts and product names that this package relates to belong to their owners
and stay under their own terms.

--- עברית ---
(c) 2026 עומרי גז (Korel2000). כל הזכויות שמורות.
חבילה זו היא יצירה של עומרי גז. בלי אישור בכתב ממנו אסור להעלות אותה לסורס אחר,
לפרסם אותה במקום אחר, לפרסם גרסאות ששונו או שהשם שלהן הוחלף, או להסיר את שם היוצר.
מותר להתקין אותה לשימוש אישי.
אפליקציות, טוויקים, טקסטים מקוריים ושמות מוצרים שהחבילה קשורה אליהם שייכים לבעליהם.
"""

def run(*a, **k):
    return subprocess.run(a, check=True, capture_output=True, text=True, **k).stdout

def field(ctrl, name):
    m = re.search(rf"^{name}: *(.*)$", ctrl, re.M | re.I)
    return m.group(1).strip() if m else ""

def is_own(pkg):
    return pkg in OWN_EXTRA or pkg.startswith("com.omri.") or "hebrew" in pkg or "he-locale" in pkg

def what(pkg):
    return "a Hebrew translation (the translated texts)" if ("hebrew" in pkg or "he-locale" in pkg) else "a tweak and its source code"

def build(tree, out):
    # Same input, same bytes: the package must have the same size and hash in every deployment of the repository,
    # otherwise a phone that still holds an older Packages file stalls on the download.
    env = dict(os.environ, SOURCE_DATE_EPOCH="1798000000")
    subprocess.run(["dpkg-deb", "--root-owner-group", "-Zgzip", "-b", tree, out], check=True, capture_output=True, env=env)

def stamp(tree, pkg, prefix):
    d = os.path.join(tree, prefix.strip("/"), "usr/share/doc", pkg)
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "copyright"), "w", encoding="utf-8").write(NOTICE.format(pkg=pkg, what=what(pkg)))

def to_rootful(tree):
    """Moves var/jb/* to the root and removes the prefix from scripts and text files. Returns a reason string if impossible."""
    jb = os.path.join(tree, "var", "jb")
    if not os.path.isdir(jb):
        return "no var/jb"
    for dp, _, fs in os.walk(tree):
        for f in fs:
            p = os.path.join(dp, f)
            if os.path.islink(p):
                continue
            data = open(p, "rb").read()
            if b"/var/jb" in data:
                if b"\0" in data:
                    return f"native code mentions /var/jb: {os.path.relpath(p, tree)}"
                open(p, "wb").write(data.replace(b"/var/jb", b""))
    for name in os.listdir(jb):
        dst = os.path.join(tree, name)
        if os.path.exists(dst):
            for dp, _, fs in os.walk(os.path.join(jb, name)):
                rel = os.path.relpath(dp, jb)
                os.makedirs(os.path.join(tree, rel), exist_ok=True)
                for f in fs:
                    shutil.move(os.path.join(dp, f), os.path.join(tree, rel, f))
        else:
            shutil.move(os.path.join(jb, name), dst)
    shutil.rmtree(jb)
    var = os.path.join(tree, "var")
    if os.path.isdir(var) and not os.listdir(var):
        os.rmdir(var)
    return ""

def main():
    os.makedirs("debs-rootful", exist_ok=True)
    have = set()
    for f in glob.glob("debs-rootful/*.deb"):
        have.add((field(run("dpkg-deb", "-f", f), "Package"), field(run("dpkg-deb", "-f", f), "Version")))
    stamped = twins = 0
    for deb in sorted(glob.glob("debs/*.deb")):
        ctrl = run("dpkg-deb", "-f", deb)
        pkg, ver = field(ctrl, "Package"), field(ctrl, "Version")
        own = is_own(pkg)
        want_twin = (pkg, ver) not in have and field(ctrl, "Architecture") == "iphoneos-arm64" and own
        if not own:
            continue
        with tempfile.TemporaryDirectory() as tmp:
            tree = os.path.join(tmp, "t")
            run("dpkg-deb", "-R", deb, tree)
            if want_twin:
                twin = os.path.join(tmp, "r")
                shutil.copytree(tree, twin, symlinks=True)
                why = to_rootful(twin)
                if why:
                    print("rootful twin skipped:", pkg, ver, "-", why)
                else:
                    cp = os.path.join(twin, "DEBIAN", "control")
                    c = open(cp, encoding="utf-8").read()
                    c = re.sub(r"^Architecture:.*$", "Architecture: iphoneos-arm", c, flags=re.M)
                    # a translation pack only copies texts into the app: it works on every iOS that has the app
                    if not os.path.isdir(os.path.join(twin, "Applications")) and not os.path.isdir(os.path.join(twin, "Library/MobileSubstrate")):
                        c = re.sub(r"firmware \(>= (1[5-9]|[2-9]\d)(\.\d+)*\)", "firmware (>= 14.0)", c)
                    open(cp, "w", encoding="utf-8").write(c)
                    stamp(twin, pkg, "")
                    build(twin, f"debs-rootful/{pkg}_{ver}_iphoneos-arm.deb")
                    twins += 1
            stamp(tree, pkg, "/var/jb")
            build(tree, deb)
            stamped += 1
    for deb in glob.glob("debs-rootful/*.deb"):          # rootful packages that were committed (built from source)
        ctrl = run("dpkg-deb", "-f", deb)
        pkg = field(ctrl, "Package")
        if is_own(pkg) and not os.path.exists(os.path.join(tempfile.gettempdir(), "x")):
            with tempfile.TemporaryDirectory() as tmp:
                tree = os.path.join(tmp, "t")
                run("dpkg-deb", "-R", deb, tree)
                if not os.path.exists(os.path.join(tree, "usr/share/doc", pkg, "copyright")):
                    stamp(tree, pkg, "")
                    build(tree, deb)
                    stamped += 1
    print(f"copyright notice in {stamped} packages; {twins} rootful packages made")

if __name__ == "__main__":
    main()
