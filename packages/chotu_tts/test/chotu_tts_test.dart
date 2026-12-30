import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chotu_tts/chotu_tts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.chotu.tts/flutter');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final engine = ChotuTts.instance;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'synthesize') return 0;
      if (call.method == 'play') return true;
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'speaks locally with the selected voice, speed and temporary WAV',
    () async {
      expect(
        await engine.speak('Hello', voice: ChotuVoice.zheyuan, speed: 1.5),
        ChotuResult.ok,
      );
      expect(calls.map((c) => c.method), ['stop', 'synthesize', 'play']);
      expect(calls[1].arguments['voice'], 1);
      expect(calls[2].arguments['speed'], 1.5);
      expect(calls[1].arguments['path'], calls[2].arguments['path']);
      expect(File(calls[2].arguments['path']).parent.existsSync(), isFalse);
    },
  );

  test(
    'delivers PCM only for the active request and ignores late completion',
    () async {
      final pending = Completer<int>();
      final ready = Completer<int>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'synthesize') {
          ready.complete(call.arguments['pcm']);
          return pending.future;
        }
        return null;
      });
      final chunks = <Float32List>[];
      final result = engine.synthesize('Hello', onPcm: chunks.add);
      final data = channel.codec.encodeMethodCall(
        MethodCall('pcm', [
          await ready.future,
          Float32List.fromList([0.5]),
        ]),
      );
      await messenger.handlePlatformMessage(channel.name, data, (_) {});
      await engine.cancel();
      await messenger.handlePlatformMessage(channel.name, data, (_) {});
      pending.complete(0);
      expect(await result, ChotuResult.cancelled);
      expect(chunks.single.single, 0.5);
    },
  );

  test(
    'rejects invalid parameters and does not play unreadable text',
    () async {
      await expectLater(engine.synthesize('Hi'), throwsArgumentError);
      expect(() => engine.setSpeed(double.nan), throwsArgumentError);
      expect(await engine.speak('  '), ChotuResult.skipped);
      expect(calls.map((c) => c.method), ['stop']);
    },
  );

  for (final action in ['resume', 'stop']) {
    test('pause and $action during the first synthesis', () async {
      final rendered = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'synthesize') {
          rendered.complete();
          return 0;
        }
        if (call.method == 'play') return true;
        return null;
      });
      final speech = engine.speak('Hello');
      await engine.pause();
      await engine.setSpeed(1.75);
      await rendered.future;
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((c) => c.method == 'play'), isEmpty);
      if (action == 'resume') {
        await engine.resume();
        expect(await speech, ChotuResult.ok);
        expect(calls.last.arguments['speed'], 1.75);
      } else {
        await engine.stop();
        expect(await speech, ChotuResult.cancelled);
        expect(calls.where((c) => c.method == 'play'), isEmpty);
      }
    });
  }

  test('playback controls are forwarded in order', () async {
    await engine.pause();
    await engine.setSpeed(2);
    await engine.resume();
    await engine.stop();
    await engine.close();
    expect(calls.map((c) => c.method), [
      'pause',
      'speed',
      'resume',
      'stop',
      'close',
    ]);
  });
}
