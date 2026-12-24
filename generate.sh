#!/bin/bash
# Rebuilds the package index and the website list locally.
# GitHub Actions does the same on every push, so this is only for testing.
# Requires: dpkg-dev, python3
set -e
cd "$(dirname "$0")"
dpkg-scanpackages debs /dev/null > Packages
dpkg-scanpackages debs-rootful /dev/null >> Packages
gzip -k -f Packages
bzip2 -k -f Packages
python3 tools/build_site.py
