#!/usr/bin/env python3
"""Counts package downloads with GitHub Releases and shows them. Runs in GitHub Actions only.

GitHub Pages has no statistics, so every .deb is also an asset of the release "packages", and the
package index sends Sileo and Zebra there. GitHub counts each asset; no data about users is collected.
Never delete assets of that release: their counts go with them.

Changes only the files that are about to be deployed, nothing is committed.
"""
import glob, json, os, re, shutil, subprocess, tempfile

REPO = os.environ["GITHUB_REPOSITORY"]
OWNER, NAME = REPO.split("/")
PAGES = f"https://{OWNER.lower()}.github.io/{NAME}/"
TAG = "packages"

def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout

def assets():
    release = json.loads(gh("api", f"repos/{REPO}/releases/tags/{TAG}"))
    pages = json.loads(gh("api", "--paginate", "--slurp", f"repos/{REPO}/releases/{release['id']}/assets?per_page=100"))
    return {a["name"]: a for page in pages for a in page if a["state"] == "uploaded"}

def field(block, name):
    m = re.search(rf"^{name}: *(.*)$", block, re.M | re.I)
    return m.group(1).strip() if m else ""

def asset_name(block):
    return "_".join(field(block, k) for k in ("Package", "Version", "Architecture")).replace(":", ".") + ".deb"

def upload_missing(blocks, present):
    with tempfile.TemporaryDirectory() as folder:
        for b in blocks:
            if asset_name(b) in present:
                continue
            path = os.path.join(folder, asset_name(b))
            shutil.copy(field(b, "Filename"), path)
            try:
                gh("release", "upload", TAG, path, "-R", REPO)
                print("uploaded", asset_name(b))
            except subprocess.CalledProcessError as e:      # served from Pages instead, uncounted
                print("::warning::could not upload", asset_name(b), e.stderr.strip())

def rows(count, title):
    return [{"class": "DepictionTableTextView", "title": title, "text": f"{count:,}"}, {"class": "DepictionSeparatorView"}]

def add_to_page(path, count):
    page = json.load(open(path, encoding="utf-8"))
    tabs = page["tabs"]
    languages = [t for t in tabs if t["tabname"] in ("עברית", "English")]
    for tab in languages or tabs[:1]:
        tab["views"][:0] = rows(count, "הורדות" if tab["tabname"] == "עברית" else "Downloads")
    json.dump(page, open(path, "w", encoding="utf-8"), ensure_ascii=False)

def make_page(path, block, count):
    text = re.search(r"^Description: *(.*(?:\n[ \t].*)*)", block, re.M)
    text = "\n\n".join(l.strip() for l in text.group(1).split("\n")) if text else ""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    json.dump({"minVersion": "0.1", "class": "DepictionTabView", "tabs": [{
        "tabname": "Details", "class": "DepictionStackView", "views": rows(count, "Downloads") + [
            {"class": "DepictionMarkdownView", "markdown": text, "useSpacing": True},
            {"class": "DepictionSeparatorView"},
            {"class": "DepictionTableTextView", "title": "Version", "text": field(block, "Version")},
            {"class": "DepictionTableTextView", "title": "Author", "text": field(block, "Author") or field(block, "Maintainer")}]}]},
        open(path, "w", encoding="utf-8"), ensure_ascii=False)

def main():
    blocks = open("Packages", encoding="utf-8").read().strip().split("\n\n")
    try:
        have = assets()
    except subprocess.CalledProcessError:
        gh("release", "create", TAG, "-R", REPO, "--latest=false", "--title", "Package files",
           "--notes", "Files that Sileo and Zebra download. Do not delete: the download counts are kept here.")
        have = {}
    upload_missing(blocks, have)
    have = assets()

    counts = {}
    for name, a in have.items():        # all versions together
        counts[name.split("_")[0]] = counts.get(name.split("_")[0], 0) + a["download_count"]

    out, done = [], set()
    for b in blocks:
        package, a = field(b, "Package"), have.get(asset_name(b))
        count = counts.get(package, 0)
        # A different file under the same name would fail to install, so compare the hash first.
        if a and a.get("digest") == "sha256:" + field(b, "SHA256"):
            b = re.sub(r"^Filename: .*$", lambda _: "Filename: " + a["browser_download_url"], b, flags=re.M)
        else:
            print("::warning::not counted, served from Pages:", asset_name(b))
        url = field(b, "SileoDepiction")
        if not url:
            path = f"depictions/auto/{package}.json"
            make_page(path, b, count)
            b += f"\nSileoDepiction: {PAGES}{path}"
        elif url.startswith(PAGES) and url not in done:
            path = url[len(PAGES):]
            if os.path.exists(path):
                add_to_page(path, count)
        done.add(url)
        out.append(b)
    open("Packages", "w", encoding="utf-8").write("\n\n".join(out) + "\n\n")
    json.dump(counts, open("downloads.json", "w"), indent=1, sort_keys=True)
    print(sum(counts.values()), "downloads in total")

if __name__ == "__main__":
    main()
