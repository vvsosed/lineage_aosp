/*
 * Test tool: Android's audio parameters as an app sends them (AudioManager.setParameters and
 * getParameters end in android.media.AudioSystem). Run on the device as root, which passes
 * the MODIFY_AUDIO_SETTINGS check of the audio server:
 *   su 0 sh -c 'CLASSPATH=/data/local/tmp/micgain.dex app_process / MicGainProbe get KEYS'
 *   su 0 sh -c 'CLASSPATH=/data/local/tmp/micgain.dex app_process / MicGainProbe set KEY=VALUE'
 * "get" prints the answer verbatim between brackets ("[]" is an empty answer); "set" prints
 * the return code of AudioSystem.setParameters.
 * Build: javac --release 17 MicGainProbe.java && d8 --output OUTDIR MicGainProbe.class
 */
import java.lang.reflect.Method;

public class MicGainProbe {
    public static void main(String[] args) throws Exception {
        if (args.length != 2 || !(args[0].equals("get") || args[0].equals("set"))) {
            System.err.println("usage: MicGainProbe get KEYS | set KEY=VALUE");
            System.exit(2);
        }
        Class<?> audioSystem = Class.forName("android.media.AudioSystem");
        if (args[0].equals("get")) {
            Method get = audioSystem.getMethod("getParameters", String.class);
            System.out.println("[" + get.invoke(null, args[1]) + "]");
        } else {
            Method set = audioSystem.getMethod("setParameters", String.class);
            System.out.println("set returned " + set.invoke(null, args[1]));
        }
    }
}
