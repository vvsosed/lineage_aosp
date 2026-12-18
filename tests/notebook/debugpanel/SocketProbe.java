import android.net.LocalSocket;
import android.net.LocalSocketAddress;

import java.io.BufferedReader;
import java.io.InputStreamReader;

/**
 * Sends one request to the debug panel's service and prints the first lines of the answer:
 *   CLASSPATH=/data/local/tmp/panelprobe.dex app_process / SocketProbe "stat 1000"
 * The service answers apps signed with the platform key and root's shell, nobody else:
 * "refused" means that it closed the connection without a word.
 */
public class SocketProbe {
    public static void main(String[] args) throws Exception {
        LocalSocket socket = new LocalSocket();
        try {
            socket.connect(new LocalSocketAddress("car_debug_panel"));
        } catch (java.io.IOException e) {
            System.out.println("no connection: " + e.getMessage());
            return;
        }
        socket.setSoTimeout(5000);
        String line = null;
        try {
            socket.getOutputStream().write((args[0] + "\n").getBytes("UTF-8"));
            BufferedReader in = new BufferedReader(new InputStreamReader(socket.getInputStream()));
            for (int i = 0; i < 3 && (line = in.readLine()) != null; i++) {
                System.out.println("answer: " + line);
                if (i == 0 && args[0].startsWith("stat")) break;
            }
            if (line == null) System.out.println("refused");
        } catch (java.io.IOException e) {
            System.out.println("refused");
        }
        socket.close();
    }
}
