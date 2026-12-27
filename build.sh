#!/bin/sh
# Usage: ./build.sh [install]
set -eu
cd "$(dirname "$0")"
app=build/Wipedown.app

rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp AppIcon.icns "$app/Contents/Resources/"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" main.swift \
    -o "$app/Contents/MacOS/Wipedown"

# macOS ties the Accessibility permission to the signature. An ad hoc signature
# changes on every build, so a real identity is used when there is one.
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
    awk '/Apple Development/ { print $2; exit }')}
codesign --force --sign "${identity:--}" "$app"
"$app/Contents/MacOS/Wipedown" --self-test

if [ "${1:-}" = install ]; then
    rm -rf /Applications/Wipedown.app
    cp -R "$app" /Applications/
    echo "Installed /Applications/Wipedown.app"
fi
