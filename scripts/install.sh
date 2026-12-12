#!/bin/sh
# Installs or updates OptR from the latest GitHub release, without an admin
# password: it goes in ~/Applications.
#
#   curl -fsSL https://github.com/amitpatel393/Mac-OptR/releases/latest/download/install.sh | sh
#
# To remove OptR and its settings:
#
#   curl -fsSL https://github.com/amitpatel393/Mac-OptR/releases/latest/download/install.sh | sh -s -- --uninstall
set -e

REPO="amitpatel393/Mac-OptR"
BUNDLE_ID="io.github.amitpatel393.OptR"
DEST="$HOME/Applications"
APP="$DEST/OptR.app"

if [ "${1:-}" = "--uninstall" ]; then
    for app in "$APP" "/Applications/OptR.app"; do
        [ -x "$app/Contents/MacOS/OptR" ] && "$app/Contents/MacOS/OptR" --disable-login 2>/dev/null || true
    done
    pkill -x OptR 2>/dev/null || true
    rm -rf "$APP" 2>/dev/null || true
    rm -rf "/Applications/OptR.app" 2>/dev/null || true
    rm -rf "$HOME/Library/Application Support/OptR"
    defaults delete "$BUNDLE_ID" 2>/dev/null || true
    tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
    echo "OptR removed."
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading OptR…"
if ! curl -fsSL "https://github.com/$REPO/releases/latest/download/OptR.zip" -o "$TMP/OptR.zip"; then
    echo "Download failed. Check your internet connection, or whether your network blocks GitHub." >&2
    exit 1
fi
ditto -x -k "$TMP/OptR.zip" "$TMP"

echo "Installing to ~/Applications/OptR.app (no admin password needed)"
mkdir -p "$DEST"
pkill -x OptR 2>/dev/null || true
# macOS ties the Accessibility permission to how the app is signed. If this
# copy is signed differently from the one being replaced, the old entry no
# longer applies: clear it so OptR can ask again.
if [ -d "$APP" ]; then
    old_sig="$(codesign -dr - "$APP" 2>/dev/null | grep designated || true)"
    new_sig="$(codesign -dr - "$TMP/OptR.app" 2>/dev/null | grep designated || true)"
    if [ "$old_sig" != "$new_sig" ]; then
        tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
    fi
fi
rm -rf "$APP"
ditto "$TMP/OptR.app" "$APP"

echo "Starting OptR (it turns on Launch at Login the first time)"
if ! open "$APP"; then
    echo "macOS would not start OptR. Your Mac may only allow apps approved by your IT team." >&2
    exit 1
fi

sleep 2
if pgrep -x OptR >/dev/null; then
    echo "Done. Press Option+R."
    echo "macOS will ask you to allow OptR under Accessibility, for Option+D and the Dock options."
else
    echo "OptR didn't stay open. Your Mac may block apps that aren't signed by a registered" >&2
    echo "Apple developer; ask your IT team to allow OptR." >&2
    exit 1
fi
