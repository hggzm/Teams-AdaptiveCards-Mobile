#!/usr/bin/env bash
# Copyright (c) Microsoft Corporation. All rights reserved.
# Licensed under the MIT License.
#
# Builds libadaptivecards_core.a for every Android ABI into target/android/<abi>/, where
# source/android/adaptivecards/CMakeLists.txt looks when built with -PadaptivecardsRustCore=ON.
# A static library needs no linker, so the NDK is not required here.
set -euo pipefail
cd "$(dirname "$0")"

build() { # abi rust-target
    rustup target add "$2" >/dev/null
    cargo build --release --locked --target "$2"
    mkdir -p "target/android/$1"
    cp "target/$2/release/libadaptivecards_core.a" "target/android/$1/"
    echo "$1: $(wc -c < "target/android/$1/libadaptivecards_core.a") bytes"
}

build arm64-v8a aarch64-linux-android
build armeabi-v7a armv7-linux-androideabi
build x86 i686-linux-android
build x86_64 x86_64-linux-android
