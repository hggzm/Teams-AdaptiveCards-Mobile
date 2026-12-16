#!/usr/bin/env bash
# Copyright (c) Microsoft Corporation. All rights reserved.
# Licensed under the MIT License.
#
# macOS only. Builds libadaptivecards_core.a for iOS into target/ios/:
#   simulator/  arm64 + x86_64 in one archive (link with LIBRARY_SEARCH_PATHS for local builds)
#   device/     arm64
#   AdaptiveCardsCore.xcframework  both, with include/ (header + module map) for distribution
# Usage: build-ios.sh [--simulator-only]
set -euo pipefail
cd "$(dirname "$0")"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-15.0}"

build() { # rust-target
    rustup target add "$1" >/dev/null
    cargo build --release --locked --target "$1"
}

build aarch64-apple-ios-sim
build x86_64-apple-ios
mkdir -p target/ios/simulator
lipo -create \
    target/aarch64-apple-ios-sim/release/libadaptivecards_core.a \
    target/x86_64-apple-ios/release/libadaptivecards_core.a \
    -output target/ios/simulator/libadaptivecards_core.a
echo "simulator: $(wc -c < target/ios/simulator/libadaptivecards_core.a) bytes"
[ "${1:-}" = "--simulator-only" ] && exit 0

build aarch64-apple-ios
mkdir -p target/ios/device
cp target/aarch64-apple-ios/release/libadaptivecards_core.a target/ios/device/
rm -rf target/ios/AdaptiveCardsCore.xcframework
xcodebuild -create-xcframework \
    -library target/ios/device/libadaptivecards_core.a -headers include \
    -library target/ios/simulator/libadaptivecards_core.a -headers include \
    -output target/ios/AdaptiveCardsCore.xcframework
