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

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.TimeUnit;

/**
 * Self-signed server certificates made for one test run, in a temporary directory, with the JDK's own
 * <code>keytool</code>: no key is committed to the repository.
 */
public final class ThrowawayCertificates
{

    /** Password of every keystore made here. */
    public static final String PASSWORD = "changeit";

    private ThrowawayCertificates() { }

    /**
     * Makes a PKCS12 keystore with a self-signed certificate and its private key.
     *
     * @param dir directory the keystore is written to
     * @param name file name and alias
     * @param san subject alternative name, as <code>keytool -ext san=</code> takes it (e.g. <code>ip:127.0.0.1</code>)
     * @return keystore path
     * @throws Exception if keytool fails
     */
    public static Path selfSigned(Path dir, String name, String san) throws Exception
    {
        Path keyStore = dir.resolve(name + ".p12");
        Path keytool = Path.of(System.getProperty("java.home"), "bin", "keytool");
        Process process = new ProcessBuilder(keytool.toString(), "-genkeypair",
            "-alias", name, "-keyalg", "RSA", "-keysize", "2048", "-validity", "1",
            "-dname", "CN=" + name, "-ext", "san=" + san,
            "-storetype", "PKCS12", "-keystore", keyStore.toString(),
            "-storepass", PASSWORD, "-keypass", PASSWORD).
            redirectErrorStream(true).
            start();
        String output = new String(process.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        if (!process.waitFor(60, TimeUnit.SECONDS) || process.exitValue() != 0)
            throw new IllegalStateException("keytool failed: " + output);

        return keyStore;
    }

    /**
     * Returns the certificate of a keystore made by {@link #selfSigned(Path, String, String)}.
     *
     * @param keyStore keystore path
     * @return its certificate
     */
    public static Certificate certificate(Path keyStore) throws Exception
    {
        KeyStore loaded = Credentials.load(keyStore, PASSWORD);
        return loaded.getCertificate(loaded.aliases().nextElement());
    }

    /**
     * Writes certificates to a PEM file, as <code>curl --cacert</code> takes them.
     *
     * @param file PEM file
     * @param certificates certificates
     * @return the file
     */
    public static Path pem(Path file, List<Certificate> certificates) throws Exception
    {
        StringBuilder pem = new StringBuilder();
        Base64.Encoder encoder = Base64.getMimeEncoder(64, new byte[] { '\n' });
        for (Certificate certificate : certificates)
            pem.append("-----BEGIN CERTIFICATE-----\n").
                append(encoder.encodeToString(certificate.getEncoded())).
                append("\n-----END CERTIFICATE-----\n");
        Files.writeString(file, pem, StandardCharsets.US_ASCII);

        return file;
    }

    /**
     * Writes certificates to a PKCS12 trust store protected with {@link #PASSWORD}.
     *
     * @param file trust store file
     * @param certificates trusted certificates
     * @return the file
     */
    public static Path trustStore(Path file, List<Certificate> certificates) throws Exception
    {
        KeyStore trustStore = KeyStore.getInstance("PKCS12");
        trustStore.load(null, null);
        for (int i = 0; i < certificates.size(); i++) trustStore.setCertificateEntry("trusted-" + i, certificates.get(i));
        try (var out = Files.newOutputStream(file))
        {
            trustStore.store(out, PASSWORD.toCharArray());
        }

        return file;
    }

    /**
     * Starts a TLS server with the certificate of a keystore made by {@link #selfSigned(Path, String, String)}.
     *
     * @param keyStore keystore path
     * @return started server
     */
    public static TLSStubServer server(Path keyStore) throws Exception
    {
        return new TLSStubServer(Credentials.load(keyStore, PASSWORD), PASSWORD);
    }

}
