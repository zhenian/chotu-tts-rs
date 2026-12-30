# Chotu TTS for Flutter

Offline Chinese and English speech synthesis, with two bundled voices. The Android plugin targets API 24+ on arm64-v8a and armeabi-v7a. The iOS plugin uses CocoaPods and supports iOS 15+ on device and simulator.

## Install

Use the assembled directory from `target/mobile/dist/chotu_tts/`. The source template alone does not contain native binaries. From the Rust repository, run `mobile/build.sh flutter` to build both platforms, or `mobile/package_flutter.sh` if the AAR and XCFramework are already built. Copy the assembled directory into your app and add a path dependency.

```yaml
dependencies:
  chotu_tts:
    path: packages/chotu_tts
```

Run `flutter pub get` and rebuild the app. The plugin uses the app's Gradle Android plugin, JDK 17, Android SDK 36 and CocoaPods. No model download, network access, microphone or system speech service is needed at runtime.

## Speak and control playback

```dart
import 'package:chotu_tts/chotu_tts.dart';

final tts = ChotuTts.instance;
final result = await tts.speak('你好，Flutter!', voice: ChotuVoice.wenjing);
```

While speaking, use `pause()`, `resume()`, `setSpeed(1.25)` or `stop()`. Playback speed ranges from 0.5 to 2.0. A new `speak` replaces the previous utterance. The returned future waits for playback to finish. Call `close()` to release native resources. One shared engine handles requests per Flutter engine.

## Render audio

```dart
import 'dart:io';
import 'package:chotu_tts/chotu_tts.dart';

final file = File('${Directory.systemTemp.path}/voice.wav');
final tts = ChotuTts.instance;
final result = await tts.synthesize(
  'Hello world.',
  voice: ChotuVoice.zheyuan,
  output: file,
  onPcm: (samples) { /* Float32List, mono 24 kHz */ },
);
if (result == ChotuResult.ok) {
  await tts.playFile(file, speed: 1.25);
  await file.delete();
}
await tts.close();
```

Supply a file, a PCM callback or both. WAV output is 16-bit mono at 24 kHz. Callers manage their own files. Use unique destinations for overlapping requests. Check for `skipped` (no readable text) or `cancelled` before playing. Native failures throw `PlatformException`. Use `cancel()` to cancel pending synthesis and `stop()` to stop both synthesis and playback.

## Verification

Run `flutter test` in this package for the Dart contract. To check actual speech, create a Flutter app with the path dependency above and copy [the device check](example/main.dart) to its `lib/main.dart`. Set the minimum iOS deployment target to 15.0. Run it on a supported device or iOS simulator. It plays two short utterances, checks the PCM callbacks against the WAV files, tests playback controls and cancellation, and displays `Offline speech passed` on success. To check offline startup, reopen the installed Android app in airplane mode with Wi-Fi off.

Review the included license and notices and check the model, voice and dictionary distribution terms before shipping.
