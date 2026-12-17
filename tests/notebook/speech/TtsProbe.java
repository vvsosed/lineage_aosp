/*
 * Test app: does Android's text-to-speech work, as an app uses it? Prints the engine that
 * Android gives an app that names none, its voices, and what setLanguage answers for each
 * language; then has the engine speak a sentence into a WAV file, which wavcheck.py on the PC
 * looks at. ttscheck.sh builds, installs, runs and removes it. An app, not an app_process
 * program like the other probes: TextToSpeech reads Settings, which only an app may.
 */
package local.test.ttsprobe;

import android.app.Activity;
import android.app.Instrumentation;
import android.os.Bundle;
import android.speech.tts.TextToSpeech;
import android.speech.tts.UtteranceProgressListener;
import android.speech.tts.Voice;
import java.io.File;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

public class TtsProbe extends Instrumentation {
    private String[] langs;
    private int wait;   // seconds for one sentence; the first one downloads the voice

    @Override public void onCreate(Bundle args) {
        langs = args.getString("langs", "en-US").split(",");
        wait = Integer.parseInt(args.getString("wait", "60"));
        start();
    }

    private void say(String s) {
        Bundle b = new Bundle();
        b.putString(Instrumentation.REPORT_KEY_STREAMRESULT, s + "\n");
        sendStatus(0, b);
    }

    @Override public void onStart() {
        try { run(); } catch (Throwable t) { say("FAIL " + t); }
        finish(Activity.RESULT_OK, new Bundle());
    }

    private void run() throws Exception {
        CountDownLatch init = new CountDownLatch(1);
        int[] status = {-99};
        long t0 = System.currentTimeMillis();
        TextToSpeech tts = new TextToSpeech(getTargetContext(), s -> { status[0] = s; init.countDown(); });
        init.await(30, TimeUnit.SECONDS);
        say("engine " + tts.getDefaultEngine() + ", status " + status[0] + " after " + (System.currentTimeMillis() - t0) + " ms");
        if (status[0] != TextToSpeech.SUCCESS) { say("FAIL no speech engine"); return; }
        Map<String, int[]> n = new TreeMap<>();
        if (tts.getVoices() != null) for (Voice v : tts.getVoices()) {
            int[] c = n.computeIfAbsent(v.getLocale().toLanguageTag(), k -> new int[3]);
            if (v.isNetworkConnectionRequired()) c[2]++;
            else if (v.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)) c[1]++;
            else c[0]++;
        }
        StringBuilder have = new StringBuilder();
        for (Map.Entry<String, int[]> e : n.entrySet()) if (e.getValue()[0] > 0) have.append(" ").append(e.getKey());
        say("languages " + n.size() + "; with a voice on the device:" + have);
        for (String lang : langs) speak(tts, lang, n.getOrDefault(lang, new int[3]));
        tts.shutdown();
        say("finished");   // ttscheck.sh: without this line the test itself failed
    }

    private void speak(TextToSpeech tts, String lang, int[] c) throws Exception {
        say(lang + ": voices on the device " + c[0] + ", to download " + c[1] + ", over the network " + c[2]);
        int r = tts.setLanguage(Locale.forLanguageTag(lang));
        Voice v = tts.getVoice();
        say(lang + ": setLanguage " + r + ", voice " + (v == null ? "none" : v.getName()));
        if (r < 0) { say("FAIL " + lang + ": language refused"); return; }
        // A late answer about the sentence before this one goes to the listener of now: each looks
        // at its own sentence only.
        String mine = lang + "#" + System.nanoTime();
        File wav = new File(getTargetContext().getFilesDir(), lang + ".wav");
        wav.delete();
        CountDownLatch done = new CountDownLatch(1);
        String[] end = {"no answer in " + wait + " s"};
        tts.setOnUtteranceProgressListener(new UtteranceProgressListener() {
            @Override public void onStart(String id) { }
            @Override public void onDone(String id) { if (id.equals(mine)) { end[0] = "done"; done.countDown(); } }
            @Override public void onError(String id) { onError(id, -1); }
            @Override public void onError(String id, int code) { if (id.equals(mine)) { end[0] = "error " + code; done.countDown(); } }
        });
        String text = lang.startsWith("de") ? "Guten Tag. Dies ist ein Test der Sprachausgabe."
                                            : "Hello. This is a test of the speech output.";
        long t0 = System.currentTimeMillis();
        int q = tts.synthesizeToFile(text, new Bundle(), wav, mine);
        if (q == TextToSpeech.SUCCESS) done.await(wait, TimeUnit.SECONDS); else end[0] = "refused " + q;
        String result = end[0];
        if (!result.equals("done")) { tts.stop(); wav.delete(); }   // no half sentence for wavcheck.py
        say((result.equals("done") ? "" : "FAIL ") + lang + ": " + result + " after " + (System.currentTimeMillis() - t0) + " ms");
    }
}
