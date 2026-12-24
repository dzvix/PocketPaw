#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d "./.PocketPawBuild.XXXXXXXX")
export TMPDIR="$tmp/"
trap 'rm -rf "$tmp"' EXIT
APP_DIR="../dist/PocketPaw.app"
RES="$APP_DIR/Contents/Resources"
mkdir -p "$APP_DIR/Contents/MacOS" "$RES"
# A code-only rebuild can reuse the installed artwork without accessing source assets.
if [[ ${POCKETPAW_USE_BUNDLED_RESOURCES:-0} == 1 ]]; then
    for asset in "$RES"/{idle,happy,eat,curious,sleep,paw,walk1,walk2,walk3,walk_body,walk_tail,walk_leg_bf,walk_leg_ff,walk_leg_bn,walk_leg_fn}.png "$RES/AppIcon.icns"; do
        test -s "$asset"
    done
fi
swiftc -O -target arm64-apple-macosx14.0 -module-cache-path "$tmp/modules" \
    Sources/*.swift -framework AppKit -framework CoreGraphics -framework QuartzCore \
    -framework AVFoundation -framework Vision -framework CoreImage -framework IOKit \
    -o "$tmp/PocketPaw"
mv -f "$tmp/PocketPaw" "$APP_DIR/Contents/MacOS/PocketPaw"
if [[ ${POCKETPAW_USE_BUNDLED_RESOURCES:-0} != 1 ]]; then
cp -X ../assets/cutout/{idle,happy,eat,curious,sleep,paw,walk1,walk2,walk3}.png "$RES/"
swift -module-cache-path "$tmp/modules" ../scripts/rig_walk.swift "$RES"
mkdir "$tmp/AppIcon.iconset"
cat > "$tmp/icon.swift" <<'SWIFT'
import AppKit
import ImageIO
func read(_ path: String) -> CGImage {
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}
let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rect = CGRect(x: 45, y: 45, width: 934, height: 934)
c.addPath(CGPath(roundedRect: rect, cornerWidth: 212, cornerHeight: 212, transform: nil))
c.clip()
c.setFillColor(CGColor(red: 246/255, green: 241/255, blue: 234/255, alpha: 1))
c.fill(rect)
c.interpolationQuality = .high
c.beginTransparencyLayer(auxiliaryInfo: nil)
c.draw(read("../assets/raw/idle.jpg"), in: CGRect(x: -390, y: -650, width: 1536, height: 2048))
// The bundled cutout is the alpha matte of the same portrait.
c.setBlendMode(.destinationIn)
c.draw(read("../assets/cutout/idle.png"), in: CGRect(x: -413, y: -479, width: 1440, height: 1706.67))
c.endTransparencyLayer()
try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
SWIFT
swift -module-cache-path "$tmp/modules" "$tmp/icon.swift" "$tmp/icon.png"
for size in 16 32 64 128 256 512; do
    for scale in 1 2; do
        px=$((size*scale))
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        sips -z "$px" "$px" "$tmp/icon.png" --out "$tmp/AppIcon.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
if ! iconutil -c icns "$tmp/AppIcon.iconset" -o "$RES/AppIcon.icns" 2>"$tmp/iconutil.log"; then
    echo "iconutil unavailable for this iconset; packaging the same PNGs as ICNS with Swift" >&2
    cat > "$tmp/pack.swift" <<'SWIFT'
import Foundation
func chunk(_ kind: String, _ bytes: Data) -> Data {
    var size = UInt32(bytes.count + 8).bigEndian
    return Data(kind.utf8) + Data(bytes:&size,count:4) + bytes
}
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
var body = Data()
for (size,normal,retina) in [(16,"icp4","ic11"),(32,"icp5","ic12"),(64,"icp6",""),
                             (128,"ic07","ic13"),(256,"ic08","ic14"),(512,"ic09","ic10")] {
    for (suffix,kind) in [("",normal),("@2x",retina)] where !kind.isEmpty {
        let url = dir.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        body += chunk(kind,try Data(contentsOf:url))
    }
}
try chunk("icns",body).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
SWIFT
    swift -module-cache-path "$tmp/modules" "$tmp/pack.swift" "$tmp/AppIcon.iconset" "$RES/AppIcon.icns"
fi
fi
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.pocketpaw.macos</string>
<key>CFBundleName</key><string>PocketPaw</string>
<key>CFBundleDisplayName</key><string>PocketPaw</string>
<key>CFBundleExecutable</key><string>PocketPaw</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>2.0.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>NSCameraUsageDescription</key><string>开启坐姿监工后，PocketPaw 在本机识别头部位置，提醒你坐直。不录像、不上传。</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint "$APP_DIR/Contents/Info.plist"
codesign --force --deep --sign - "$APP_DIR"
