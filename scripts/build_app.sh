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

// 请求/响应图标：浅色底座 + JSON 花括号 { } + 上行请求（蓝）/ 下行响应（绿）
let outPath = CommandLine.arguments[1]
let S: CGFloat = 1024

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: S - y) }
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    NSColor(calibratedRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a).cgColor
}

// 底座（Apple 图标网格：824 主体 + 100 边距）
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.22))
cg.addPath(bodyPath); cg.setFillColor(rgb(0xDCE2EA)); cg.fillPath()
cg.restoreGState()
cg.saveGState()
cg.addPath(bodyPath); cg.clip()
let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0xF7F9FB), rgb(0xDCE2EA)] as CFArray, locations: [0, 1])!
cg.drawLinearGradient(g, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
cg.restoreGState()
cg.addPath(bodyPath); cg.setStrokeColor(rgb(0x1E232B, 0.10)); cg.setLineWidth(4); cg.strokePath()

cg.setLineCap(.round); cg.setLineJoin(.round)
func stroke(_ w: CGFloat, _ c: CGColor) { cg.setLineWidth(w); cg.setStrokeColor(c); cg.strokePath() }
func line(_ pts: [CGPoint], _ w: CGFloat, _ c: CGColor) {
    cg.beginPath(); cg.move(to: pts[0]); for p in pts.dropFirst() { cg.addLine(to: p) }; stroke(w, c)
}

// 花括号 { }（左右镜像）
for mirror in [false, true] {
    let X: (CGFloat) -> CGFloat = { mirror ? 1024 - $0 : $0 }
    cg.beginPath()
    cg.move(to: P(X(340), 300))
    cg.addQuadCurve(to: P(X(290), 350), control: P(X(290), 300))
    cg.addLine(to: P(X(290), 462))
    cg.addQuadCurve(to: P(X(236), 512), control: P(X(290), 512))
    cg.addQuadCurve(to: P(X(290), 562), control: P(X(290), 512))
    cg.addLine(to: P(X(290), 674))
    cg.addQuadCurve(to: P(X(340), 724), control: P(X(290), 724))
    stroke(38, rgb(0x8A94A6))
}

// ↑ 请求（蓝） ↓ 响应（绿）
line([P(448, 650), P(448, 380)], 44, rgb(0x5F82AE))
line([P(386, 440), P(448, 374), P(510, 440)], 44, rgb(0x5F82AE))
line([P(576, 374), P(576, 644)], 44, rgb(0x4E9A72))
line([P(514, 584), P(576, 650), P(638, 584)], 44, rgb(0x4E9A72))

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
  rm -rf "$APP_BUNDLE"
  echo "📲 Installed to /Applications/${APP_NAME}.app (cleaned dist bundle)"
fi
