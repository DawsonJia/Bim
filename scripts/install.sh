#!/bin/zsh
# Builds bim and installs it for the current user. Run it again to update.
set -euo pipefail

readonly root="${0:A:h:h}"
readonly target="$HOME/Library/Input Methods/bim.app"

"$root/scripts/build.sh"
mkdir -p "${target:h}"
rm -rf "$target"
ditto "$root/.build/bim.app" "$target"
"$target/Contents/MacOS/bim" --install
# The input menu keeps the icons it loaded at login. macOS restarts it at once.
killall TextInputMenuAgent 2>/dev/null || true
