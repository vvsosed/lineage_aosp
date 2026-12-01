// Is the speaker making sound? Run with app_process as root on the tablet:
//   CLASSPATH=/data/local/tmp/soundcheck.dex app_process / SoundCheck [HZ [SECONDS [AMPLITUDE]]]
// Plays a sine tone of HZ (1000) for SECONDS (2) at AMPLITUDE (0.25 of full scale) as media
// through the default output (the speaker when nothing is plugged in) while the default
// microphone records, and compares the tone's level in the recording while it plays with the
// level at that frequency in the half second before it started (Goertzel, dBFS).
// Prints one line "RESULT heard|silent tone=X dBFS before=Y dBFS diff=D dB".
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.AudioTrack;
import android.media.MediaRecorder;

public class SoundCheck {
    static final int RATE = 48000;

    static double goertzelDb(short[] s, int from, int to, double hz) {
        double w = 2 * Math.PI * hz / RATE, c = 2 * Math.cos(w), p1 = 0, p2 = 0;
        int n = to - from;
        for (int i = from; i < to; i++) {
            double p0 = s[i] / 32768.0 + c * p1 - p2;
            p2 = p1; p1 = p0;
        }
        double power = p1 * p1 + p2 * p2 - c * p1 * p2;
        double amp = 2 * Math.sqrt(Math.max(power, 1e-30)) / n;   // amplitude of the sine, 1 = full scale
        return 20 * Math.log10(amp);
    }

    public static void main(String[] args) throws Exception {
        double hz = args.length > 0 ? Double.parseDouble(args[0]) : 1000;
        double secs = args.length > 1 ? Double.parseDouble(args[1]) : 2;
        double ampl = args.length > 2 ? Double.parseDouble(args[2]) : 0.25;

        int recMin = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
        String srcEnv = System.getenv("SOURCE");
        int source = srcEnv != null ? Integer.parseInt(srcEnv) : MediaRecorder.AudioSource.UNPROCESSED;
        AudioRecord rec = new AudioRecord(source, RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, Math.max(recMin, RATE));
        if (rec.getState() != AudioRecord.STATE_INITIALIZED) { System.out.println("RESULT error: recorder not initialised"); System.exit(1); }

        int frames = (int) (secs * RATE);
        short[] tone = new short[frames * 2];
        for (int i = 0; i < frames; i++) {
            int k = i % (RATE / 2);                       // pulses: 0.25 s on, 0.25 s off
            double fade = k < RATE / 4 ? Math.min(1.0, Math.min(k, RATE / 4 - 1 - k) / (0.01 * RATE)) : 0;
            short v = (short) (ampl * fade * 32767 * Math.sin(2 * Math.PI * hz * i / RATE));
            tone[2 * i] = v; tone[2 * i + 1] = v;
        }
        AudioTrack track = new AudioTrack.Builder()
                .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
                .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(tone.length * 2).build();
        track.write(tone, 0, tone.length);

        int total = (int) ((secs + 1.5) * RATE);
        short[] got = new short[total];
        rec.startRecording();
        int n = 0, toneStart = -1;
        long t0 = System.nanoTime();
        while (n < total) {
            if (toneStart < 0 && n >= RATE * 7 / 10) { toneStart = n; track.play(); }
            int r = rec.read(got, n, Math.min(1024, total - n));
            if (r <= 0) { System.out.println("RESULT error: read " + r); System.exit(1); }
            n += r;
        }
        rec.stop(); rec.release(); track.stop(); track.release();
        int beforeFrom = RATE / 10, beforeTo = RATE * 6 / 10;
        int toneFrom = toneStart + RATE * 4 / 10, toneTo = Math.min(n, toneStart + frames - RATE / 10);
        double before = goertzelDb(got, beforeFrom, beforeTo, hz);
        double during = goertzelDb(got, toneFrom, toneTo, hz);
        double peak = 0;
        for (int i = toneFrom; i < toneTo; i++) peak = Math.max(peak, Math.abs(got[i] / 32768.0));
        System.out.printf("RESULT %s tone=%.1f dBFS before=%.1f dBFS diff=%.1f dB (peak during %.3f, %.0f Hz, %.1f s)%n",
                during - before > 15 ? "heard" : "silent", during, before, during - before, peak, hz, secs);
        // the output reaches the microphone some time after play(): find the delay that gives the
        // strongest pulse train, then print each pulse's level and the gap after it
        int bestLag = 0; double best = -1e9;
        for (int lag = 0; lag < RATE / 2; lag += RATE / 200) {
            double sum = 0;
            for (int w = toneStart + lag; w + RATE / 4 <= Math.min(n, toneStart + lag + 4 * RATE / 2); w += RATE / 2)
                sum += Math.pow(10, goertzelDb(got, w, w + RATE / 4, hz) / 10);
            if (sum > best) { best = sum; bestLag = lag; }
        }
        StringBuilder sb = new StringBuilder(String.format("PULSES (delay %d ms, source %d) dBFS on/off:", bestLag * 1000 / RATE, source));
        for (int w = toneStart + bestLag; w + RATE / 2 <= Math.min(n, toneStart + bestLag + frames); w += RATE / 2)
            sb.append(String.format(" %.0f/%.0f", goertzelDb(got, w + RATE / 50, w + RATE / 4 - RATE / 50, hz),
                    goertzelDb(got, w + RATE / 4 + RATE / 50, w + RATE / 2 - RATE / 50, hz)));
        System.out.println(sb);
        System.out.flush();
        System.exit(0);   // the binder threads would keep app_process alive
    }
}
