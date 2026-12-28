#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=../dist/PocketPaw.app
contents="$app/Contents"
exe="$contents/MacOS/PocketPaw"
tmp=$(mktemp -d "./.PocketPawVerify.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
bash build.sh
codesign --verify --deep --strict --verbose=2 "$app"
test "$(lipo -archs "$exe")" = arm64
otool -l "$exe" | grep -E 'minos 14\.0($|\.0$)'
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$contents/Info.plist"; }
test "$(plist CFBundleName)" = PocketPaw
test "$(plist CFBundleExecutable)" = PocketPaw
test "$(plist CFBundleDisplayName)" = PocketPaw
test "$(plist CFBundleShortVersionString)" = 2.3.0
test "$(plist CFBundleVersion)" = 3
test -n "$(plist NSCameraUsageDescription)"
test "$(plist LSUIElement)" = true
test "$(plist CFBundleIdentifier)" = com.pocketpaw.macos
test "$(plist LSMinimumSystemVersion)" = 14.0
test -s "$contents/Resources/AppIcon.icns"
sips -g pixelWidth "$contents/Resources/AppIcon.icns" | grep 'pixelWidth: 1024'
for name in idle happy eat curious sleep paw walk1 walk2 walk3 walk_body walk_tail walk_leg_bf walk_leg_ff walk_leg_bn walk_leg_fn; do
    cmp "../assets/cutout/$name.png" "$contents/Resources/$name.png"
done
"$exe" --qa-render "$tmp/qa"
for name in 01-idle 02-hover-capsule 03-petting-happy 04-feed-ball 05-work-bongo 06-sleep-night 07-curious-shades 08-walk-stride; do
    file "$tmp/qa/macos-$name.png" | grep 'PNG image data, 680 x 760'
done
file "$tmp/qa/macos-09-mini-size.png" | grep "PNG image data, 472 x 472"
file "$tmp/qa/macos-10-walk-cycle-strip.png" | grep "PNG image data, 4096 x 640"
file "$tmp/qa/监工面板.png" | grep "PNG image data, 872 x 1172"
file "$tmp/qa/提醒预览.png" | grep "PNG image data, 688 x 772"

for name in snow snowball parachute blossom firefly leaf rain; do
    file "$tmp/qa/season-$name.png" | grep 'PNG image data, 1040 x 760'
done
