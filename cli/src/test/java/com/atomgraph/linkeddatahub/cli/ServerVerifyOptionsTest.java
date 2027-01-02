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

package com.atomgraph.linkeddatahub.cli;

import com.atomgraph.linkeddatahub.cli.http.TLSStubServer;
import com.atomgraph.linkeddatahub.cli.http.ThrowawayCertificates;
import java.io.StringWriter;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import picocli.CommandLine;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Tests for the <code>-k/--insecure</code> and <code>--cacert</code> options: a command verifies the server by
 * default, as <code>curl</code> does, so it refuses one with a self-signed certificate the JDK does not trust;
 * <code>--cacert</code> with that certificate verifies it, host name included, and <code>-k</code> accepts any
 * server. The servers' certificates are self-signed ones made for the run.
 */
public class ServerVerifyOptionsTest
{

    @TempDir
    private static Path dir;

    /** Server certificate for the address the stub server listens on. */
    private static Path serverKeyStore;
    private static Path serverCA;
    /** Server certificate for another host name. */
    private static Path otherNameKeyStore;
    private static Path otherNameCA;
    /** A certificate that vouches for neither. */
    private static Path strangerCA;

    @BeforeAll
    public static void certificates() throws Exception
    {
        serverKeyStore = ThrowawayCertificates.selfSigned(dir, "server", "ip:127.0.0.1,dns:localhost");
        serverCA = ThrowawayCertificates.pem(dir.resolve("server.pem"), List.of(ThrowawayCertificates.certificate(serverKeyStore)));
        otherNameKeyStore = ThrowawayCertificates.selfSigned(dir, "other-name", "dns:other.invalid");
        otherNameCA = ThrowawayCertificates.pem(dir.resolve("other-name.pem"), List.of(ThrowawayCertificates.certificate(otherNameKeyStore)));
        Path stranger = ThrowawayCertificates.selfSigned(dir, "stranger", "ip:127.0.0.1,dns:localhost");
        strangerCA = ThrowawayCertificates.pem(dir.resolve("stranger.pem"), List.of(ThrowawayCertificates.certificate(stranger)));
    }

    /** Runs <code>ldh get --head</code> against the server with the given options, authenticated with the test keystore. */
    private static int head(TLSStubServer server, String... options) throws Exception
    {
        List<String> args = new ArrayList<>(List.of("get", "--head", "--accept", "text/turtle",
            "-c", CommandOutputTest.keyStorePath().toString(), "-p", ThrowawayCertificates.PASSWORD));
        args.addAll(List.of(options));
        args.add(server.baseURI().toString());

        return CommandOutputTest.commandLine(new StringWriter(), new StringWriter()).execute(args.toArray(String[]::new));
    }

    @Test
    public void refusesAServerTheJDKDoesNotTrustByDefault() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(serverKeyStore))
        {
            assertEquals(CommandLine.ExitCode.SOFTWARE, head(server));
            assertEquals(CommandLine.ExitCode.SOFTWARE, head(server, "--no-insecure"));
            assertTrue(server.clientChains().isEmpty(), "the request reached a server that was not verified");
        }
    }

    @Test
    public void insecureAcceptsAnyServer() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(otherNameKeyStore))
        {
            assertEquals(CommandLine.ExitCode.OK, head(server, "-k"));
            assertEquals(CommandLine.ExitCode.OK, head(server, "--insecure"));
        }
    }

    @Test
    public void cacertAcceptsTheServerItVouchesFor() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(serverKeyStore))
        {
            assertEquals(CommandLine.ExitCode.OK, head(server, "--cacert", serverCA.toString()));
        }
    }

    @Test
    public void cacertRefusesAServerItDoesNotVouchFor() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(serverKeyStore))
        {
            assertEquals(CommandLine.ExitCode.SOFTWARE, head(server, "--cacert", strangerCA.toString()));
            assertTrue(server.clientChains().isEmpty(), "the request reached a server that was not verified");
        }
    }

    @Test
    public void cacertRefusesATrustedServerIssuedForAnotherName() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(otherNameKeyStore))
        {
            assertEquals(CommandLine.ExitCode.SOFTWARE, head(server, "--cacert", otherNameCA.toString()));
            assertTrue(server.clientChains().isEmpty(), "the request reached a server with another name");
        }
    }

    @Test
    public void cacertWithInsecureIsRefused() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(serverKeyStore))
        {
            assertEquals(CommandLine.ExitCode.USAGE, head(server, "-k", "--cacert", serverCA.toString()));
            assertEquals(CommandLine.ExitCode.USAGE, head(server, "--cacert", strangerCA.toString(), "--insecure"));
            assertTrue(server.clientChains().isEmpty(), "a refused command sent a request");
        }
    }

}
