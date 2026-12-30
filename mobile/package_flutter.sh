#!/usr/bin/env bash
# Assemble a relocatable Flutter path dependency from the native SDK outputs.
set -euo pipefail
cd "$(dirname "$0")/.."
src=packages/chotu_tts
dist=target/mobile/dist
out="$dist/chotu_tts"
work=$(mktemp -d target/mobile/flutter.XXXXXX)
trap 'rm -rf "$work"' EXIT
pkg="$work/chotu_tts"
mkdir -p "$pkg/android/libs" "$pkg/android/src/main/jniLibs" "$pkg/ios/Frameworks"
cp "$src"/{pubspec.yaml,README.md} "$pkg/"
cp LICENSE "$pkg/"
mkdir -p "$pkg"/{lib,test,example}
cp "$src/lib/chotu_tts.dart" "$pkg/lib/"
cp "$src/test/chotu_tts_test.dart" "$pkg/test/"
cp "$src/example/main.dart" "$pkg/example/"
cp "$src/android/build.gradle" "$pkg/android/"
cp "$src/android/src/main/AndroidManifest.xml" "$pkg/android/src/main/"
cp -R "$src/android/src/main/java" "$pkg/android/src/main/"
# Android library modules cannot bundle a direct local AAR dependency.
unzip -oq "$dist/chotu-tts.aar" -d "$work/aar"
cp "$work/aar/classes.jar" "$pkg/android/libs/chotu-tts.jar"
cp "$work/aar/proguard.txt" "$pkg/android/consumer-rules.pro"
for abi in arm64-v8a armeabi-v7a; do
    mkdir -p "$pkg/android/src/main/jniLibs/$abi"
    cp "$work/aar/jni/$abi/libchotu_tts.so" "$pkg/android/src/main/jniLibs/$abi/"
done
cp "$src/ios/chotu_tts.podspec" "$dist/ChotuTTS-NOTICES.txt" "$pkg/ios/"
cp -R "$src/ios/Classes" "$pkg/ios/"
cp -R "$dist/ChotuTTS.xcframework" "$pkg/ios/Frameworks/"
(cd "$work" && zip -qr chotu_tts.zip chotu_tts -x '*/.DS_Store')
if [[ -d "$out" ]]; then mv "$out" "$work/previous"; fi
mv "$pkg" "$out"
mv "$work/chotu_tts.zip" "$dist/"
du -sh "$out" "$dist/chotu_tts.zip"
