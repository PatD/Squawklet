#!/bin/bash
# Double-click to build Squawklet on this Mac, put it in Applications and open it.
set -euo pipefail
cd "$(dirname "$0")"
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Squawklet needs Apple's free command line tools. Follow the prompt, then double-click this again."
  xcode-select --install
  exit 1
fi
./scripts/build-app.sh
osascript -e 'tell application id "io.github.squawklet" to quit' >/dev/null 2>&1 || true
rm -rf "/Applications/Squawklet.app"
cp -R dist/Squawklet.app /Applications/
open /Applications/Squawklet.app
echo "Done. Look for the plane in your menu bar."
