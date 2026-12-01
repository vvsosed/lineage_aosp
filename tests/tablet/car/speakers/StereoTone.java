// Which speaker plays which channel? Run with app_process on the tablet (shell or root):
//   CLASSPATH=/data/local/tmp/stereotone.dex app_process / StereoTone [ROUNDS [AMPLITUDE]]
// Plays, ROUNDS times (2): a low tone (440 Hz) in the LEFT channel only for 2 s, 1 s of silence,
// a high tone (880 Hz) in the RIGHT channel only for 2 s, 1.5 s of silence. Media usage, stereo,
// 48 kHz, through the default output (the speakers when nothing is plugged in). Prints the time
// of each tone so that a reading taken meanwhile can be placed.
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;

public class StereoTone {
    static final int RATE = 48000;

    static void tone(short[] buf, int at, int frames, double hz, double ampl, int channel) {
        int fade = RATE / 50;   // 20 ms in and out
        for (int i = 0; i < frames; i++) {
            double f = Math.min(1.0, Math.min(i, frames - 1 - i) / (double) fade);
            buf[2 * (at + i) + channel] = (short) (ampl * f * 32767 * Math.sin(2 * Math.PI * hz * i / RATE));
        }
    }

    public static void main(String[] args) throws Exception {
        int rounds = args.length > 0 ? Integer.parseInt(args[0]) : 2;
        double ampl = args.length > 1 ? Double.parseDouble(args[1]) : 0.2;
        int seg = 2 * RATE, gap = RATE, tail = RATE * 3 / 2, lead = RATE / 2;
        int roundFrames = seg + gap + seg + tail;
        int frames = lead + rounds * roundFrames;
        short[] buf = new short[frames * 2];
        for (int r = 0; r < rounds; r++) {
            int base = lead + r * roundFrames;
            tone(buf, base, seg, 440, ampl, 0);              // left
            tone(buf, base + seg + gap, seg, 880, ampl, 1);  // right
        }
        AudioTrack track = new AudioTrack.Builder()
                .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
                .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(buf.length * 2).build();
        track.write(buf, 0, buf.length);
        long t0 = System.currentTimeMillis();
        track.play();
        for (int r = 0; r < rounds; r++) {
            long base = t0 + (lead + (long) r * roundFrames) * 1000 / RATE;
            System.out.printf("round %d: LEFT low tone %tT.%<tL, RIGHT high tone %tT.%<tL%n", r + 1,
                    base, base + (long) (seg + gap) * 1000 / RATE);
        }
        Thread.sleep((long) frames * 1000 / RATE + 300);
        track.stop();
        track.release();
        System.out.println("done");
    }
}
