#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"
export THEOS_PACKAGE_DIR=build
mkdir -p dist
chmod 0755 layout/DEBIAN/preinst roothide-repack.sh
make clean
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
ROOTLESS=$(ls -t build/*.deb | head -1)
test -n "$ROOTLESS"
cp "$ROOTLESS" dist/ScrollshotCC-rootless.deb
./roothide-repack.sh "$ROOTLESS" dist/ScrollshotCC-roothide.deb
printf 'Built packages:\n'
dpkg-deb -f dist/ScrollshotCC-rootless.deb Package Version Architecture
dpkg-deb -f dist/ScrollshotCC-roothide.deb Package Version Architecture
