// Android's own media path, run with app_process as root on the device:
//   CodecProbe list                 video decoders of MediaCodecList, with their flags
//   CodecProbe surface FILE [NAME]  the same into a Surface (an ImageReader of YUV_420_888 with
//                                   GPU sampling usage), the way a player's output goes; the
//                                   sums are of the images the Surface received
//   CodecProbe decode FILE [NAME]   decode the video track with the decoder Android picks for
//                                   it (or NAME) into byte buffers; prints the decoder, frames,
//                                   rate, and sums of Y, U and V of frames 0, 30 and 60, which
//                                   are equal for two correct decoders of an 8-bit stream.
//   CodecProbe order FILE NAME [DUR_US]
//                                   decode with NAME into byte buffers and read each output
//                                   frame's number from a band of ten bars at its top (bar k
//                                   white = bit k; the test clips of ordertest.sh have it).
//                                   With DUR_US the input timestamps are sample number x
//                                   DUR_US, in decode order, as an AVI file gives them (Media3's
//                                   AviExtractor); otherwise the file's own. Prints one line
//                                   per output frame (pts in us, frame number) and a summary:
//                                   frames whose number is not the previous one plus one, and
//                                   outputs whose pts is not above the previous one's.
//   CodecProbe audio DATA LIST NAME MIME RATE CHANNELS OUT
//                                   feed the bytes of DATA to decoder NAME in the pieces LIST
//                                   names (one "size timestamp_us" per line), the way a player
//                                   feeds an AVI's sound chunks; write the decoded PCM to OUT
//                                   and print the output buffers' count, samples, and how often
//                                   an output's timestamp is not where the previous one ended
//                                   (beyond 1 ms and beyond 200 ms, Media3's limit).
import android.graphics.Rect;
import java.io.BufferedReader;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.nio.file.Files;
import java.nio.file.Paths;
import android.hardware.HardwareBuffer;
import android.graphics.ImageFormat;
import android.media.Image;
import android.media.ImageReader;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import java.nio.ByteBuffer;

public class CodecProbe {
    static String sum(Image img, int frame) {
        Rect r = img.getCropRect();
        StringBuilder sb = new StringBuilder(" f" + frame + "=");
        for (int p = 0; p < 3; p++) {
            Image.Plane pl = img.getPlanes()[p];
            ByteBuffer d = pl.getBuffer();
            int sh = p == 0 ? 0 : 1;
            long s = 0;
            for (int y = r.top >> sh; y < r.bottom >> sh; y++)
                for (int x = r.left >> sh; x < r.right >> sh; x++)
                    s += d.get(y * pl.getRowStride() + x * pl.getPixelStride()) & 0xff;
            sb.append(p == 0 ? "" : "/").append(s);
        }
        return sb.toString();
    }
    // The frame number of the bar band: rows 0-47, ten bars across the width, white = 1.
    static int code(Image img) {
        Rect r = img.getCropRect();
        Image.Plane pl = img.getPlanes()[0];
        ByteBuffer d = pl.getBuffer();
        int w = r.width(), v = 0;
        for (int k = 0; k < 10; k++) {
            int x = r.left + (2 * k + 1) * w / 20, s = 0;
            for (int y = r.top + 16; y < r.top + 32; y += 4)
                for (int dx = -8; dx <= 8; dx += 4)
                    s += d.get(y * pl.getRowStride() + (x + dx) * pl.getPixelStride()) & 0xff;
            if (s / 20 > 128) v |= 1 << k;
        }
        return v;
    }
    static void audio(String[] a) throws Exception {
        byte[] data = Files.readAllBytes(Paths.get(a[1]));
        java.util.ArrayList<long[]> pieces = new java.util.ArrayList<>();
        try (BufferedReader r = new BufferedReader(new FileReader(a[2]))) {
            for (String l; (l = r.readLine()) != null; ) {
                String[] f = l.trim().split("\\s+");
                if (f.length == 2) pieces.add(new long[] { Long.parseLong(f[0]), Long.parseLong(f[1]) });
            }
        }
        int rate = Integer.parseInt(a[5]), ch = Integer.parseInt(a[6]);
        MediaFormat fmt = MediaFormat.createAudioFormat(a[4], rate, ch);
        int maxPiece = 0;
        for (long[] p : pieces) maxPiece = (int) Math.max(maxPiece, p[0]);
        fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, maxPiece);   // as Media3 does from the chunk sizes
        MediaCodec c = MediaCodec.createByCodecName(a[3]);
        c.configure(fmt, null, null, 0);
        c.start();
        FileOutputStream out = new FileOutputStream(a[7]);
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        int next = 0, off = 0, buffers = 0, gaps1 = 0, gaps200 = 0, back = 0, outCh = ch, outRate = rate;
        long samples = 0, expect = Long.MIN_VALUE, firstTs = Long.MIN_VALUE;
        boolean inEos = false;
        while (true) {
            if (!inEos) {
                int ii = c.dequeueInputBuffer(10000);
                if (ii >= 0) {
                    if (next == pieces.size()) {
                        c.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inEos = true;
                    } else {
                        int n = (int) pieces.get(next)[0];
                        ByteBuffer b = c.getInputBuffer(ii);
                        b.put(data, off, n);
                        c.queueInputBuffer(ii, 0, n, pieces.get(next)[1], 0);
                        off += n; next++;
                    }
                }
            }
            int oi = c.dequeueOutputBuffer(info, 10000);
            if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                MediaFormat of = c.getOutputFormat();
                outCh = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                outRate = of.getInteger(MediaFormat.KEY_SAMPLE_RATE);
                System.out.println("output format: " + of);
                continue;
            }
            if (oi < 0) continue;
            if (info.size > 0) {
                ByteBuffer b = c.getOutputBuffer(oi);
                byte[] pcm = new byte[info.size];
                b.position(info.offset); b.get(pcm);
                out.write(pcm);
                long n = info.size / (2L * outCh);
                if (firstTs == Long.MIN_VALUE) firstTs = info.presentationTimeUs;
                if (expect != Long.MIN_VALUE) {
                    long d = Math.abs(info.presentationTimeUs - expect);
                    if (d > 1000 && gaps1++ < 5)
                        System.out.printf("  jump: a buffer at %d us where the sound before ended at %d us (%+.1f ms)%n",
                                info.presentationTimeUs, expect, (info.presentationTimeUs - expect) / 1000.0);
                    if (d > 200000) gaps200++;
                    if (info.presentationTimeUs < expect - 1000) back++;
                }
                expect = info.presentationTimeUs + n * 1000000L / outRate;
                samples += n; buffers++;
            }
            c.releaseOutputBuffer(oi, false);
            if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
        }
        out.close();
        System.out.printf("%s: %d pieces in, %d buffers out, %d samples of %d channels at %d Hz (%.3f s), first ts %d, "
                + "last ends at %d; timestamp off the previous end: %d beyond 1 ms, %d beyond 200 ms, %d backwards%n",
                a[3], pieces.size(), buffers, samples, outCh, outRate, samples / (double) outRate, firstTs, expect,
                gaps1, gaps200, back);
        c.stop(); c.release();
    }
    // tab-ffmpeg-2026-11-30: every codec of MediaCodecList.ALL_CODECS, one line per type, in
    // list order: "name type encoder|decoder".
    static void all() {
        for (MediaCodecInfo i : new MediaCodecList(MediaCodecList.ALL_CODECS).getCodecInfos())
            for (String t : i.getSupportedTypes())
                System.out.println(i.getName() + " " + t + " " + (i.isEncoder() ? "encoder" : "decoder"));
    }
    // tab-ffmpeg-2026-11-30: encode 60 synthetic 640x480 frames to video/avc with NAME ("first":
    // the first video/avc encoder of the list, the one MediaRecorder would take); prints
    // "encoder=NAME frames=N bytes=M" (N counts output buffers that are not codec config).
    static void encode(String want) throws Exception {
        String name = want;
        if (want.equals("first")) {
            name = null;
            for (MediaCodecInfo i : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (!i.isEncoder()) continue;
                for (String t : i.getSupportedTypes()) if (t.equals("video/avc") && name == null) name = i.getName();
            }
        }
        MediaFormat f = MediaFormat.createVideoFormat("video/avc", 640, 480);
        f.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
        f.setInteger(MediaFormat.KEY_BIT_RATE, 2000000);
        f.setInteger(MediaFormat.KEY_FRAME_RATE, 30);
        f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
        MediaCodec c = MediaCodec.createByCodecName(name);
        c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        c.start();
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        int in = 0, frames = 0;
        long bytes = 0;
        boolean done = false;
        long deadline = System.nanoTime() + 30_000_000_000L;
        while (!done && System.nanoTime() < deadline) {
            if (in <= 60) {
                int ii = c.dequeueInputBuffer(10000);
                if (ii >= 0) {
                    if (in == 60) {
                        c.queueInputBuffer(ii, 0, 0, in * 33333L, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                    } else {
                        Image img = c.getInputImage(ii);
                        for (int p = 0; p < 3; p++) {
                            Image.Plane pl = img.getPlanes()[p];
                            ByteBuffer d = pl.getBuffer();
                            int w = p == 0 ? 640 : 320, h = p == 0 ? 480 : 240;
                            for (int y = 0; y < h; y++)
                                for (int x = 0; x < w; x++)
                                    d.put(y * pl.getRowStride() + x * pl.getPixelStride(),
                                          (byte) (p == 0 ? (x + y + 4 * in) : 128));
                        }
                        c.queueInputBuffer(ii, 0, 640 * 480 * 3 / 2, in * 33333L, 0);
                    }
                    in++;
                }
            }
            int oi = c.dequeueOutputBuffer(info, 10000);
            if (oi >= 0) {
                if ((info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 && info.size > 0) frames++;
                bytes += info.size;
                if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) done = true;
                c.releaseOutputBuffer(oi, false);
            }
        }
        c.stop();
        c.release();
        System.out.println("encoder=" + name + " frames=" + frames + " bytes=" + bytes
                + (done ? "" : " (no end of stream within 30 s)"));
    }

    // seek FILE NAME FRAME_US file|avi: decode 40 pictures, flush, seek the extractor to the key
    // frame before 70 % of the stream and go on, as a player does. Before and after the seek each
    // picture must follow the one before, and its time must be its frame number x FRAME_US plus
    // the first picture's offset (within 1 ms). The key frame's number is the first picture's
    // after the seek (FFmpeg outputs no leading B-frame whose earlier reference is gone; a
    // clip's own timestamps can be off, as libxvid's are by one frame); 60 pictures after the
    // seek are checked, which keeps clear of a clip's end (libxvid drops its last two). With
    // "avi", inputs are stamped with their decode-order index x FRAME_US, as Media3 stamps AVI
    // chunks.
    static void seek(String[] a) throws Exception {
        String file = a[1], name = a[2];
        long D = Long.parseLong(a[3]);
        boolean avi = a[4].equals("avi");
        MediaExtractor ex = new MediaExtractor();
        ex.setDataSource(file);
        MediaFormat fmt = null;
        for (int i = 0; i < ex.getTrackCount(); i++) {
            MediaFormat f = ex.getTrackFormat(i);
            if (f.getString(MediaFormat.KEY_MIME).startsWith("video/")) { ex.selectTrack(i); fmt = f; break; }
        }
        java.util.ArrayList<Long> times = new java.util.ArrayList<>();
        while (ex.getSampleTrackIndex() >= 0) { times.add(ex.getSampleTime()); ex.advance(); }
        long t0s = java.util.Collections.min(times), t1s = java.util.Collections.max(times);
        ex.seekTo(t0s, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
        MediaCodec c = MediaCodec.createByCodecName(name);
        c.configure(fmt, null, null, 0);
        c.start();
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        long inIndex = 0, off = Long.MIN_VALUE, maxOff = 0, lastPts = Long.MIN_VALUE;
        int before = 0, bBreaks = 0, after = 0, aBreaks = 0, leading = 0, prev = -1, from = -1, keyCode = -1, ptsBreaks = 0;
        boolean inEos = false, seeked = false;
        long deadline = System.nanoTime() + 60_000_000_000L;
        while (System.nanoTime() < deadline) {
            if (!inEos) {
                int ii = c.dequeueInputBuffer(10000);
                if (ii >= 0) {
                    int n = ex.readSampleData(c.getInputBuffer(ii), 0);
                    if (n < 0) { c.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inEos = true; }
                    else { c.queueInputBuffer(ii, 0, n, avi ? inIndex * D : ex.getSampleTime(), 0); inIndex++; ex.advance(); }
                }
            }
            int oi = c.dequeueOutputBuffer(info, 10000);
            if (oi < 0) continue;
            boolean eos = (info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
            if (info.size > 0) {
                Image img = c.getOutputImage(oi);
                int code = code(img);
                img.close();
                long pts = info.presentationTimeUs;
                if (off == Long.MIN_VALUE) off = pts - code * D;
                if (!seeked) {
                    if (prev >= 0 && code != prev + 1) bBreaks++;
                    before++;
                } else {
                    if (keyCode < 0) keyCode = code;
                    if (prev >= 0 && code != prev + 1) aBreaks++;
                    after++;
                }
                maxOff = Math.max(maxOff, Math.abs(pts - code * D - off));
                if (lastPts != Long.MIN_VALUE && pts <= lastPts) ptsBreaks++;
                prev = code; lastPts = pts;
            }
            c.releaseOutputBuffer(oi, false);
            if (eos || after >= 60) break;
            if (!seeked && before == 40) {
                c.flush();
                from = prev;
                ex.seekTo(t0s + (t1s - t0s) * 7 / 10, MediaExtractor.SEEK_TO_PREVIOUS_SYNC);
                inIndex = times.indexOf(ex.getSampleTime());
                prev = -1; lastPts = Long.MIN_VALUE; inEos = false; seeked = true;
            }
        }
        System.out.printf("%s: %s, stamps %s, seek from code %d to key code %d: before %d outputs %d breaks, "
                + "after %d outputs (%d leading dropped) %d breaks, max offset %d us, %d pts not increasing%n",
                file, name, avi ? "avi" : "file", from, keyCode, before, bBreaks, after, leading, aBreaks, maxOff, ptsBreaks);
        c.stop(); c.release();
    }

    // afile FILE NAME: decode the first sound track of a container through MediaExtractor (with
    // its setup data, csd-0) and count the samples.
    static void afile(String[] a) throws Exception {
        MediaExtractor ex = new MediaExtractor();
        ex.setDataSource(a[1]);
        MediaFormat fmt = null;
        for (int i = 0; i < ex.getTrackCount(); i++) {
            MediaFormat f = ex.getTrackFormat(i);
            if (f.getString(MediaFormat.KEY_MIME).startsWith("audio/")) { ex.selectTrack(i); fmt = f; break; }
        }
        MediaCodec c = MediaCodec.createByCodecName(a[2]);
        c.configure(fmt, null, null, 0);
        c.start();
        int ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT), rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE), bps = 2;
        long bytes = 0;
        boolean inEos = false;
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        long deadline = System.nanoTime() + 30_000_000_000L;
        while (System.nanoTime() < deadline) {
            if (!inEos) {
                int ii = c.dequeueInputBuffer(10000);
                if (ii >= 0) {
                    int n = ex.readSampleData(c.getInputBuffer(ii), 0);
                    if (n < 0) { c.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inEos = true; }
                    else { c.queueInputBuffer(ii, 0, n, ex.getSampleTime(), 0); ex.advance(); }
                }
            }
            int oi = c.dequeueOutputBuffer(info, 10000);
            if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                MediaFormat of = c.getOutputFormat();
                ch = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                rate = of.getInteger(MediaFormat.KEY_SAMPLE_RATE);
                if (of.containsKey(MediaFormat.KEY_PCM_ENCODING))
                    bps = of.getInteger(MediaFormat.KEY_PCM_ENCODING) == android.media.AudioFormat.ENCODING_PCM_FLOAT ? 4 : 2;
                continue;
            }
            if (oi < 0) continue;
            bytes += info.size;
            c.releaseOutputBuffer(oi, false);
            if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
        }
        System.out.printf("%s: %s, %d samples of %d channels at %d Hz%n", a[1], a[2], bytes / (bps * ch), ch, rate);
        c.stop(); c.release();
    }

    // aenc NAME|first: encode 5 s of a stereo tone at 48 kHz into AAC-LC, 128 kbit/s.
    static void aenc(String want) throws Exception {
        String name = want;
        if (want.equals("first")) {
            for (MediaCodecInfo i : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (!i.isEncoder()) continue;
                for (String t : i.getSupportedTypes()) if (t.equalsIgnoreCase("audio/mp4a-latm")) { name = i.getName(); break; }
                if (!name.equals("first")) break;
            }
        }
        MediaFormat f = MediaFormat.createAudioFormat("audio/mp4a-latm", 48000, 2);
        f.setInteger(MediaFormat.KEY_BIT_RATE, 128000);
        f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC);
        f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384);
        MediaCodec c = MediaCodec.createByCodecName(name);
        c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        c.start();
        long total = 5L * 48000, done = 0, bytes = 0;
        int frames = 0;
        boolean inEos = false;
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        long deadline = System.nanoTime() + 30_000_000_000L;
        while (System.nanoTime() < deadline) {
            if (!inEos) {
                int ii = c.dequeueInputBuffer(10000);
                if (ii >= 0) {
                    ByteBuffer b = c.getInputBuffer(ii);
                    b.order(java.nio.ByteOrder.LITTLE_ENDIAN);
                    int n = (int) Math.min(1024, total - done);
                    if (n <= 0) { c.queueInputBuffer(ii, 0, 0, done * 1000000 / 48000, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inEos = true; }
                    else {
                        for (int k = 0; k < n; k++) {
                            short v = (short) (8000 * Math.sin(2 * Math.PI * 440 * (done + k) / 48000.0));
                            b.putShort(v); b.putShort(v);
                        }
                        c.queueInputBuffer(ii, 0, n * 4, done * 1000000 / 48000, 0);
                        done += n;
                    }
                }
            }
            int oi = c.dequeueOutputBuffer(info, 10000);
            if (oi < 0) continue;
            if (info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) { frames++; bytes += info.size; }
            c.releaseOutputBuffer(oi, false);
            if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
        }
        System.out.println("encoder=" + name + " frames=" + frames + " bytes=" + bytes);
        c.stop(); c.release();
    }

    // player FILE: play FILE with android.media.MediaPlayer (decoded in mediaserver), the picture
    // into an ImageReader, the sound at volume 0; count the pictures and follow the position.
    static void player(String file) throws Exception {
        ImageReader reader = ImageReader.newInstance(1280, 720, ImageFormat.YUV_420_888, 4,
                HardwareBuffer.USAGE_CPU_READ_OFTEN | HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE);
        android.media.MediaPlayer mp = new android.media.MediaPlayer();
        // Every public file or descriptor entry point asks the app's context for the media
        // provider's id (FileUtils.convertToModernFd), and app_process has no context: hand the
        // player the bytes through a MediaDataSource instead.
        final java.io.RandomAccessFile raf = new java.io.RandomAccessFile(file, "r");
        mp.setDataSource(new android.media.MediaDataSource() {
            @Override public synchronized int readAt(long at, byte[] buf, int off, int size) throws java.io.IOException {
                if (at >= raf.length()) return -1;
                raf.seek(at);
                return raf.read(buf, off, size);
            }
            @Override public long getSize() throws java.io.IOException { return raf.length(); }
            @Override public void close() throws java.io.IOException { raf.close(); }
        });
        mp.setSurface(reader.getSurface());
        mp.setVolume(0f, 0f);
        mp.prepare();
        int dur = mp.getDuration(), pos = 0, frames = 0;
        long t0 = System.nanoTime();
        mp.start();
        while ((System.nanoTime() - t0) / 1_000_000 < dur + 8000) {
            Image img;
            while ((img = reader.acquireNextImage()) != null) { frames++; img.close(); }
            pos = Math.max(pos, mp.getCurrentPosition());
            if (!mp.isPlaying() && (System.nanoTime() - t0) / 1_000_000 > 500) break;
            Thread.sleep(5);
        }
        Image img;
        while ((img = reader.acquireNextImage()) != null) { frames++; img.close(); }
        pos = Math.max(pos, mp.getCurrentPosition());
        System.out.printf("player %s: %d frames, position %d of %d ms, %.1f s%n", file, frames, pos, dur,
                (System.nanoTime() - t0) / 1e9);
        mp.release();
        reader.close();
    }

    public static void main(String[] args) throws Exception {
        if (args[0].equals("seek")) { seek(args); return; }
        if (args[0].equals("afile")) { afile(args); return; }
        if (args[0].equals("aenc")) { aenc(args[1]); return; }
        if (args[0].equals("player")) { player(args[1]); return; }
        if (args[0].equals("all")) { all(); return; }
        if (args[0].equals("encode")) { encode(args[1]); return; }
        if (args[0].equals("list")) {
            for (MediaCodecInfo i : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (i.isEncoder()) continue;
                for (String t : i.getSupportedTypes()) {
                    if (!t.startsWith("video/")) continue;
                    MediaCodecInfo.VideoCapabilities vc = i.getCapabilitiesForType(t).getVideoCapabilities();
                    System.out.println(i.getName() + " " + t + " hardware=" + i.isHardwareAccelerated()
                            + " softwareOnly=" + i.isSoftwareOnly() + " vendor=" + i.isVendor()
                            + " max=" + vc.getSupportedWidths().getUpper() + "x" + vc.getSupportedHeights().getUpper()
                            + " 3840x2160@30=" + vc.areSizeAndRateSupported(3840, 2160, 30));
                }
            }
            return;
        }
        if (args[0].equals("audio")) { audio(args); return; }
        MediaExtractor ex = new MediaExtractor();
        ex.setDataSource(args[1]);
        int track = -1;
        MediaFormat fmt = null;
        for (int i = 0; i < ex.getTrackCount(); i++) {
            MediaFormat f = ex.getTrackFormat(i);
            if (f.getString(MediaFormat.KEY_MIME).startsWith("video/")) { track = i; fmt = f; break; }
        }
        ex.selectTrack(track);
        String name = args.length > 2 ? args[2]
                : new MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(fmt);
        boolean toSurface = args[0].equals("surface");
        boolean order = args[0].equals("order");
        long durUs = order && args.length > 3 ? Long.parseLong(args[3]) : 0;
        long inIndex = 0, lastPts = Long.MIN_VALUE;
        int prevCode = -1, codeBreaks = 0, ptsBreaks = 0, inputs = 0;
        StringBuilder lines = new StringBuilder();
        ImageReader reader = null;
        if (toSurface) {
            reader = ImageReader.newInstance(fmt.getInteger(MediaFormat.KEY_WIDTH),
                    fmt.getInteger(MediaFormat.KEY_HEIGHT), ImageFormat.YUV_420_888, 3,
                    HardwareBuffer.USAGE_CPU_READ_OFTEN | HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE);
        }
        MediaCodec c = MediaCodec.createByCodecName(name);
        c.configure(fmt, toSurface ? reader.getSurface() : null, null, 0);
        c.start();
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        long t0 = System.nanoTime();
        int frames = 0;
        boolean inEos = false;
        StringBuilder sums = new StringBuilder();
        String outFormat = "";
        while (true) {
            if (!inEos) {
                int ii = c.dequeueInputBuffer(10000);
                if (ii >= 0) {
                    ByteBuffer b = c.getInputBuffer(ii);
                    int n = ex.readSampleData(b, 0);
                    if (n < 0) { c.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inEos = true; }
                    else {
                        long ts = durUs > 0 ? inIndex * durUs : ex.getSampleTime();
                        inIndex++; inputs++;
                        c.queueInputBuffer(ii, 0, n, ts, 0); ex.advance();
                    }
                }
            }
            int oi = c.dequeueOutputBuffer(info, 10000);
            if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) { outFormat = c.getOutputFormat().toString(); continue; }
            if (oi < 0) continue;
            if (toSurface) {
                boolean show = info.size > 0 || (info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) == 0;
                c.releaseOutputBuffer(oi, show);
                if (show) {
                    Image img = null;
                    for (int w = 0; w < 200 && img == null; w++) {
                        img = reader.acquireNextImage();
                        if (img == null) Thread.sleep(5);
                    }
                    if (img != null) {
                        if (frames == 0) outFormat = "surface image format 0x" + Integer.toHexString(img.getFormat())
                                + ", pixel stride of U " + img.getPlanes()[1].getPixelStride();
                        if (frames == 0 || frames == 30 || frames == 60) sums.append(sum(img, frames));
                        img.close();
                        frames++;
                    } else {
                        sums.append(" (no image for frame ").append(frames).append(")");
                    }
                }
                if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
                continue;
            }
            if (info.size > 0 && order) {
                Image img = c.getOutputImage(oi);
                int code = code(img);
                img.close();
                if (prevCode >= 0 && code != ((prevCode + 1) & 1023)) codeBreaks++;
                if (lastPts != Long.MIN_VALUE && info.presentationTimeUs <= lastPts) ptsBreaks++;
                lines.append("o ").append(info.presentationTimeUs).append(' ').append(code).append('\n');
                prevCode = code; lastPts = info.presentationTimeUs;
                frames++;
            } else if (info.size > 0) {
                if (frames == 0 || frames == 30 || frames == 60) {
                    Image img = c.getOutputImage(oi);
                    Rect r = img.getCropRect();
                    sums.append(" f").append(frames).append("=");
                    for (int p = 0; p < 3; p++) {
                        Image.Plane pl = img.getPlanes()[p];
                        ByteBuffer d = pl.getBuffer();
                        int sh = p == 0 ? 0 : 1;
                        long s = 0;
                        for (int y = r.top >> sh; y < r.bottom >> sh; y++)
                            for (int x = r.left >> sh; x < r.right >> sh; x++)
                                s += d.get(y * pl.getRowStride() + x * pl.getPixelStride()) & 0xff;
                        sums.append(p == 0 ? "" : "/").append(s);
                    }
                    img.close();
                }
                frames++;
            }
            c.releaseOutputBuffer(oi, false);
            if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
        }
        double s = (System.nanoTime() - t0) / 1e9;
        if (order) {
            System.out.print(lines);
            System.out.printf("%s: %s, timestamps %s, %d inputs, %d outputs, %d number breaks, %d pts not increasing, %.2f s%n",
                    args[1], name, durUs > 0 ? "in decode order (" + durUs + " us)" : "of the file",
                    inputs, frames, codeBreaks, ptsBreaks, s);
            c.stop(); c.release();
            return;
        }
        System.out.printf("%s: %s, %d frames in %.2f s = %.0f fps;%s%s%n", args[1], name, frames, s, frames / s, sums,
                toSurface ? " [" + outFormat + "]" : "");
        c.stop();
        c.release();
    }
}
