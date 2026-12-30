package com.chotu.tts;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.util.Objects;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One reusable offline voice engine. All callbacks run on the synthesis thread. */
public final class ChotuTts implements AutoCloseable {
    static { System.loadLibrary("chotu_tts"); }

    public static final int WENJING = 0, ZHEYUAN = 1;
    public static final int OK = 0, SKIPPED = 1, CANCELLED = 2, INVALID = 3, FAILED = 4, IO_ERROR = 5;
    public static final int SAMPLE_RATE = 24000;

    /** Return false to cancel. Samples are mono, 24 kHz. */
    public interface PcmSink { boolean onPcm(float[] samples); }
    public interface Completion { void onComplete(int result); }

    private final ExecutorService worker = Executors.newSingleThreadExecutor(r -> new Thread(r, "ChotuTts"));
    private long handle = nativeCreate();
    private long generation;

    public ChotuTts() {
        if (handle == 0) throw new IllegalStateException("Cannot initialize Chotu");
    }

    /** Provide a WAV file in an existing directory, a PCM sink, or both. */
    public synchronized void synthesize(String text, int voice, File wav, PcmSink sink, Completion completion) {
        if (handle == 0) throw new IllegalStateException("Chotu is closed");
        Objects.requireNonNull(completion);
        final long id = handle, epoch = generation;
        worker.execute(() -> {
            int result = INVALID;
            try {
                if (text != null && (wav != null || sink != null)) {
                    byte[] dest = wav == null ? null : wav.getAbsolutePath().getBytes(StandardCharsets.UTF_8);
                    result = nativeRun(id, epoch, text.getBytes(StandardCharsets.UTF_8), voice, dest, sink);
                }
            } catch (RuntimeException error) {
                result = FAILED;
            }
            synchronized (ChotuTts.this) {
                if (generation != epoch || handle != id) result = CANCELLED;
            }
            completion.onComplete(result);
        });
    }

    /** Cancel all queued and in-progress utterances without discarding the loaded model. */
    public synchronized void cancel() {
        if (handle != 0) generation = nativeCancel(handle);
    }

    @Override public synchronized void close() {
        if (handle == 0) return;
        nativeDestroy(handle);
        handle = 0;
        worker.shutdown();
    }

    private static native long nativeCreate();
    private static native long nativeCancel(long id);
    private static native void nativeDestroy(long id);
    private static native int nativeRun(long id, long epoch, byte[] text, int voice, byte[] path, PcmSink sink);
}
