#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LiteProxy"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

echo "🔨 Building $APP_NAME (Release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "❌ Release binary not found at $BIN_PATH"
  exit 1
fi

echo "🎨 Generating AppIcon.icns..."
ICON_WORK="$ROOT_DIR/.build/icon_tmp"
ICONSET_DIR="$ICON_WORK/AppIcon.iconset"
rm -rf "$ICON_WORK"
mkdir -p "$ICONSET_DIR"

swift - "$ICON_WORK/base_1024.png" <<'SWIFT_EOF'
import AppKit
import CoreGraphics

// 抓包流探针图标（左右对称）：浅钛银底座 + 双侧信号弧 + 深色面板 + 对称脉冲柱
let outPath = CommandLine.arguments[1]
let size: CGFloat = 1024
let u: CGFloat = 4 // 256 单位 → 1024 像素

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: size - y * u) }
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    NSColor(calibratedRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a).cgColor
}
func vGradient(_ top: UInt32, _ bottom: UInt32, in rect: CGRect) {
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(top), rgb(bottom)] as CFArray, locations: [0, 1])!
    cg.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
}

// 底座
let baseRect = CGRect(x: 24 * u, y: 24 * u, width: 208 * u, height: 208 * u)
let basePath = CGPath(roundedRect: baseRect, cornerWidth: 190, cornerHeight: 190, transform: nil)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 22, color: rgb(0x000000, 0.28))
cg.addPath(basePath); cg.setFillColor(rgb(0xDDE3EC)); cg.fillPath()
cg.restoreGState()
cg.saveGState()
cg.addPath(basePath); cg.clip()
vGradient(0xF5F7FA, 0xDDE3EC, in: baseRect)
cg.restoreGState()
cg.addPath(basePath); cg.setStrokeColor(rgb(0x1E232B, 0.10)); cg.setLineWidth(6); cg.strokePath()

cg.setLineCap(.round)

// 两侧信号弧（左右镜像）
func arc(_ x0: CGFloat, _ y0: CGFloat, _ cx: CGFloat, _ cy: CGFloat, _ x1: CGFloat, _ y1: CGFloat, alpha: CGFloat) {
    for mirror in [false, true] {
        let m: (CGFloat) -> CGFloat = { mirror ? 256 - $0 : $0 }
        cg.beginPath()
        cg.move(to: P(m(x0), y0))
        cg.addQuadCurve(to: P(m(x1), y1), control: P(m(cx), cy))
        cg.setStrokeColor(rgb(0x9AA4B4, alpha)); cg.setLineWidth(9 * u); cg.strokePath()
    }
}
arc(55, 102, 46, 128, 55, 154, alpha: 1)
arc(41, 90, 30, 128, 41, 166, alpha: 0.5)

// 深色面板
let panelRect = CGRect(x: 68 * u, y: size - 184 * u, width: 120 * u, height: 112 * u)
let panelPath = CGPath(roundedRect: panelRect, cornerWidth: 22 * u, cornerHeight: 22 * u, transform: nil)
cg.saveGState()
cg.addPath(panelPath); cg.clip()
vGradient(0x2E3541, 0x1A1F28, in: panelRect)
cg.restoreGState()
cg.addPath(panelPath); cg.setStrokeColor(rgb(0xFFFFFF, 0.18)); cg.setLineWidth(8); cg.strokePath()

// 面板内对称脉冲柱（缩小并留白）
let bars: [(CGFloat, CGFloat, UInt32)] = [
    (100, 8, 0x7E9DC2), (114, 20, 0x7E9DC2), (128, 34, 0x68AD89), (142, 20, 0x7E9DC2), (156, 8, 0x7E9DC2)
]
cg.setLineWidth(8 * u)
for (x, h, c) in bars {
    cg.beginPath()
    cg.move(to: P(x, 128 - h)); cg.addLine(to: P(x, 128 + h))
    cg.setStrokeColor(rgb(c)); cg.strokePath()
}

NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
SWIFT_EOF

sips -z 16 16     "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32     "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64     "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256   "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512   "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$ICON_WORK/base_1024.png" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
cp "$ICON_WORK/base_1024.png" "$ICONSET_DIR/icon_512x512@2x.png"

iconutil -c icns "$ICONSET_DIR" -o "$ICON_WORK/AppIcon.icns"

echo "📦 Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ICON_WORK/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST_EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>LiteProxy</string>
  <key>CFBundleExecutable</key>
  <string>LiteProxy</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.liteproxy.macapp</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>LiteProxy</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSLocalNetworkUsageDescription</key>
  <string>LiteProxy 需要局域网访问权限以接收手机连入本地代理进行 HTTP/HTTPS/SSE 抓包调试。</string>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
  </dict>
</dict>
</plist>
PLIST_EOF

rm -rf "$ICON_WORK"

echo "🔏 Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign -dv "$APP_BUNDLE" 2>&1 | head -n 6
du -sh "$APP_BUNDLE"
echo "✅ Done! App bundle created at: $APP_BUNDLE"

# 自动安装到 /Applications（设置 INSTALL=0 可跳过；会先退出正在运行的实例，避免端口冲突）
if [[ "${INSTALL:-1}" != "0" ]]; then
  killall "$APP_NAME" 2>/dev/null || true
  sleep 0.5
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "$APP_BUNDLE" "/Applications/"
  echo "📲 Installed to /Applications/${APP_NAME}.app"
fi
