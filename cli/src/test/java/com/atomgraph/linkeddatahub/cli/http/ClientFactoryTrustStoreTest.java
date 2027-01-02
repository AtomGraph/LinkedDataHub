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

import static com.atomgraph.linkeddatahub.cli.http.ThrowawayCertificates.PASSWORD;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import javax.net.ssl.SSLHandshakeException;
import javax.net.ssl.SSLPeerUnverifiedException;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Tests for {@link ClientFactory.Builder#trustStore(Path, String)}: a client that verifies the server against
 * the authorities it is given accepts a server whose certificate they vouch for and that is issued for the
 * host name of the request, and refuses any other before a request is sent. The servers' certificates are
 * self-signed ones made for the run by {@link ThrowawayCertificates}.
 */
public class ClientFactoryTrustStoreTest
{

    @TempDir
    private static Path dir;

    /** Server certificate for the address the stub server listens on. */
    private static Path server;
    /** Server certificate for another host name. */
    private static Path otherName;
    /** A certificate that vouches for neither. */
    private static Path stranger;

    @BeforeAll
    public static void certificates() throws Exception
    {
        server = ThrowawayCertificates.selfSigned(dir, "server", "ip:127.0.0.1,dns:localhost");
        otherName = ThrowawayCertificates.selfSigned(dir, "other-name", "dns:other.invalid");
        stranger = ThrowawayCertificates.selfSigned(dir, "stranger", "ip:127.0.0.1,dns:localhost");
    }

    private static Path pem(Path keyStore) throws Exception
    {
        return ThrowawayCertificates.pem(Files.createTempFile(dir, "ca", ".pem"), List.of(ThrowawayCertificates.certificate(keyStore)));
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

    @Test
    public void acceptsAServerTheGivenPEMVouchesFor() throws Exception
    {
        try (TLSStubServer stub = ThrowawayCertificates.server(server))
        {
            assertEquals(200, status(ClientFactory.builder().trustStore(pem(server), null).build(), stub.baseURI()));
        }
    }

    @Test
    public void acceptsAServerTheGivenPKCS12TrustStoreVouchesFor() throws Exception
    {
        Path trustStore = ThrowawayCertificates.trustStore(dir.resolve("trust.p12"), List.of(ThrowawayCertificates.certificate(server)));

        try (TLSStubServer stub = ThrowawayCertificates.server(server))
        {
            assertEquals(200, status(ClientFactory.builder().trustStore(trustStore, PASSWORD).build(), stub.baseURI()));
        }
    }

    @Test
    public void acceptsAServerAnyCertificateOfABundleVouchesFor() throws Exception
    {
        Path bundle = ThrowawayCertificates.pem(dir.resolve("bundle.pem"),
            List.of(ThrowawayCertificates.certificate(stranger), ThrowawayCertificates.certificate(server)));

        try (TLSStubServer stub = ThrowawayCertificates.server(server))
        {
            assertEquals(200, status(ClientFactory.builder().trustStore(bundle, null).build(), stub.baseURI()));
        }
    }

    @Test
    public void refusesAServerTheGivenPEMDoesNotVouchFor() throws Exception
    {
        try (TLSStubServer stub = ThrowawayCertificates.server(server))
        {
            Client client = ClientFactory.builder().certificate(ClientFactoryTest.keyStorePath(), PASSWORD).trustStore(pem(stranger), null).build();
            ProcessingException ex = assertThrows(ProcessingException.class, () -> status(client, stub.baseURI()));

            assertTrue(causedBy(ex, SSLHandshakeException.class), String.valueOf(ex.getCause()));
            assertTrue(stub.clientChains().isEmpty(), "the request reached a server that was not verified");
        }
    }

    @Test
    public void refusesATrustedServerIssuedForAnotherName() throws Exception
    {
        try (TLSStubServer stub = ThrowawayCertificates.server(otherName))
        {
            Client client = ClientFactory.builder().trustStore(pem(otherName), null).build();
            ProcessingException ex = assertThrows(ProcessingException.class, () -> status(client, stub.baseURI()));

            // trusted, so the handshake passes: what refuses it is the host name check
            assertTrue(causedBy(ex, SSLPeerUnverifiedException.class), String.valueOf(ex.getCause()));
            assertFalse(causedBy(ex, SSLHandshakeException.class), String.valueOf(ex.getCause()));
            assertTrue(stub.clientChains().isEmpty(), "the request reached a server with another name");
        }
    }

    @Test
    public void theDefaultClientRefusesAServerTheJDKDoesNotTrust() throws Exception
    {
        try (TLSStubServer stub = ThrowawayCertificates.server(server))
        {
            for (Client client : List.of(ClientFactory.createClient(ClientFactoryTest.keyStorePath(), PASSWORD, null), ClientFactory.builder().build()))
            {
                ProcessingException ex = assertThrows(ProcessingException.class, () -> status(client, stub.baseURI()));
                assertTrue(causedBy(ex, SSLHandshakeException.class), String.valueOf(ex.getCause()));
            }
            assertTrue(stub.clientChains().isEmpty(), "the request reached a server that was not verified");
        }
    }

    @Test
    public void aClientThatDoesNotVerifyAcceptsAnyServer() throws Exception
    {
        try (TLSStubServer stub = ThrowawayCertificates.server(otherName))
        {
            assertEquals(200, status(ClientFactory.builder().certificate(ClientFactoryTest.keyStorePath(), PASSWORD).verifyServer(false).build(), stub.baseURI()));
            assertEquals(200, status(ClientFactory.builder().verifyServer(false).build(), stub.baseURI()));
        }
    }

    @Test
    public void aTrustStoreIsNotGivenToAClientThatDoesNotVerify() throws Exception
    {
        Path ca = pem(server);

        assertThrows(IllegalStateException.class, () -> ClientFactory.builder().trustStore(ca, null).verifyServer(false).build());
        assertThrows(IllegalStateException.class, () -> ClientFactory.builder().verifyServer(false).trustStore(ca, null).build());
    }

    @Test
    public void aTrustStoreWithoutACertificateIsRefused() throws Exception
    {
        Path empty = Files.writeString(dir.resolve("empty.pem"), "not a certificate\n");

        assertThrows(IllegalArgumentException.class, () -> ClientFactory.builder().trustStore(empty, null).build());
    }

    @Test
    public void aPKCS12TrustStoreNeedsItsPassword() throws Exception
    {
        Path trustStore = ThrowawayCertificates.trustStore(dir.resolve("locked.p12"), List.of(ThrowawayCertificates.certificate(server)));

        assertThrows(IllegalArgumentException.class, () -> ClientFactory.builder().trustStore(trustStore, null).build());
        assertThrows(IllegalArgumentException.class, () -> ClientFactory.builder().trustStore(trustStore, "wrong").build());
    }

}
