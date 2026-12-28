#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "./.PocketPawTests.XXXXXXXX")
export TMPDIR="$tmp/"
trap 'rm -rf "$tmp"' EXIT
swiftc -module-cache-path "$tmp/modules" -target arm64-apple-macosx14.0 \
    Sources/Posture.swift Tests/PostureChecks.swift -o "$tmp/posture"
"$tmp/posture"
if [[ ${POCKETPAW_USE_BUNDLED_RESOURCES:-0} == 1 ]]; then
    resources="../dist/PocketPaw.app/Contents/Resources"
else
    resources="$tmp/cutout"
    mkdir "$resources"
    cp -X ../assets/cutout/{idle,happy,eat,curious,sleep,paw,walk3}.png "$resources/"
    swift -module-cache-path "$tmp/modules" ../scripts/rig_walk.swift "$resources"
fi
swiftc -module-cache-path "$tmp/modules" -target arm64-apple-macosx14.0 \
    Sources/{Models,Gait,Artwork}.swift Tests/Preferences.swift -o "$tmp/preferences"
"$tmp/preferences"
for part in body tail leg_bf leg_ff leg_bn leg_fn; do
    file "$resources/walk_$part.png" | grep "PNG image data, 540 x 640.*RGBA"
done
swiftc -module-cache-path "$tmp/modules" -target arm64-apple-macosx14.0 \
  Sources/{Models,Gait,Motion,SystemHooks,Artwork,Effects,PetPanel,PetStageView,QA,SoundEngine,CustomPetImporter,AppDelegate,Menu}.swift \
  Sources/{Camera,Dashboard,MonitorQA,Posture,ReminderOverlay,Supervisor}.swift \
  Sources/{Platforms,Seasons,WeatherOverlay}.swift Tests/{Behavior,MonitorChecks,SeasonChecks}.swift -o "$tmp/check"
"$tmp/check" "$tmp/qa" "$resources"
test "$(find "$tmp/qa" -name "macos-*.png" | wc -l)" -eq 10
file "$tmp/qa/macos-08-walk-stride.png" | grep "PNG image data"
file "$tmp/qa/macos-09-mini-size.png" | grep "PNG image data, 472 x 472"
file "$tmp/qa/macos-10-walk-cycle-strip.png" | grep "PNG image data, 4096 x 640"
