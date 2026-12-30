#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/.build-cli"
DIST_DIR="${ROOT_DIR}/dist"
APP_NAME="ChordPlay"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}-macOS.dmg"
ICON_SRC="${ROOT_DIR}/iOSApp/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

mkdir -p "${BUILD_DIR}" "${DIST_DIR}"
export CLANG_MODULE_CACHE_PATH="${BUILD_DIR}/clang-cache"
SWIFT_CACHE="${BUILD_DIR}/swift-cache"
SDK_PATH="$(xcrun --show-sdk-path)"

echo "[1/5] Compiling Release (-O) TunerCore, TunerUI & ChordPlay macOS executable..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -emit-module -emit-library -module-name TunerCore \
  -Xlinker -install_name -Xlinker @rpath/libTunerCore.dylib \
  -o "${BUILD_DIR}/libTunerCore.dylib" \
  -emit-module-path "${BUILD_DIR}/TunerCore.swiftmodule" \
  "${ROOT_DIR}"/Sources/TunerCore/DSP/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Theory/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Chords/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Rhythm/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Engine/*.swift \
  -framework Accelerate -framework AVFoundation -framework Combine

swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -emit-module -emit-library -module-name TunerUI \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore \
  -Xlinker -install_name -Xlinker @rpath/libTunerUI.dylib \
  -o "${BUILD_DIR}/libTunerUI.dylib" \
  -emit-module-path "${BUILD_DIR}/TunerUI.swiftmodule" \
  "${ROOT_DIR}"/Sources/TunerUI/Theme/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Components/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Chords/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Rhythm/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Views/*.swift \
  -framework SwiftUI -framework Combine

swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O -parse-as-library \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore -lTunerUI \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "${ROOT_DIR}/Sources/ChordPlayPreview/main.swift" \
  -o "${BUILD_DIR}/${APP_NAME}" \
  -framework SwiftUI

echo "[2/5] Generating macOS AppIcon.icns from 1024x1024 studio icon..."
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
rm -rf "${ICONSET_DIR}"
mkdir -p "${ICONSET_DIR}"
sips -z 16 16     "${ICON_SRC}" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
sips -z 32 32     "${ICON_SRC}" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "${ICON_SRC}" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
sips -z 64 64     "${ICON_SRC}" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "${ICON_SRC}" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
sips -z 256 256   "${ICON_SRC}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "${ICON_SRC}" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
sips -z 512 512   "${ICON_SRC}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "${ICON_SRC}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
cp "${ICON_SRC}" "${ICONSET_DIR}/icon_512x512@2x.png"
iconutil -c icns "${ICONSET_DIR}" -o "${BUILD_DIR}/AppIcon.icns"

echo "[3/5] Assembling standalone ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Frameworks" "${APP_BUNDLE}/Contents/Resources"

cp "${BUILD_DIR}/${APP_NAME}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${BUILD_DIR}/libTunerCore.dylib" "${APP_BUNDLE}/Contents/Frameworks/libTunerCore.dylib"
cp "${BUILD_DIR}/libTunerUI.dylib" "${APP_BUNDLE}/Contents/Frameworks/libTunerUI.dylib"
cp "${BUILD_DIR}/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>ChordPlay</string>
    <key>CFBundleExecutable</key>
    <string>ChordPlay</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.chordplay.studio.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>ChordPlay</string>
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
    <key>NSMicrophoneUsageDescription</key>
    <string>ChordPlay uses your microphone in high-precision mode to detect guitar pitch in real time. Audio is processed strictly on-device and never recorded or uploaded.</string>
</dict>
</plist>
PLIST

echo "[4/5] Verifying portable dylib links & ad-hoc code signing..."
otool -L "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" | grep -E "TunerCore|TunerUI"
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "[5/5] Creating drag-to-Applications DMG installer (${DMG_PATH})..."
DMG_STAGING="${BUILD_DIR}/dmg-staging"
rm -rf "${DMG_STAGING}" "${DMG_PATH}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"
hdiutil create -volname "ChordPlay Studio" -srcfolder "${DMG_STAGING}" -ov -format UDZO "${DMG_PATH}" >/dev/null

ls -lh "${APP_BUNDLE}" "${DMG_PATH}"
echo "SUCCESS: Packaged ${APP_BUNDLE} and ${DMG_PATH}"
