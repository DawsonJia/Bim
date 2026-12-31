#!/bin/zsh
# Builds and signs .build/bim.app.
set -euo pipefail
cd "${0:A:h:h}"

# The individual Apple Developer team that signs every personal project.
readonly team="${BIM_TEAM:-DJF2V9SYLV}"
readonly app=".build/bim.app"

# Certificates name their team in the subject's OU, which find-identity does not print.
signing_identity() {
    local fingerprint
    for fingerprint in $(security find-identity -v -p codesigning | awk '!/REVOKED/ && /^ *[0-9]+\)/ { print $2 }'); do
        if security find-certificate -a -Z -p \
            | awk -v wanted="$fingerprint" '
                /^SHA-1 hash:/ { found = ($3 == wanted) }
                found && /BEGIN CERTIFICATE/ { inside = 1 }
                inside { print }
                inside && /END CERTIFICATE/ { exit }' \
            | openssl x509 -noout -subject | grep -q "OU *= *$team"
        then
            print "$fingerprint"
            return
        fi
    done
    print -u2 "error: no valid code signing certificate for team $team"
    return 1
}

identity="$(signing_identity)"
swift build -c release --product bim

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/bim" "$app/Contents/MacOS/bim"
ditto Resources "$app/Contents/Resources"
mv "$app/Contents/Resources/Info.plist" "$app/Contents/Info.plist"
# TODO(security): sign with Developer ID and notarize before distributing to other Macs.
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
print "built $app"
