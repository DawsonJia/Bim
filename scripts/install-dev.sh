#!/bin/zsh

set -euo pipefail

readonly script_directory="${0:A:h}"
readonly repository_root="${script_directory:h}"
readonly project_path="$repository_root/bim/bim.xcodeproj"
readonly helper_source="$script_directory/bim_devctl.swift"
readonly input_methods_directory="${HOME:?}/Library/Input Methods"
readonly target_app="$input_methods_directory/bim.app"
readonly bundle_identifier="me.dawnera.inputmethod.bim"
readonly connection_name="${bundle_identifier}_Connection"
readonly lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

die() {
    print -u2 "error: $*"
    exit 1
}

restart_input_services() {
    /usr/bin/killall TextInputMenuAgent >/dev/null 2>&1 || true
    /usr/bin/killall imklaunchagent >/dev/null 2>&1 || true
}

registered_bim_apps() {
    "$lsregister" -dump 2>/dev/null | /usr/bin/awk -v wanted_id="$bundle_identifier" '
        /^path:/ {
            sub(/^path:[[:space:]]*/, "")
            sub(/[[:space:]]+\(0x[[:xdigit:]]+\)$/, "")
            bundle_path = $0
            next
        }
        /^identifier:/ {
            sub(/^identifier:[[:space:]]*/, "")
            if ($0 == wanted_id && bundle_path != "") print bundle_path
            bundle_path = ""
        }
    ' | /usr/bin/sort -u
}

unregister_bim_apps_except() {
    local kept_app="$1"

    while IFS= read -r registered_app; do
        [[ -n "$registered_app" && "$registered_app" != "$kept_app" ]] || continue
        "$lsregister" -u "$registered_app" >/dev/null 2>&1 || true
    done < <(registered_bim_apps)
}

validate_app() {
    local app_bundle="$1"
    local app_plist="$app_bundle/Contents/Info.plist"

    [[ -f "$app_plist" ]] || die "$app_bundle has no Info.plist"
    /usr/bin/plutil -lint "$app_plist" >/dev/null
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app_plist")" == "$bundle_identifier" ]] || \
        die "$app_bundle has the wrong bundle identifier"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :InputMethodConnectionName' "$app_plist")" == "$connection_name" ]] || \
        die "$app_bundle has the wrong InputMethodKit connection"
    /usr/bin/codesign --verify --deep --strict "$app_bundle"
}

[[ -x "$lsregister" ]] || die "LaunchServices registration tool was not found"
[[ -f "$project_path/project.pbxproj" ]] || die "Xcode project was not found"
[[ -f "$helper_source" ]] || die "input source helper was not found"

/bin/mkdir -p "$input_methods_directory"
[[ -d "$input_methods_directory" && ! -L "$input_methods_directory" ]] || \
    die "input method directory is not a regular directory"

temporary_root="${TMPDIR:-/tmp}"
work_directory="$(/usr/bin/mktemp -d "${temporary_root%/}/bim-install.XXXXXX")"
readonly work_directory
readonly backup_app="$work_directory/bim.backup.app"
readonly failed_app="$work_directory/bim.failed.app"
readonly helper="$work_directory/bim-devctl"
readonly source_app="$work_directory/DerivedData/Build/Products/Release/bim.app"
readonly staged_app="$input_methods_directory/.bim.installing.${work_directory:t}.app"

had_previous_installation=false
replacement_started=false
installation_complete=false

cleanup() {
    local exit_code=$?
    trap - EXIT
    set +e

    if [[ "$installation_complete" != true ]]; then
        "$lsregister" -u "$source_app" >/dev/null 2>&1 || true
        "$lsregister" -u "$staged_app" >/dev/null 2>&1 || true
        if [[ -e "$staged_app" || -L "$staged_app" ]]; then
            /bin/mv "$staged_app" "$work_directory/bim.staged-failed.app"
        fi
        if [[ "$replacement_started" == true ]]; then
            /usr/bin/killall bim >/dev/null 2>&1 || true
            "$lsregister" -u "$target_app" >/dev/null 2>&1 || true
            if [[ -e "$target_app" || -L "$target_app" ]]; then
                /bin/mv "$target_app" "$failed_app"
            fi
            if [[ "$had_previous_installation" == true && -d "$backup_app" ]]; then
                /bin/mv "$backup_app" "$target_app"
                "$lsregister" -f -R -trusted "$target_app" >/dev/null 2>&1 || true
                "$helper" register "$target_app" >/dev/null 2>&1 || true
            fi
        fi
        restart_input_services
    fi

    /bin/rm -rf "$work_directory"
    exit "$exit_code"
}
trap cleanup EXIT

print "Compiling the input source registration helper..."
/usr/bin/xcrun swiftc -O "$helper_source" -o "$helper"

print "Building bim..."
/usr/bin/xcodebuild \
    -quiet \
    -project "$project_path" \
    -scheme bim \
    -configuration Release \
    -derivedDataPath "$work_directory/DerivedData" \
    build
validate_app "$source_app"
"$lsregister" -u "$source_app" >/dev/null 2>&1 || true

print "Staging the verified app..."
[[ ! -e "$staged_app" && ! -L "$staged_app" ]] || die "staging path already exists: $staged_app"
/usr/bin/ditto "$source_app" "$staged_app"
validate_app "$staged_app"

print "Replacing the previous input method and removing stale registrations..."
/usr/bin/killall bim >/dev/null 2>&1 || true
if [[ -e "$target_app" || -L "$target_app" ]]; then
    [[ -d "$target_app" && ! -L "$target_app" ]] || \
        die "$target_app is not a regular app bundle"
    /bin/mv "$target_app" "$backup_app"
    had_previous_installation=true
fi
replacement_started=true

unregister_bim_apps_except ""
"$lsregister" -u "$staged_app" >/dev/null 2>&1 || true
/bin/mv "$staged_app" "$target_app"
validate_app "$target_app"

print "Registering the final bundle and refreshing text input services..."
"$lsregister" -f -R -trusted "$target_app"
"$helper" register "$target_app"
restart_input_services

/usr/bin/open -gj "$target_app"
connection_ready=false
for _ in {1..40}; do
    if "$helper" port >/dev/null 2>&1; then
        connection_ready=true
        break
    fi
    /bin/sleep 0.25
done
[[ "$connection_ready" == true ]] || die "bim started without registering its InputMethodKit connection"

unregister_bim_apps_except "$target_app"
"$lsregister" -f -R -trusted "$target_app"
while IFS= read -r registered_app; do
    [[ "$registered_app" == "$target_app" ]] || \
        die "a stale LaunchServices registration remains at $registered_app"
done < <(registered_bim_apps)

installation_complete=true
if "$helper" verify >/dev/null 2>&1; then
    print "Installed successfully. No logout is required; select bim from the input menu and type ha."
else
    /usr/bin/open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension" >/dev/null 2>&1 || true
    print "Installed and registered successfully."
    print "macOS still requires one explicit enable: add bim in Keyboard > Text Input, then type ha."
    print "No logout is required."
fi
