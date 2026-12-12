#!/bin/sh
# Builds OptR and packages it for download: dist/OptR-<version>.dmg, the zip
# the one-line installer fetches (dist/OptR.zip) and the installer itself.
# Usage: VERSION=1.1.0 ./package.sh
set -e
cd "$(dirname "$0")"

VERSION="${VERSION:-1.1.0}"
export VERSION
./build.sh

rm -rf dist
mkdir -p dist

# Zip (keeps the code signature and bundle attributes intact).
ditto -c -k --keepParent build/OptR.app "dist/OptR-$VERSION.zip"
cp "dist/OptR-$VERSION.zip" dist/OptR.zip
cp scripts/install.sh dist/install.sh

# Disk image with a shortcut to /Applications to drag onto.
STAGING="$(mktemp -d)"
cp -R build/OptR.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "OptR" -srcfolder "$STAGING" -ov -format UDZO "dist/OptR-$VERSION.dmg" >/dev/null
rm -rf "$STAGING"

ls -lh dist
