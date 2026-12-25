#!/bin/bash
# omrirepo — part of omrirepo by Omri Guez.
# Copyright (c) 2026 Omri Guez. All rights reserved.
# Source-available: no redistribution or republishing without written
# permission; credit to Omri Guez must be retained. See LICENSE.

# Builds a blocker that uses src/noadscore on Linux: SDK=<iPhoneOS.sdk> tools/build_noads.sh <folder in src>
set -e
cd "$(dirname "$0")/.."; mkdir -p debs; d=$1; S=src/$d; f() { sed -n "s/^$1: //p" $S/control; }
N=$(f Name) V=$(f Version) O=$(mktemp -d); L=$O/root/var/jb/Library/MobileSubstrate/DynamicLibraries; mkdir -p $L $O/root/DEBIAN
D=(-target arm64-apple-ios14.0 -isysroot "$SDK" -Os -Wall -Wextra -Werror "-DNA_NAME=\"$N\"" "-DNA_VERSION=\"$V\"")
for x in src/noadscore/Core.m $S/Tweak.m; do clang "${D[@]}" -fobjc-arc -c $x -o $O/$(basename $x).o; done
for x in Match Guard; do clang "${D[@]}" -c src/noadscore/$x.c -o $O/$x.o; done
ld64.lld-18 -arch arm64 -platform_version ios 14.0 16.5 -syslibroot "$SDK" -dylib -dead_strip -x -adhoc_codesign -install_name @rpath/$N.dylib \
  -o $O/a.dylib $O/*.o -framework UIKit -framework QuartzCore -framework Foundation -framework CoreFoundation -lobjc -lSystem
python3 tools/sign_adhoc.py $O/a.dylib $L/$N.dylib $N.dylib; chmod 755 $L/$N.dylib; install -m644 $S/$N.plist $L/
{ sed 's/^Architecture:.*/Architecture: iphoneos-arm64/' $S/control; echo "Installed-Size: $(du -sk $O/root/var | cut -f1)"; } > $O/root/DEBIAN/control
chmod -R go+rX $O/root; dpkg-deb -Zgzip --root-owner-group -b $O/root debs/$(f Package)_${V}_iphoneos-arm64.deb
rm -r $O
