import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Voices bundled with the native SDK. The indices are part of its ABI.
enum ChotuVoice { wenjing, zheyuan }

/// Failed requests throw [PlatformException]. Only [ok] produces a valid file.
enum ChotuResult { ok, skipped, cancelled }

/// Offline synthesis and local playback. One playback session per Flutter engine.
final class ChotuTts {
  ChotuTts._() {
    _channel.setMethodCallHandler(_onNative);
  }

  /// Reusable instance. [close] releases native resources until the next call.
  static final instance = ChotuTts._();

  /// Float32 PCM is mono, with this many samples per second.
  static const sampleRate = 24000;
  static const _channel = MethodChannel('com.chotu.tts/flutter');
  final _sinks = <int, void Function(Float32List)>{};
  int _nextId = 0;
  int _epoch = 0;
  double? _pendingSpeed;
  Completer<void>? _resumeSpeech;

  Future<void> _onNative(MethodCall call) async {
    if (call.method != 'pcm') throw MissingPluginException(call.method);
    final args = call.arguments as List;
    _sinks[args[0]]?.call(args[1] as Float32List);
  }

  /// Writes a mono PCM16 WAV to [output], emits PCM chunks, or does both.
  /// Supply an existing parent directory. Callers own the resulting file.
  Future<ChotuResult> synthesize(
    String text, {
    ChotuVoice voice = ChotuVoice.wenjing,
    File? output,
    void Function(Float32List samples)? onPcm,
  }) async {
    if (output == null && onPcm == null) {
      throw ArgumentError('Provide output or onPcm.');
    }
    if (text.trim().isEmpty) return ChotuResult.skipped;
    final id = ++_nextId;
    final epoch = _epoch;
    if (onPcm != null) _sinks[id] = onPcm;
    try {
      final result = await _channel.invokeMethod<int>('synthesize', {
        'text': text,
        'voice': voice.index,
        'path': output?.absolute.path,
        'pcm': onPcm == null ? null : id,
      });
      if (epoch != _epoch) return ChotuResult.cancelled;
      if (result == null || result < 0 || result >= ChotuResult.values.length) {
        throw PlatformException(
          code: 'synthesis',
          message: 'Native status $result',
        );
      }
      return ChotuResult.values[result];
    } finally {
      _sinks.remove(id);
    }
  }

  static double _rate(double value) {
    if (!value.isFinite || value < 0.5 || value > 2.0) {
      throw ArgumentError.value(value, 'speed', 'Expected 0.5 to 2.0');
    }
    return value;
  }

  /// Plays a local WAV. Completes on natural end (true) or interruption (false).
  Future<bool> playFile(File file, {double speed = 1}) async {
    return await _channel.invokeMethod<bool>('play', {
          'path': file.absolute.path,
          'speed': _rate(speed),
        }) ??
        false;
  }

  /// Replaces the current session, speaks one utterance, and removes its WAV.
  Future<ChotuResult> speak(
    String text, {
    ChotuVoice voice = ChotuVoice.wenjing,
    double speed = 1,
  }) async {
    _rate(speed);
    final stopped = stop();
    final epoch = _epoch;
    _pendingSpeed = speed;
    Directory? dir;
    try {
      await stopped;
      if (epoch != _epoch) return ChotuResult.cancelled;
      dir = await Directory.systemTemp.createTemp('chotu-');
      if (epoch != _epoch) return ChotuResult.cancelled;
      final wav = File('${dir.path}/speech.wav');
      final result = await synthesize(text, voice: voice, output: wav);
      if (epoch != _epoch) return ChotuResult.cancelled;
      if (result != ChotuResult.ok) return result;
      // Pause and rate changes may arrive before a native player exists.
      while (_resumeSpeech != null && epoch == _epoch) {
        await _resumeSpeech!.future;
      }
      if (epoch != _epoch) return ChotuResult.cancelled;
      final rate = _pendingSpeed!;
      _pendingSpeed = null;
      return await playFile(wav, speed: rate) && epoch == _epoch
          ? ChotuResult.ok
          : ChotuResult.cancelled;
    } finally {
      if (epoch == _epoch) _clearPending();
      if (dir != null && await dir.exists()) await dir.delete(recursive: true);
    }
  }

  /// Pauses playback without cancelling synthesis.
  Future<void> pause() {
    if (_pendingSpeed != null) _resumeSpeech ??= Completer<void>();
    return _channel.invokeMethod<void>('pause');
  }

  /// Resumes paused playback.
  Future<void> resume() {
    _resumeSpeech?.complete();
    _resumeSpeech = null;
    return _channel.invokeMethod<void>('resume');
  }

  /// Changes playback speed without synthesizing again.
  Future<void> setSpeed(double speed) {
    final rate = _rate(speed);
    if (_pendingSpeed != null) _pendingSpeed = rate;
    return _channel.invokeMethod<void>('speed', rate);
  }

  /// Cancels synthesis, including queued requests, without stopping playback.
  Future<void> cancel() => _invalidate('cancel');

  /// Stops playback and cancels queued and active synthesis.
  Future<void> stop() => _invalidate('stop');

  /// Stops the session and frees the native engine. It can be reopened lazily.
  Future<void> close() => _invalidate('close');

  Future<void> _invalidate(String command) {
    _epoch++;
    _clearPending();
    _sinks.clear();
    return _channel.invokeMethod<void>(command);
  }

  void _clearPending() {
    _pendingSpeed = null;
    _resumeSpeech?.complete();
    _resumeSpeech = null;
  }
}
