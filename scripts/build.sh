#!/bin/zsh
# Builds .build/bim.app.
set -euo pipefail
cd "${0:A:h:h}"

readonly app=".build/bim.app"

swift build -c release --product bim

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/bim" "$app/Contents/MacOS/bim"
ditto Resources "$app/Contents/Resources"
mv "$app/Contents/Resources/Info.plist" "$app/Contents/Info.plist"
# Ad-hoc, which needs no certificate. The linker signs only the executable, this seals the bundle.
# TODO(security): sign with Developer ID and notarize before distributing a built app.
codesign --force --sign - "$app"
codesign --verify --strict "$app"
print "built $app"
