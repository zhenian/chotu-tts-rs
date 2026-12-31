#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
out="$(cd ../../target/mobile && pwd)"
case "${2:-}" in
    "") dist="$out/dist" ;;
    flutter) dist="$out/flutter-native" ;;
    *) echo 'usage: smoke.sh android|ios [flutter]' >&2; exit 2 ;;
esac
work=$(mktemp -d "$out/test.XXXXXX")
trap 'rm -rf "$work"' EXIT

if [[ $1 == android ]]; then
    # Run the actual AAR on a connected device without installing an app.
    unzip -q "$dist/chotu-tts.aar" -d "$work"
    javac --release 8 -encoding UTF-8 -cp "$work/classes.jar" -d "$work" Smoke.java
    build_tools="$ANDROID_HOME/build-tools/36.0.0"
    args=(--lib "$ANDROID_HOME/platforms/android-36/android.jar" --min-api 24
          --output "$work" "$work/classes.jar" "$work/Smoke.class")
    if [[ ${MINIFY:-0} == 1 ]]; then
        # The consumer supplies an entry point, the AAR supplies the JNI keep rules.
        echo '-keep class Smoke { public static void main(java.lang.String[]); }' > "$work/main.pro"
        java -cp "$build_tools/lib/d8.jar" com.android.tools.r8.R8 --release \
            --pg-conf "$work/main.pro" --pg-conf "$work/proguard.txt" "${args[@]}"
    else
        "$build_tools/d8" "${args[@]}"
    fi
    device=$(adb shell mktemp -d /data/local/tmp/chotu.XXXXXXXX | tr -d '\r')
    [[ $device == /data/local/tmp/chotu.* ]]
    adb push "$work/classes.dex" "$device/" >/dev/null
    for abi in arm64-v8a armeabi-v7a; do
        bits=64
        if [[ $abi == armeabi-v7a ]]; then bits=32; fi
        if ! adb shell test -x "/system/bin/app_process$bits"; then echo "Not available: $abi"; continue; fi
        echo "Testing $abi"
        adb push "$work/jni/$abi/libchotu_tts.so" "$device/" >/dev/null
        adb shell "cd $device && CLASSPATH=$device/classes.dex LD_LIBRARY_PATH=$device app_process$bits -Djava.library.path=$device / Smoke $device"
    done
    adb shell "cd $device && rm classes.dex libchotu_tts.so && cd / && rmdir $device"
elif [[ $1 == ios ]]; then
    for sdk in iphoneos iphonesimulator; do
        arch=ios-arm64
        triple=arm64-apple-ios15.0
        if [[ $sdk == iphonesimulator ]]; then
            arch=ios-arm64_x86_64-simulator
            triple="${SIMULATOR_ARCH:-arm64}-apple-ios15.0-simulator"
        fi
        slice="$dist/ChotuTTS.xcframework/$arch"
        xcrun --sdk "$sdk" clang -target "$triple" -isysroot "$(xcrun --sdk "$sdk" --show-sdk-path)" \
            -ObjC -fobjc-arc -O2 -Wl,-dead_strip -framework Foundation -I"$slice/Headers" Smoke.m \
            "$slice/libChotuTTS.a" -o "$work/$sdk"
        size "$work/$sdk"
    done
    xcrun simctl spawn "${SIMULATOR_ID:-booted}" "$work/iphonesimulator"
else
    echo 'usage: smoke.sh android|ios [flutter]' >&2
    exit 2
fi
