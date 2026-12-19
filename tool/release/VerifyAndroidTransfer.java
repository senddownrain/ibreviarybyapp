import java.io.ByteArrayInputStream;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.cert.X509Certificate;
import java.util.Base64;
import java.util.HexFormat;

class VerifyAndroidTransfer {
    public static void main(String[] args) {
        try {
            var password = System.getenv("PROD_ANDROID_KEYSTORE_PASSWORD");
            if (password == null || password.isBlank() || !password.equals(password.strip())
                    || password.contains("\n") || password.contains("\r")) {
                throw new IllegalArgumentException();
            }
            var store = KeyStore.getInstance("PKCS12");
            var encoded = System.getenv("PROD_ANDROID_KEYSTORE_BASE64");
            store.load(new ByteArrayInputStream(Base64.getDecoder().decode(encoded)), password.toCharArray());
            if (!(store.getKey("upload", password.toCharArray()) instanceof PrivateKey key)
                    || !(store.getCertificate("upload") instanceof X509Certificate cert)) {
                throw new IllegalArgumentException();
            }
            cert.checkValidity();
            var sha = MessageDigest.getInstance("SHA-256").digest(cert.getEncoded());
            if (!MessageDigest.isEqual(sha, HexFormat.of().parseHex(args[0]))) {
                throw new IllegalArgumentException();
            }
            var proof = Signature.getInstance("SHA256withRSA");
            var challenge = java.nio.charset.StandardCharsets.UTF_8.encode("Mybrev Android credential transfer self-test");
            proof.initSign(key);
            proof.update(challenge.asReadOnlyBuffer());
            var signed = proof.sign();
            proof.initVerify(cert);
            proof.update(challenge);
            if (!proof.verify(signed)) {
                throw new IllegalArgumentException();
            }
            System.out.println("PKCS#12, upload private key, password and pinned certificate verified.");
        } catch (Exception ex) {
            System.err.println("Android signing input verification failed (format, password, private key or certificate).");
            System.exit(1);
        }
    }
}
