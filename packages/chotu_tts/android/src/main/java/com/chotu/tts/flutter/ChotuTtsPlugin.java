package com.chotu.tts.flutter;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.media.PlaybackParams;
import android.os.Handler;
import android.os.Looper;

import com.chotu.tts.ChotuTts;

import java.io.File;
import java.io.IOException;
import java.util.Arrays;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.Result;

/** All state except the native synthesis callback is owned by the main thread. */
public final class ChotuTtsPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private final Handler main = new Handler(Looper.getMainLooper());
    private MethodChannel channel;
    private ChotuTts engine;
    private AudioManager audio;
    private MediaPlayer player;
    private Result playback;
    private float speed;
    private boolean prepared;
    private boolean paused;
    private final AudioManager.OnAudioFocusChangeListener focus = change -> {
        if (change < 0) finish(false, null);
    };

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        audio = (AudioManager) binding.getApplicationContext().getSystemService(Context.AUDIO_SERVICE);
        channel = new MethodChannel(binding.getBinaryMessenger(), "com.chotu.tts/flutter");
        channel.setMethodCallHandler(this);
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
        close();
    }

    private void close() {
        finish(false, null);
        if (engine != null) engine.close();
        engine = null;
    }

    @Override public void onMethodCall(MethodCall call, Result result) {
        try {
            switch (call.method) {
                case "synthesize": {
                    String text = call.argument("text");
                    Integer voice = call.argument("voice");
                    String path = call.argument("path");
                    Number id = call.argument("pcm");
                    if (text == null || voice == null || (path == null && id == null)) {
                        result.error("invalid", "Missing synthesis argument", null);
                        return;
                    }
                    if (engine == null) engine = new ChotuTts();
                    final MethodChannel owner = channel;
                    engine.synthesize(text, voice, path == null ? null : new File(path),
                        id == null ? null : samples -> {
                            main.post(() -> {
                                if (channel == owner) owner.invokeMethod("pcm", Arrays.asList(id, samples));
                            });
                            return true;
                        }, status -> main.post(() -> {
                            if (channel == owner) result.success(status);
                        }));
                    return;
                }
                case "play":
                    play(call, result);
                    return;
                case "speed":
                    speed = ((Number)call.arguments).floatValue();
                    // setPlaybackParams with a non-zero speed also resumes MediaPlayer.
                    if (prepared && !paused) start();
                    break;
                case "pause":
                    paused = true;
                    if (prepared) player.pause();
                    break;
                case "resume":
                    if (prepared && paused) start();
                    paused = false;
                    break;
                case "cancel":
                    if (engine != null) engine.cancel();
                    break;
                case "stop":
                    if (engine != null) engine.cancel();
                    finish(false, null);
                    break;
                case "close":
                    close();
                    break;
                default:
                    result.notImplemented();
                    return;
            }
            result.success(null);
        } catch (RuntimeException | LinkageError e) {
            if (playback != null) finish(false, "Playback failed");
            result.error("native", e.getClass().getSimpleName(), null);
        }
    }

    private void start() {
        player.setPlaybackParams(new PlaybackParams().setPitch(1f).setSpeed(speed));
        player.start();
    }

    @SuppressWarnings("deprecation") // One focus API for Android 7 and later.
    private void play(MethodCall call, Result result) {
        finish(false, null);
        String path = call.argument("path");
        speed = ((Number) call.argument("speed")).floatValue();
        if (path == null || !new File(path).isFile()) {
            result.error("file", "Missing local WAV", null);
            return;
        }
        if (audio.requestAudioFocus(focus, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            result.error("focus", "Audio focus unavailable", null);
            return;
        }
        playback = result;
        paused = false;
        try {
            player = new MediaPlayer();
            player.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build());
            player.setOnCompletionListener(p -> { if (p == player) finish(true, null); });
            player.setOnErrorListener((p, what, extra) -> {
                if (p == player) finish(false, "Cannot play WAV");
                return true;
            });
            player.setOnPreparedListener(p -> {
                if (p != player) return;
                prepared = true;
                try { if (!paused) start(); }
                catch (RuntimeException error) { finish(false, "Cannot start playback"); }
            });
            player.setDataSource(path);
            player.prepareAsync();
        } catch (IOException | RuntimeException error) {
            finish(false, "Cannot prepare WAV");
        }
    }

    @SuppressWarnings("deprecation")
    private void finish(boolean completed, String error) {
        Result pending = playback;
        playback = null;
        prepared = false;
        if (player != null) player.release();
        player = null;
        if (pending == null) return;
        audio.abandonAudioFocus(focus);
        if (channel == null) return;
        if (error == null) pending.success(completed);
        else pending.error("playback", error, null);
    }
}
