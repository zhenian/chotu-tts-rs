#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
src="$PWD"
export CARGO_TARGET_DIR="$src/target"
# Rust panic locations in distributed binaries should not expose build paths.
if [[ -z ${CARGO_ENCODED_RUSTFLAGS:-} ]]; then
    CARGO_ENCODED_RUSTFLAGS=${RUSTFLAGS:-}
    CARGO_ENCODED_RUSTFLAGS=${CARGO_ENCODED_RUSTFLAGS// /$'\x1f'}
fi
for prefix in "${HOME:-}=~" "$(dirname "$src")=chotu-tts-rs"; do
    [[ $prefix != =* ]] || continue
    CARGO_ENCODED_RUSTFLAGS+="${CARGO_ENCODED_RUSTFLAGS:+$'\x1f'}--remap-path-prefix=$prefix"
done
export CARGO_ENCODED_RUSTFLAGS
out="$src/../target/mobile"
dist="$out/dist"
if [[ ${1:-all} == flutter ]]; then
    # Building the plugin must not overwrite a standalone SDK release.
    dist="$out/flutter-native"
fi
mkdir -p "$dist"
work=$(mktemp -d "$out/build.XXXXXX")
trap 'rm -rf "$work"' EXIT

prepare() {
    local file=chotu_v0_3_stream_fp32.ctts
    local rev=9ab7b113c027f58de18942243cb70edd2a2a634b
    local sha
    sha=$(awk -v file="$file" '$2 == file {print $1}' weights.sha256)
    [[ ${#sha} == 64 ]] || { echo "Missing checksum for $file" >&2; exit 1; }
    if [[ ! -f "$out/$file" ]]; then
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 \
            "https://huggingface.co/mlpupil/chotu-v03-bilingual-ckpt/resolve/$rev/wasm/$file" -o "$work/$file"
        echo "$sha  $work/$file" | shasum -a 256 -c -
        mv "$work/$file" "$out/$file"
    fi
    echo "$sha  $out/$file" | shasum -a 256 -c -
    cat ../LICENSE ../NOTICE LICENSE.pinyin-pro > "$dist/ChotuTTS-NOTICES.txt"
}

android_lib() {
    local ndk="${ANDROID_NDK_HOME:-${ANDROID_HOME:?Set ANDROID_HOME}/ndk/28.2.13676358}"
    local tool="$ndk/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin"
    export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$tool/aarch64-linux-android24-clang"
    export CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER="$tool/armv7a-linux-androideabi24-clang"
    cargo build --locked --release --target aarch64-linux-android --target armv7-linux-androideabi
    local aar="$work/aar"
    mkdir -p "$aar/jni" "$work/classes"
    for arch in aarch64-linux-android armv7-linux-androideabi; do
        if [[ $arch == aarch64* ]]; then
            local abi=arm64-v8a cc="$CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"
        else
            local abi=armeabi-v7a cc="$CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER"
        fi
        mkdir -p "$aar/jni/$abi"
        "$cc" -Iinclude -shared -fPIC -O2 -Wall -Werror -Wl,--no-undefined,--gc-sections,--exclude-libs,ALL \
            -Wl,-z,max-page-size=16384 -Wl,-soname,libchotu_tts.so android/bridge.c \
            "target/$arch/release/libchotu_tts_mobile.a" -ldl -llog -lm -lunwind -latomic \
            -o "$aar/jni/$abi/libchotu_tts.so"
        "$tool/llvm-strip" --strip-unneeded "$aar/jni/$abi/libchotu_tts.so"
    done
    node tests/verify_model.mjs android "$aar/jni"
    javac --release 8 -encoding UTF-8 -d "$work/classes" android/ChotuTts.java
    mkdir -p "$work/classes/META-INF"
    cp "$dist/ChotuTTS-NOTICES.txt" "$work/classes/META-INF/"
    jar cf "$aar/classes.jar" -C "$work/classes" .
    cp android/{AndroidManifest.xml,proguard.txt} "$aar/"
    touch "$aar/R.txt"
    (cd "$aar" && zip -qr "$work/chotu-tts.aar" .)
    mv "$work/chotu-tts.aar" "$dist/"
    ls -lh "$dist/chotu-tts.aar"
}

ios_lib() {
    export IPHONEOS_DEPLOYMENT_TARGET=15.0
    cargo build --locked --release --target aarch64-apple-ios --target aarch64-apple-ios-sim --target x86_64-apple-ios
    mkdir -p "$work/headers"
    cp ios/{ChotuTTS.h,module.modulemap} "$work/headers/"
    for arch in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios; do
        local sdk=iphoneos triple=arm64-apple-ios15.0
        case "$arch" in
            *-sim) sdk=iphonesimulator; triple+=-simulator ;;
            x86_64-*) sdk=iphonesimulator; triple=x86_64-apple-ios15.0-simulator ;;
        esac
        mkdir -p "$work/$arch"
        xcrun --sdk "$sdk" clang -target "$triple" -isysroot "$(xcrun --sdk "$sdk" --show-sdk-path)" \
            -fobjc-arc -Wall -Werror -O2 -Iinclude -c ios/ChotuTTS.m -o "$work/$arch/ChotuTTS.o"
        xcrun libtool -static -no_warning_for_no_symbols -o "$work/$arch/libChotuTTS.a" \
            "$work/$arch/ChotuTTS.o" "target/$arch/release/libchotu_tts_mobile.a"
    done
    xcrun lipo -create "$work/aarch64-apple-ios-sim/libChotuTTS.a" "$work/x86_64-apple-ios/libChotuTTS.a" \
        -output "$work/libChotuTTS.a"
    xcodebuild -create-xcframework \
        -library "$work/aarch64-apple-ios/libChotuTTS.a" -headers "$work/headers" \
        -library "$work/libChotuTTS.a" -headers "$work/headers" \
        -output "$work/ChotuTTS.xcframework"
    node tests/verify_model.mjs ios "$work/ChotuTTS.xcframework"
    if [[ -d "$dist/ChotuTTS.xcframework" ]]; then
        mv "$dist/ChotuTTS.xcframework" "$work/previous.xcframework"
    fi
    mv "$work/ChotuTTS.xcframework" "$dist/"
    (cd "$dist" && zip -qr "$work/ChotuTTS.zip" ChotuTTS.xcframework ChotuTTS-NOTICES.txt)
    mv "$work/ChotuTTS.zip" "$dist/"
    du -sh "$dist/ChotuTTS.xcframework"
}

case "${1:-all}" in
    prepare) prepare ;;
    android) prepare; android_lib ;;
    ios) prepare; ios_lib ;;
    flutter) prepare; android_lib; ios_lib; ./package_flutter.sh ;;
    all) prepare; android_lib; ios_lib ;;
    *) echo "usage: $0 [prepare|android|ios|flutter|all]" >&2; exit 2 ;;
esac
