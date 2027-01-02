/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.atomgraph.linkeddatahub.cli.http;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.security.spec.InvalidKeySpecException;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import javax.crypto.Cipher;
import javax.crypto.EncryptedPrivateKeyInfo;
import javax.crypto.SecretKey;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/**
 * Loads the agent's WebID credential into a keystore the TLS layer can use.
 *
 * Two formats are accepted, told apart by content rather than by file extension: a PKCS12
 * keystore, and a PEM file holding both the certificate and its PKCS#8 private key — the same
 * pairing <code>curl -E</code> requires. A PEM carrying a PKCS#1 or SEC1 key is rejected with the
 * conversion command, as the JDK has no parser for those.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class Credentials
{

    /** DER sequence tag, the first byte of a PKCS12 keystore. */
    private static final byte DER_SEQUENCE = 0x30;

    /** Alias the PEM certificate and key are stored under. */
    private static final String PEM_ALIAS = "webid";

    private static final String CERTIFICATE = "CERTIFICATE";
    private static final String PRIVATE_KEY = "PRIVATE KEY";
    private static final String ENCRYPTED_PRIVATE_KEY = "ENCRYPTED PRIVATE KEY";
    private static final String RSA_PRIVATE_KEY = "RSA PRIVATE KEY";
    private static final String EC_PRIVATE_KEY = "EC PRIVATE KEY";

    private Credentials() { }

    /**
     * Loads the credential file into a keystore.
     * <p>
     * A PKCS12 keystore is never opened without a password: one protected with an empty password is
     * opened by passing the empty string, not <code>null</code>. A PEM file with an encrypted key needs
     * its passphrase as well; only a PEM file with an unencrypted key takes <code>null</code>.
     * <p>
     * A PEM file can hold more than one certificate. The first is the agent's own, the one the private
     * key belongs to, and those after it are its chain in order, each the issuer of the one before; the
     * whole chain is kept and presented to the server.
     *
     * @param certFile PKCS12 keystore or PEM file with the certificate and its private key
     * @param password keystore password, or the passphrase of an encrypted PEM key; null for an unencrypted PEM
     * @return keystore holding the agent's certificate, its chain and its private key
     * @throws IllegalArgumentException if the file cannot be read, is of neither format, or needs a password that is missing or wrong
     */
    public static KeyStore load(Path certFile, String password)
    {
        if (isPKCS12(certFile)) return loadPKCS12(certFile, password);

        return loadPEM(certFile, password);
    }

    /**
     * Loads the certificate authorities a server's certificate has to chain to into a trust store.
     * <p>
     * Two formats are accepted, told apart by content as in {@link #load(Path, String)}: a PEM file of one
     * or more certificates, the bundle <code>curl --cacert</code> takes, and a PKCS12 trust store. Every
     * certificate of a PEM file is trusted, and anything else in it is ignored; a PKCS12 trust store needs
     * its password.
     *
     * @param trustFile PEM file of certificates, or PKCS12 trust store
     * @param password trust store password; ignored for a PEM file
     * @return trust store holding the trusted certificates
     * @throws IllegalArgumentException if the file cannot be read, is of neither format, holds no certificate, or needs a password that is missing or wrong
     */
    public static KeyStore loadTrustStore(Path trustFile, String password)
    {
        if (isPKCS12(trustFile))
        {
            KeyStore trustStore = loadPKCS12(trustFile, password);
            try
            {
                if (trustStore.size() == 0) throw new IllegalArgumentException("No certificate in trust store '" + trustFile + "'");
            }
            catch (GeneralSecurityException ex)
            {
                throw new IllegalArgumentException("Could not read trust store '" + trustFile + "': " + ex.getMessage(), ex);
            }

            return trustStore;
        }

        String pem = readString(trustFile);
        if (!pem.contains(begin(CERTIFICATE)))
            throw new IllegalArgumentException("No certificate in '" + trustFile + "': expected a PEM file of certificates, or a PKCS12 trust store");

        try
        {
            CertificateFactory certFactory = CertificateFactory.getInstance("X.509");
            KeyStore trustStore = KeyStore.getInstance("PKCS12");
            trustStore.load(null, null);
            int i = 0;
            for (byte[] der : blocks(pem, CERTIFICATE))
                trustStore.setCertificateEntry("ca-" + i++, certFactory.generateCertificate(new ByteArrayInputStream(der)));

            return trustStore;
        }
        catch (IOException | GeneralSecurityException ex)
        {
            throw new IllegalArgumentException("Could not load the certificates from '" + trustFile + "': " + ex.getMessage(), ex);
        }
    }

    /**
     * Returns whether opening the credential needs a password: a PKCS12 keystore always does, a PEM
     * only when its private key is encrypted. A file that cannot be read, or one whose key is in a
     * format {@link #load(Path, String)} rejects, reports false and leaves the error to the load.
     *
     * @param certFile credential file
     * @return true if a password is required
     */
    public static boolean requiresPassword(Path certFile)
    {
        if (!Files.isReadable(certFile)) return false;
        if (isPKCS12(certFile)) return true;

        return readString(certFile).contains(begin(ENCRYPTED_PRIVATE_KEY));
    }

    /**
     * Tells a PKCS12 keystore from a PEM file by its first byte: DER starts with a sequence tag,
     * PEM with the dashes of its first header.
     */
    private static boolean isPKCS12(Path certFile)
    {
        try (InputStream is = Files.newInputStream(certFile))
        {
            return is.read() == DER_SEQUENCE;
        }
        catch (IOException ex)
        {
            throw new IllegalArgumentException("Could not read certificate file '" + certFile + "': " + ex.getMessage(), ex);
        }
    }

    private static KeyStore loadPKCS12(Path certFile, String password)
    {
        if (password == null) throw new IllegalArgumentException("PKCS12 keystore '" + certFile + "' cannot be opened without a password");

        try (InputStream is = Files.newInputStream(certFile))
        {
            KeyStore keyStore = KeyStore.getInstance("PKCS12");
            keyStore.load(is, password.toCharArray());

            return keyStore;
        }
        catch (IOException ex) // PKCS12 reports a failed MAC check as an IOException
        {
            throw new IllegalArgumentException("Could not load PKCS12 keystore '" + certFile + "': " + ex.getMessage() + " (wrong password?)", ex);
        }
        catch (GeneralSecurityException ex)
        {
            throw new IllegalArgumentException("Could not load PKCS12 keystore '" + certFile + "': " + ex.getMessage(), ex);
        }
    }

    private static KeyStore loadPEM(Path certFile, String password)
    {
        String pem = readString(certFile);

        if (!pem.contains(begin(CERTIFICATE)))
            throw new IllegalArgumentException("No certificate in '" + certFile + "': expected a PKCS12 keystore, or a PEM file with the certificate and its private key");

        if (pem.contains(begin(RSA_PRIVATE_KEY)) || pem.contains(begin(EC_PRIVATE_KEY)))
            throw new IllegalArgumentException("Private key in '" + certFile + "' is PKCS#1/SEC1, which Java cannot read. Convert it: openssl pkcs8 -topk8 -in " + certFile + " -out key.pem");

        if (!pem.contains(begin(PRIVATE_KEY)) && !pem.contains(begin(ENCRYPTED_PRIVATE_KEY)))
            throw new IllegalArgumentException("No private key in '" + certFile + "': client authentication needs the certificate and its private key in the same file");

        try
        {
            // every certificate of the file, in its order: the agent's own, then the chain it was issued through
            CertificateFactory certFactory = CertificateFactory.getInstance("X.509");
            List<Certificate> chain = new ArrayList<>();
            for (byte[] der : blocks(pem, CERTIFICATE))
                chain.add(certFactory.generateCertificate(new ByteArrayInputStream(der)));
            PrivateKey key = readPrivateKey(pem, password, certFile);

            // the in-memory keystore takes the password the PEM was opened with, an empty one when it had none
            char[] keyPassword = password != null ? password.toCharArray() : new char[0];
            KeyStore keyStore = KeyStore.getInstance("PKCS12");
            keyStore.load(null, keyPassword);
            keyStore.setKeyEntry(PEM_ALIAS, key, keyPassword, chain.toArray(Certificate[]::new));

            return keyStore;
        }
        catch (IOException | GeneralSecurityException ex)
        {
            throw new IllegalArgumentException("Could not load the certificate and private key from '" + certFile + "': " + ex.getMessage(), ex);
        }
    }

    /**
     * Reads the PEM private key, decrypting it when the file carries an encrypted PKCS#8 block.
     * LinkedDataHub issues RSA WebID certificates, which is what WebID authentication matches on.
     */
    private static PrivateKey readPrivateKey(String pem, String password, Path certFile) throws IOException, GeneralSecurityException
    {
        KeyFactory keyFactory = KeyFactory.getInstance("RSA");

        if (!pem.contains(begin(ENCRYPTED_PRIVATE_KEY)))
            return keyFactory.generatePrivate(new PKCS8EncodedKeySpec(block(pem, PRIVATE_KEY)));

        if (password == null)
            throw new IllegalArgumentException("Private key in '" + certFile + "' is encrypted and cannot be read without a password");

        EncryptedPrivateKeyInfo keyInfo = new EncryptedPrivateKeyInfo(block(pem, ENCRYPTED_PRIVATE_KEY));
        SecretKey pbeKey = SecretKeyFactory.getInstance(keyInfo.getAlgName()).
            generateSecret(new PBEKeySpec(password.toCharArray()));
        Cipher cipher = Cipher.getInstance(keyInfo.getAlgName());
        cipher.init(Cipher.DECRYPT_MODE, pbeKey, keyInfo.getAlgParameters());

        try
        {
            return keyFactory.generatePrivate(keyInfo.getKeySpec(cipher));
        }
        catch (InvalidKeySpecException ex)
        {
            throw new IllegalArgumentException("Could not decrypt the private key in '" + certFile + "' (wrong password?)", ex);
        }
    }

    /** Returns the DER bytes of the first PEM block of a type. */
    private static byte[] block(String pem, String type)
    {
        int start = pem.indexOf(begin(type));
        int end = pem.indexOf("-----END " + type + "-----", start);

        return Base64.getMimeDecoder().decode(pem.substring(start + begin(type).length(), end));
    }

    /** Returns the DER bytes of every PEM block of a type, in the order of the file. */
    private static List<byte[]> blocks(String pem, String type)
    {
        List<byte[]> blocks = new ArrayList<>();
        String end = "-----END " + type + "-----";

        for (int start = pem.indexOf(begin(type)); start >= 0; start = pem.indexOf(begin(type), start + 1))
        {
            int stop = pem.indexOf(end, start);
            if (stop < 0) throw new IllegalArgumentException("A " + type + " block has no end");

            blocks.add(Base64.getMimeDecoder().decode(pem.substring(start + begin(type).length(), stop)));
        }

        return blocks;
    }

    private static String begin(String type)
    {
        return "-----BEGIN " + type + "-----";
    }

    private static String readString(Path certFile)
    {
        try
        {
            // ISO-8859-1 maps every byte, so a file that is not PEM reaches the format error below
            // instead of failing to decode; PEM headers and base64 are ASCII either way
            return Files.readString(certFile, StandardCharsets.ISO_8859_1);
        }
        catch (IOException ex)
        {
            throw new IllegalArgumentException("Could not read certificate file '" + certFile + "': " + ex.getMessage(), ex);
        }
    }

}
