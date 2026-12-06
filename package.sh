#!/bin/sh
# Builds OptR and packages it for download: dist/OptR-<version>.dmg and .zip.
# Usage: VERSION=1.0.0 ./package.sh
set -e
cd "$(dirname "$0")"

VERSION="${VERSION:-1.0.0}"
export VERSION
./build.sh

rm -rf dist
mkdir -p dist

# Zip (keeps the code signature and bundle attributes intact).
ditto -c -k --keepParent build/OptR.app "dist/OptR-$VERSION.zip"

# Disk image with a shortcut to /Applications to drag onto.
STAGING="$(mktemp -d)"
cp -R build/OptR.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "OptR" -srcfolder "$STAGING" -ov -format UDZO "dist/OptR-$VERSION.dmg" >/dev/null
rm -rf "$STAGING"

ls -lh dist
