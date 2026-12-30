import com.chotu.tts.ChotuTts;
import java.io.*;
import java.nio.*;
import java.util.concurrent.*;

public final class Smoke {
    private static final String TEXT = "重庆银行的行长正在看小说。";
    private static void check(boolean ok) { if (!ok) throw new AssertionError(); }

    private static int run(ChotuTts tts, int voice, File wav, String text, boolean cancel) throws Exception {
        CountDownLatch done = new CountDownLatch(1);
        int[] result = {-1}, samples = {0};
        long[] first = {0};
        long start = System.nanoTime();
        float[] peak = {0};
        tts.synthesize(text, voice, wav, pcm -> {
            if (first[0] == 0) first[0] = System.nanoTime();
            for (float x : pcm) peak[0] = Math.max(peak[0], Math.abs(x));
            samples[0] += pcm.length;
            if (cancel) tts.cancel();
            return true;
        }, status -> { result[0] = status; done.countDown(); });
        check(done.await(45, TimeUnit.SECONDS));
        if (result[0] == ChotuTts.OK) {
            System.out.printf("voice=%d samples=%d first=%.1fms WAV=%.1fms peak=%.3f%n",
                voice, samples[0], (first[0]-start)/1e6, (System.nanoTime()-start)/1e6, peak[0]);
            check(samples[0] > 0 && Float.isFinite(peak[0]) && peak[0] > 0.01f);
            check(wav.length() == samples[0]*2L + 44);
            byte[] data = new byte[44];
            try (DataInputStream stream = new DataInputStream(new FileInputStream(wav))) {
                stream.readFully(data);
            }
            ByteBuffer head = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
            check(head.getInt(24)==24000 && head.getShort(22)==1 && head.getShort(34)==16);
        }
        return result[0];
    }

    public static void main(String[] args) throws Exception {
        File wav = new File(args[0], "朗读.wav");
        long start = System.nanoTime();
        try (ChotuTts tts = new ChotuTts()) {
            System.out.printf("wrapper=%.2fms (lazy model)%n", (System.nanoTime()-start)/1e6);
            check(run(tts, 0, wav, TEXT, false) == ChotuTts.OK);
            long size = wav.length();
            check(run(tts, 1, wav, TEXT, false) == ChotuTts.OK && size != wav.length());
            check(wav.delete());
            check(run(tts, 0, wav, "……", false) == ChotuTts.SKIPPED);
            check(run(tts, 1, wav, "混读 Rust M5 Pro，2.2 毫秒。", true) == ChotuTts.CANCELLED);
            check(!wav.exists());
            check(run(tts, 0, wav, "混读 Rust M5 Pro，2.2 毫秒。", false) == ChotuTts.OK);
            check(wav.delete());
            tts.close();
        }
        try (BufferedReader r = new BufferedReader(new FileReader("/proc/self/status"))) {
            for (String s; (s = r.readLine()) != null;) if (s.startsWith("VmHWM:")) System.out.println(s);
        }
        System.out.println("Chotu Java PASS");
    }
}
