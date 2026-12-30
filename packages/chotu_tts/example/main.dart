import 'dart:io';
import 'dart:typed_data';

import 'package:chotu_tts/chotu_tts.dart';
import 'package:flutter/material.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final status = ValueNotifier<String>('Checking offline speech');
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder(
            valueListenable: status,
            builder: (context, text, child) => Text(text),
          ),
        ),
      ),
    ),
  );
  final dir = await Directory.systemTemp.createTemp('chotu-probe-');
  final tts = ChotuTts.instance;
  try {
    // Check the WAV and PCM paths against the same native synthesis.
    int previous = 0;
    for (final voice in ChotuVoice.values) {
      final file = File('${dir.path}/speech.wav');
      int samples = 0;
      double peak = 0;
      final result = await tts.synthesize(
        'Hello, this is an offline speech test. 你好。',
        voice: voice,
        output: file,
        onPcm: (data) {
          samples += data.length;
          for (final x in data) {
            if (x.abs() > peak) peak = x.abs();
          }
        },
      ).timeout(const Duration(seconds: 35));
      final bytes = await file.readAsBytes();
      check(
          result == ChotuResult.ok &&
              bytes.length == samples * 2 + 44 &&
              peak > 0.01 &&
              samples != previous,
          'PCM');
      check(ByteData.sublistView(bytes).getUint32(24, Endian.little) == 24000,
          'rate');
      previous = samples;
      debugPrint('CHOTU_PROBE $voice samples=$samples peak=$peak');
      // Exercise actual player completion after an in-flight rate change.
      final play = tts.playFile(file, speed: 1.25);
      await Future<void>.delayed(const Duration(milliseconds: 240));
      await tts.pause();
      await tts.setSpeed(1.5);
      await tts.resume();
      check(await play.timeout(const Duration(seconds: 12)), 'playback');
      await file.delete();
    }
    final skipped = await tts.synthesize('……', onPcm: (_) {});
    check(skipped == ChotuResult.skipped, 'skip');
    final cancel =
        tts.synthesize('A long phrase to cancel. ' * 20, onPcm: (_) {});
    await tts.stop();
    check(await cancel == ChotuResult.cancelled, 'stop');
    status.value = 'Offline speech passed';
    debugPrint('CHOTU_PROBE PASS');
  } catch (e, st) {
    status.value = 'Failure: $e';
    debugPrint('CHOTU_PROBE FAIL $e $st');
  } finally {
    await tts.close();
    await dir.delete(recursive: true);
  }
}
