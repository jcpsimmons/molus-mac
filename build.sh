#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
build_dir="$PWD/build"
mkdir -p "$build_dir"
stage=$(mktemp -d "$build_dir/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

name='Studio Lights.app'
app="$stage/$name"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
fi
/usr/bin/plutil -lint "$app/Contents/Info.plist"

xcrun --sdk macosx swiftc -parse-as-library -O -swift-version 5 \
    -target "$(uname -m)-apple-macos13.0" \
    -module-name MolusRemote -module-cache-path "$build_dir/ModuleCache" \
    Sources/*.swift -o "$app/Contents/MacOS/MolusRemote"

/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"

destination="$build_dir/$name"
if [[ -e "$destination" ]]; then
    mv "$destination" "$stage/previous.app"
fi
if ! mv "$app" "$destination"; then
    if [[ -e "$stage/previous.app" ]]; then
        mv "$stage/previous.app" "$destination"
    fi
    exit 1
fi
printf 'Built %s\n' "$destination"
