#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

swift build -c release
bin_dir=$(swift build -c release --show-bin-path)
app_dir="$PWD/.build/OpenSkyDive.app"
staging=$(mktemp -d "$PWD/.build/openskydive-package.XXXXXX")
trap 'rm -rf "$staging"' EXIT
bundle="$staging/OpenSkyDive.app"
mkdir -p "$bundle/Contents/MacOS"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
cp "$bin_dir/OpenSkyDive" "$bundle/Contents/MacOS/OpenSkyDive"
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
rm -rf "$app_dir"
mv "$bundle" "$app_dir"
printf '\nBuilt %s\n' "$app_dir"
