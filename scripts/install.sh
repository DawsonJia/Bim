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
# The input menu, the switcher and the indicator at the caret keep the first icon they loaded.
# macOS starts them again when they are needed. The indicator does not quit for a plain killall.
killall -KILL TextInputMenuAgent TextInputSwitcher CursorUIViewService 2>/dev/null || true
