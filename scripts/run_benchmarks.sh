#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/.build-cli"
mkdir -p "${BUILD_DIR}"

export CLANG_MODULE_CACHE_PATH="${BUILD_DIR}/clang-cache"
SWIFT_CACHE="${BUILD_DIR}/swift-cache"
SDK_PATH="$(xcrun --show-sdk-path)"

echo "[1/7] Building TunerCore (-O)..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -emit-module -emit-library -module-name TunerCore \
  -o "${BUILD_DIR}/libTunerCore.dylib" \
  -emit-module-path "${BUILD_DIR}/TunerCore.swiftmodule" \
  "${ROOT_DIR}"/Sources/TunerCore/DSP/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Theory/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Chords/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Rhythm/*.swift \
  "${ROOT_DIR}"/Sources/TunerCore/Engine/*.swift \
  -framework Accelerate -framework AVFoundation -framework Combine

echo "[2/7] Building TunerUI (-O)..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -emit-module -emit-library -module-name TunerUI \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore \
  -o "${BUILD_DIR}/libTunerUI.dylib" \
  -emit-module-path "${BUILD_DIR}/TunerUI.swiftmodule" \
  "${ROOT_DIR}"/Sources/TunerUI/Theme/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Components/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Chords/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Rhythm/*.swift \
  "${ROOT_DIR}"/Sources/TunerUI/Views/*.swift \
  -framework SwiftUI -framework Combine

echo "[3/7] Building macOS Live Preview & iOS App type-check..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O -parse-as-library \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore -lTunerUI \
  -Xlinker -rpath -Xlinker "${BUILD_DIR}" \
  "${ROOT_DIR}/Sources/ChordPlayPreview/main.swift" \
  -o "${BUILD_DIR}/ChordPlayPreview" \
  -framework SwiftUI

# Also verify iOSApp entry compiles cleanly
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O -parse-as-library -typecheck \
  -I "${BUILD_DIR}" \
  "${ROOT_DIR}/iOSApp/ChordPlayTunerApp.swift" \
  -framework SwiftUI

echo "[4/7] Building & Running Commercial-Grade DSP Accuracy Benchmarks..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore \
  -Xlinker -rpath -Xlinker "${BUILD_DIR}" \
  "${ROOT_DIR}/Tools/BenchmarkRunner/main.swift" \
  "${ROOT_DIR}/Tests/TunerCoreTests/SyntheticGuitarGenerator.swift" \
  -o "${BUILD_DIR}/tuner_benchmark"

"${BUILD_DIR}/tuner_benchmark"

echo "[5/7] Building & Running SOTA Torture Benchmarks (Inharmonicity / 0 dB SNR / Bleed)..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore \
  -Xlinker -rpath -Xlinker "${BUILD_DIR}" \
  "${ROOT_DIR}/Tools/TortureBenchmark/main.swift" \
  "${ROOT_DIR}/Tests/TunerCoreTests/SyntheticGuitarGenerator.swift" \
  -o "${BUILD_DIR}/torture_benchmark"

"${BUILD_DIR}/torture_benchmark"

echo "[6/7] Building & Running 228-Chord CAGED & Alternate Tuning Verification..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore \
  -Xlinker -rpath -Xlinker "${BUILD_DIR}" \
  "${ROOT_DIR}/Tools/ChordBenchmark/main.swift" \
  -o "${BUILD_DIR}/chord_benchmark"

"${BUILD_DIR}/chord_benchmark"

echo "[7/7] Building & Running Studio Practice Suite Benchmarks (Reverse / Capo / Scales / Rhythm)..."
swiftc -module-cache-path "${SWIFT_CACHE}" -sdk "${SDK_PATH}" -O \
  -I "${BUILD_DIR}" -L "${BUILD_DIR}" -lTunerCore \
  -Xlinker -rpath -Xlinker "${BUILD_DIR}" \
  "${ROOT_DIR}/Tools/StudioSuiteBenchmark/main.swift" \
  -o "${BUILD_DIR}/studio_suite_benchmark"

"${BUILD_DIR}/studio_suite_benchmark"
