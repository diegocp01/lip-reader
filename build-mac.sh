#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .cache/swift .cache/Hush.iconset
stage=$(mktemp -d "$PWD/.cache/hush-build.XXXXXXXX")
app="$stage/Hush.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp mac/Info.plist "$app/Info.plist"
plutil -insert HushCredentialsPath -string "$PWD/.env.local" "$app/Info.plist"
swift -module-cache-path "$PWD/.cache/swift" mac/tools/icon.swift
iconutil -c icns .cache/Hush.iconset -o "$app/Resources/Hush.icns"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$PWD/.cache/swift" -parse-as-library -O mac/*.swift -o "$app/MacOS/Hush"
codesign --force -s - --timestamp=none "$stage/Hush.app"
codesign --verify --strict "$stage/Hush.app"
if [[ -d Hush.app ]]; then mv Hush.app "$stage/previous.bundle"; fi
mv "$stage/Hush.app" Hush.app
