#!/bin/bash
# omrirepo — part of omrirepo by Omri Guez.
# Copyright (c) 2026 Omri Guez. All rights reserved.
# Source-available: no redistribution or republishing without written
# permission; credit to Omri Guez must be retained. See LICENSE.

# Rebuilds the package index and the website list locally.
# GitHub Actions does the same on every push, so this is only for testing.
# Requires: dpkg-dev, python3
set -e
cd "$(dirname "$0")"
dpkg-scanpackages debs /dev/null > Packages
dpkg-scanpackages debs-rootful /dev/null >> Packages
python3 tools/build_site.py
gzip -k -f Packages
bzip2 -k -f Packages
