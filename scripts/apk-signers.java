// Prints the SHA-256 of the certificate of every signer whose signature apksig verified, one
// line each: "<scheme> <64 hex digits>" (schemes v1, v2, v3, v3.1). Exits 1, printing nothing to
// standard output, when the APK does not verify. Used by tab-apps.sh to compare a file's signers
// with a pinned certificate; run with the build's apksig:
//
//   java -cp ~/aosp/out/host/linux-x86/framework/apksigner.jar scripts/apk-signers.java FILE.apk
//
// Why not `apksigner verify --print-certs`: its text also holds the certificate's subject and
// warnings that name files inside the APK, both chosen by whoever made the APK, and a line break
// in a subject is printed as it is, so a made-up "Signer #1 certificate SHA-256 digest: ..." line
// matched the pin (final review, 2026-11-30). Here every printed character comes from this file.
import com.android.apksig.ApkVerifier;
import java.io.File;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.List;

public class ApkSigners {
    public static void main(String[] args) throws Exception {
        ApkVerifier.Result r = new ApkVerifier.Builder(new File(args[0])).build().verify();
        if (!r.isVerified()) {
            System.err.println("does not verify: " + r.getErrors());
            System.exit(1);
        }
        List<String> out = new ArrayList<>();
        for (var s : r.getV1SchemeSigners()) out.add("v1 " + sha256(s.getCertificate()));
        for (var s : r.getV2SchemeSigners()) out.add("v2 " + sha256(s.getCertificate()));
        for (var s : r.getV3SchemeSigners()) out.add("v3 " + sha256(s.getCertificate()));
        for (var s : r.getV31SchemeSigners()) out.add("v3.1 " + sha256(s.getCertificate()));
        for (String line : out) System.out.println(line);
        System.exit(out.isEmpty() ? 1 : 0);
    }

    static String sha256(X509Certificate c) throws Exception {
        StringBuilder sb = new StringBuilder();
        for (byte b : MessageDigest.getInstance("SHA-256").digest(c.getEncoded())) sb.append(String.format("%02x", b));
        return sb.toString();
    }
}
