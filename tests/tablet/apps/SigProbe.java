// Prints the SHA-256 of every certificate the package service reports for a package, as other
// apps see it (GET_SIGNATURES | GET_SIGNING_CERTIFICATES). Run on the device:
//   CLASSPATH=/data/local/tmp/sigprobe.dex app_process / SigProbe PACKAGE
import android.content.pm.PackageInfo;
import android.content.pm.Signature;
import android.os.IBinder;
import java.security.MessageDigest;

public class SigProbe {
    static String hex(byte[] b) {
        StringBuilder s = new StringBuilder();
        for (byte x : b) s.append(String.format("%02x", x));
        return s.toString();
    }
    public static void main(String[] a) throws Exception {
        IBinder b = (IBinder) Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class).invoke(null, "package");
        Object pm = Class.forName("android.content.pm.IPackageManager$Stub")
                .getMethod("asInterface", IBinder.class).invoke(null, b);
        long flags = 0x40L | 0x08000000L;
        PackageInfo pi = (PackageInfo) pm.getClass()
                .getMethod("getPackageInfo", String.class, long.class, int.class)
                .invoke(pm, a[0], flags, 0);
        if (pi == null) { System.out.println("no package " + a[0]); System.out.flush(); System.exit(1); }
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        if (pi.signatures != null)
            for (Signature s : pi.signatures) System.out.println("signatures " + hex(md.digest(s.toByteArray())));
        if (pi.signingInfo != null)
            for (Signature s : pi.signingInfo.getApkContentsSigners()) System.out.println("signingInfo " + hex(md.digest(s.toByteArray())));
        System.out.flush();
        System.exit(0);
    }
}
