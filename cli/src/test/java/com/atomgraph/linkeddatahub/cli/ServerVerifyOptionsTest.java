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
 * Tests for the <code>--verify-server</code> and <code>--cacert</code> options: a command accepts any server by
 * default, as <code>curl -k</code> does, and with either option only one it can verify. The server's
 * certificate is a self-signed one made for the run.
 */
public class ServerVerifyOptionsTest
{

    @TempDir
    private static Path dir;

    private static Path serverKeyStore;
    private static Path serverCA;
    private static Path strangerCA;

    @BeforeAll
    public static void certificates() throws Exception
    {
        serverKeyStore = ThrowawayCertificates.selfSigned(dir, "server", "ip:127.0.0.1,dns:localhost");
        serverCA = ThrowawayCertificates.pem(dir.resolve("server.pem"), List.of(ThrowawayCertificates.certificate(serverKeyStore)));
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
    public void acceptsAnyServerByDefault() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(serverKeyStore))
        {
            assertEquals(CommandLine.ExitCode.OK, head(server));
            assertEquals(CommandLine.ExitCode.OK, head(server, "--no-verify-server"));
        }
    }

    @Test
    public void verifyServerRefusesAServerTheJDKDoesNotTrust() throws Exception
    {
        try (TLSStubServer server = ThrowawayCertificates.server(serverKeyStore))
        {
            assertEquals(CommandLine.ExitCode.SOFTWARE, head(server, "--verify-server"));
            assertTrue(server.clientChains().isEmpty(), "the request reached a server that was not verified");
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
            // a given trust store is never ignored
            assertEquals(CommandLine.ExitCode.SOFTWARE, head(server, "--no-verify-server", "--cacert", strangerCA.toString()));
            assertTrue(server.clientChains().isEmpty(), "the request reached a server that was not verified");
        }
    }

}
