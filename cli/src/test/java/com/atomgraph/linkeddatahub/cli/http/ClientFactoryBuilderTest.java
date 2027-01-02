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

import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import java.io.OutputStream;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.time.Duration;
import java.util.List;
import javax.net.ssl.SSLHandshakeException;
import javax.net.ssl.SSLPeerUnverifiedException;
import org.glassfish.jersey.client.ClientProperties;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Tests for {@link ClientFactory.Builder}: what each option changes on the wire, and that a client built
 * without any is the one {@link ClientFactory#createClient(Path, String, URI)} builds, which verifies the server.
 * <code>test-keystore.p12</code> is a self-signed certificate without a subject alternative name;
 * <code>test-chain.pem</code> is a certificate issued for <code>127.0.0.1</code> and <code>localhost</code>
 * by a test certificate authority, whose certificate follows it in the file.
 */
public class ClientFactoryBuilderTest
{

    private static final String PASSWORD = "changeit";

    @TempDir
    private Path dir;

    static Path chainPEMPath() throws Exception
    {
        return Path.of(ClientFactoryBuilderTest.class.getResource("/test-chain.pem").toURI());
    }

    private static TLSStubServer selfSignedServer() throws Exception
    {
        return new TLSStubServer(Credentials.load(ClientFactoryTest.keyStorePath(), PASSWORD), PASSWORD);
    }

    private static TLSStubServer issuedServer() throws Exception
    {
        return new TLSStubServer(Credentials.load(chainPEMPath(), PASSWORD), PASSWORD);
    }

    /** The test certificate authority that issued the certificate of <code>test-chain.pem</code>. */
    private static Certificate issuer() throws Exception
    {
        KeyStore identity = Credentials.load(chainPEMPath(), PASSWORD);
        Certificate[] chain = identity.getCertificateChain(identity.aliases().nextElement());

        return chain[chain.length - 1];
    }

    private static int status(Client client, URI uri)
    {
        try (Response response = client.target(uri).request().get())
        {
            return response.getStatus();
        }
    }

    private static boolean causedBy(Throwable ex, Class<? extends Throwable> type)
    {
        for (Throwable cause = ex; cause != null; cause = cause.getCause())
            if (type.isInstance(cause)) return true;

        return false;
    }

    /** Runs a block with the JDK's default trust store replaced by one holding a single certificate. */
    private void trusting(Certificate trusted, ThrowingRunnable block) throws Exception
    {
        KeyStore trustStore = KeyStore.getInstance("PKCS12");
        trustStore.load(null, null);
        trustStore.setCertificateEntry("trusted", trusted);
        Path file = Files.createTempFile(dir, "truststore", ".p12");
        try (OutputStream out = Files.newOutputStream(file))
        {
            trustStore.store(out, PASSWORD.toCharArray());
        }

        List<String> names = List.of("javax.net.ssl.trustStore", "javax.net.ssl.trustStorePassword", "javax.net.ssl.trustStoreType");
        List<String> values = List.of(file.toString(), PASSWORD, "PKCS12");
        String[] before = new String[names.size()];
        for (int i = 0; i < names.size(); i++) before[i] = System.setProperty(names.get(i), values.get(i));
        try
        {
            block.run();
        }
        finally
        {
            for (int i = 0; i < names.size(); i++)
                if (before[i] != null) System.setProperty(names.get(i), before[i]);
                else System.clearProperty(names.get(i));
        }
    }

    @FunctionalInterface
    private interface ThrowingRunnable
    {

        void run() throws Exception;

    }

    // server verification

    @Test
    public void clientThatDoesNotVerifyAcceptsAServerItCannotVerify() throws Exception
    {
        try (TLSStubServer server = selfSignedServer())
        {
            assertEquals(200, status(ClientFactory.builder().certificate(ClientFactoryTest.keyStorePath(), PASSWORD).verifyServer(false).build(), server.baseURI()));
        }
    }

    @Test
    public void defaultClientRefusesASelfSignedServer() throws Exception
    {
        try (TLSStubServer server = selfSignedServer())
        {
            for (Client client : List.of(ClientFactory.createClient(ClientFactoryTest.keyStorePath(), PASSWORD, null),
                ClientFactory.builder().certificate(ClientFactoryTest.keyStorePath(), PASSWORD).build(),
                ClientFactory.builder().certificate(ClientFactoryTest.keyStorePath(), PASSWORD).verifyServer(true).build()))
            {
                ProcessingException ex = assertThrows(ProcessingException.class, () -> status(client, server.baseURI()));
                assertTrue(causedBy(ex, SSLHandshakeException.class), String.valueOf(ex.getCause()));
            }
            assertTrue(server.clientChains().isEmpty(), "the request reached a server that was not verified");
        }
    }

    @Test
    public void verifyingClientAcceptsAServerIssuedByATrustedAuthorityForItsName() throws Exception
    {
        KeyStore identity = Credentials.load(chainPEMPath(), PASSWORD);
        Certificate[] chain = identity.getCertificateChain(identity.aliases().nextElement());

        try (TLSStubServer server = issuedServer())
        {
            trusting(chain[chain.length - 1], () ->
            {
                assertEquals(200, status(ClientFactory.builder().build(), server.baseURI()));
                assertEquals(200, status(ClientFactory.builder().verifyServer(true).build(), server.baseURI()));
            });
        }
    }

    @Test
    public void verifyingClientRefusesATrustedCertificateIssuedForAnotherName() throws Exception
    {
        KeyStore identity = Credentials.load(ClientFactoryTest.keyStorePath(), PASSWORD);
        Certificate selfSigned = identity.getCertificate(identity.aliases().nextElement());

        try (TLSStubServer server = selfSignedServer())
        {
            trusting(selfSigned, () ->
            {
                Client client = ClientFactory.builder().build();
                ProcessingException ex = assertThrows(ProcessingException.class, () -> status(client, server.baseURI()));

                // trusted, so the handshake passes: what refuses it is the host name check
                assertTrue(causedBy(ex, SSLPeerUnverifiedException.class), String.valueOf(ex.getCause()));
                assertFalse(causedBy(ex, SSLHandshakeException.class), String.valueOf(ex.getCause()));
            });
            assertTrue(server.clientChains().isEmpty(), "the request reached a server with another name");
        }
    }

    // client certificate

    @Test
    public void clientWithoutACertificatePresentsNone() throws Exception
    {
        try (TLSStubServer server = selfSignedServer())
        {
            assertEquals(200, status(ClientFactory.builder().verifyServer(false).build(), server.baseURI()));
            assertEquals(List.of(List.of()), server.clientChains());
        }
    }

    @Test
    public void presentsTheGivenCertificateWhenTheServerAsks() throws Exception
    {
        KeyStore identity = Credentials.load(ClientFactoryTest.keyStorePath(), PASSWORD);
        Certificate cert = identity.getCertificate(identity.aliases().nextElement());

        try (TLSStubServer server = issuedServer())
        {
            // the server is verified, as by default, against the authority that issued its certificate
            trusting(issuer(), () ->
            {
                assertEquals(200, status(ClientFactory.createClient(ClientFactoryTest.keyStorePath(), PASSWORD, null), server.baseURI()));
                assertEquals(200, status(ClientFactory.builder().certificate(ClientFactoryTest.keyStorePath(), PASSWORD).build(), server.baseURI()));
            });
            assertEquals(List.of(List.of(cert), List.of(cert)), server.clientChains());
        }
    }

    @Test
    public void presentsTheWholeChainOfAPEMFile() throws Exception
    {
        KeyStore identity = Credentials.load(chainPEMPath(), PASSWORD);
        List<Certificate> chain = List.of(identity.getCertificateChain(identity.aliases().nextElement()));

        try (TLSStubServer server = selfSignedServer())
        {
            assertEquals(200, status(ClientFactory.builder().certificate(chainPEMPath(), PASSWORD).verifyServer(false).build(), server.baseURI()));
            assertEquals(2, chain.size());
            assertEquals(List.of(chain), server.clientChains());
        }
    }

    @Test
    public void createClientStillNeedsACertificate()
    {
        assertThrows(NullPointerException.class, () -> ClientFactory.createClient(null, null, null));
    }

    // redirects

    @Test
    public void redirectsAreReturnedUnlessFollowed() throws Exception
    {
        try (TLSStubServer server = issuedServer())
        {
            URI redirect = UriBuilder.fromUri(server.baseURI()).path(TLSStubServer.REDIRECT_PATH).build();

            trusting(issuer(), () ->
            {
                assertEquals(303, status(ClientFactory.createClient(ClientFactoryTest.keyStorePath(), PASSWORD, null), redirect));
                assertEquals(303, status(ClientFactory.builder().build(), redirect));
                assertEquals(200, status(ClientFactory.builder().followRedirects(true).build(), redirect));
            });
        }
    }

    // timeouts

    @Test
    public void readTimeoutEndsARequestTheServerDoesNotAnswer() throws Exception
    {
        try (TLSStubServer server = selfSignedServer())
        {
            URI slow = UriBuilder.fromUri(server.baseURI()).path(TLSStubServer.SLOW_PATH).build();
            Client client = ClientFactory.builder().verifyServer(false).readTimeout(Duration.ofMillis(300)).build();
            ProcessingException ex = assertThrows(ProcessingException.class, () -> status(client, slow));

            assertTrue(causedBy(ex, SocketTimeoutException.class), String.valueOf(ex.getCause()));
        }
    }

    @Test
    public void timeoutsAreSetOnTheClientOnlyWhenGiven() throws Exception
    {
        Client client = ClientFactory.builder().connectTimeout(Duration.ofSeconds(5)).readTimeout(Duration.ofSeconds(60)).build();
        assertEquals(5000, client.getConfiguration().getProperty(ClientProperties.CONNECT_TIMEOUT));
        assertEquals(60000, client.getConfiguration().getProperty(ClientProperties.READ_TIMEOUT));

        for (Client none : List.of(ClientFactory.builder().build(), ClientFactory.createClient(ClientFactoryTest.keyStorePath(), PASSWORD, null)))
        {
            assertNotNull(none);
            assertNull(none.getConfiguration().getProperty(ClientProperties.CONNECT_TIMEOUT));
            assertNull(none.getConfiguration().getProperty(ClientProperties.READ_TIMEOUT));
        }
    }

    @Test
    public void rejectsANegativeTimeout()
    {
        assertThrows(IllegalArgumentException.class, () -> ClientFactory.builder().connectTimeout(Duration.ofSeconds(-1)));
        assertThrows(IllegalArgumentException.class, () -> ClientFactory.builder().readTimeout(Duration.ofSeconds(-1)));
    }

}
