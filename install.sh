#!/bin/sh
# Builds OptR, installs it in /Applications and starts it.
# On its first run from /Applications, OptR turns on Launch at Login.
# Usage: ./install.sh
set -e
cd "$(dirname "$0")"

./build.sh

pkill -x OptR 2>/dev/null || true
rm -rf /Applications/OptR.app
cp -R build/OptR.app /Applications/OptR.app
open /Applications/OptR.app

echo "Installed /Applications/OptR.app. Press Option+R to run a command."
