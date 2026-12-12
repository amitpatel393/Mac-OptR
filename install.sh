#!/bin/sh
# Builds OptR from source, installs it and starts it.
# Goes in /Applications when you can write there, otherwise ~/Applications
# (no admin password needed). On its first run OptR turns on Launch at Login.
# Usage: ./install.sh
set -e
cd "$(dirname "$0")"

./build.sh

if [ -w /Applications ]; then DEST=/Applications; else DEST="$HOME/Applications"; fi
mkdir -p "$DEST"

pkill -x OptR 2>/dev/null || true
rm -rf "$DEST/OptR.app"
cp -R build/OptR.app "$DEST/OptR.app"
open "$DEST/OptR.app"

echo "Installed $DEST/OptR.app. Press Option+R to run a command."
