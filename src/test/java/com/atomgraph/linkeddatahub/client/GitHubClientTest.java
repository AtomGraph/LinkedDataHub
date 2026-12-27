/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.client;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import jakarta.json.Json;
import jakarta.json.JsonArrayBuilder;
import jakarta.json.JsonObject;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Tests the GitHub API client against a local fake server.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GitHubClientTest
{

    private HttpServer server;
    private Client httpClient;
    private GitHubClient gitHubClient;

    /** Requests received by the fake server: method, path+query, Accept header, body */
    private record Received(String method, String uri, String accept, String body) { }
    private final List<Received> received = new ArrayList<>();

    private String fileSha = null; // null = file does not exist on the fake server
    private byte[] fileContent = null;
    private int rateLimitResponses = 0; // number of upcoming requests to answer with 429
    private int spentQuotaResponses = 0; // number of upcoming requests to answer with 403 for a spent quota
    private long quotaReset = 0; // x-ratelimit-reset of those, in epoch seconds
    private int serverErrorResponses = 0; // number of upcoming requests to answer with 500
    private int conflictResponses = 0; // number of upcoming writes to answer with 409
    private int laggingProbes = 0; // number of upcoming SHA probes to answer with 404 though the file exists
    private int commitCount = 2; // number of commits in the fake file history

    private static Optional<String> queryParam(String query, String name)
    {
        if (query == null) return Optional.empty();

        for (String pair : query.split("&"))
            if (pair.startsWith(name + "=")) return Optional.of(pair.substring(name.length() + 1));

        return Optional.empty();
    }

    @BeforeEach
    public void setUp() throws IOException
    {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", this::handle);
        server.start();

        httpClient = ClientBuilder.newClient();
        gitHubClient = new GitHubClient(httpClient, URI.create("http://127.0.0.1:" + server.getAddress().getPort()),
            "test-token", "acme", "graphs", "main");
        gitHubClient.serverErrorRetryDelayMillis = 1;
    }

    @AfterEach
    public void tearDown()
    {
        httpClient.close();
        server.stop(0);
    }

    private void handle(HttpExchange exchange) throws IOException
    {
        String body;
        try (InputStream in = exchange.getRequestBody())
        {
            body = new String(in.readAllBytes(), StandardCharsets.UTF_8);
        }
        received.add(new Received(exchange.getRequestMethod(), exchange.getRequestURI().toString(),
            exchange.getRequestHeaders().getFirst("Accept"), body));

        if (rateLimitResponses > 0)
        {
            rateLimitResponses--;
            exchange.getResponseHeaders().set("Retry-After", "0");
            exchange.sendResponseHeaders(429, -1);
            exchange.close();
            return;
        }

        if (spentQuotaResponses > 0)
        {
            spentQuotaResponses--;
            exchange.getResponseHeaders().set("x-ratelimit-limit", "5000");
            exchange.getResponseHeaders().set("x-ratelimit-remaining", "0");
            exchange.getResponseHeaders().set("x-ratelimit-reset", Long.toString(quotaReset));
            exchange.sendResponseHeaders(403, -1);
            exchange.close();
            return;
        }

        if (serverErrorResponses > 0)
        {
            serverErrorResponses--;
            exchange.sendResponseHeaders(500, -1);
            exchange.close();
            return;
        }

        String path = exchange.getRequestURI().getPath();
        String method = exchange.getRequestMethod();

        if (path.startsWith("/repos/acme/graphs/contents/"))
        {
            switch (method)
            {
                case "GET" ->
                {
                    boolean lagging = laggingProbes > 0 && !"application/vnd.github.raw+json".equals(exchange.getRequestHeaders().getFirst("Accept"));
                    if (lagging) laggingProbes--;
                    if (fileSha == null || lagging)
                    {
                        respond(exchange, 404, "{\"message\": \"Not Found\"}");
                        return;
                    }
                    if ("application/vnd.github.raw+json".equals(exchange.getRequestHeaders().getFirst("Accept")))
                    {
                        exchange.getResponseHeaders().set("Content-Type", "application/vnd.github.raw+json");
                        exchange.sendResponseHeaders(200, fileContent.length);
                        exchange.getResponseBody().write(fileContent);
                        exchange.close();
                        return;
                    }
                    respond(exchange, 200, Json.createObjectBuilder().add("sha", fileSha).build().toString());
                }
                case "PUT" ->
                {
                    if (conflictResponses > 0)
                    {
                        conflictResponses--;
                        fileSha = "blob-conflict-" + received.size(); // the competing write moved the file, which is what the conflict reports
                        respond(exchange, 409, "{\"message\": \"" + fileSha + " does not match the supplied SHA\"}");
                        return;
                    }
                    JsonObject json = Json.createReader(new ByteArrayInputStream(body.getBytes(StandardCharsets.UTF_8))).readObject();
                    // as the host does: a file that exists is written only with its blob SHA
                    if (fileSha != null && !json.containsKey("sha"))
                    {
                        respond(exchange, 422, "{\"message\": \"Invalid request. \\\"sha\\\" wasn't supplied.\"}");
                        return;
                    }
                    if (fileSha != null && !fileSha.equals(json.getString("sha")))
                    {
                        respond(exchange, 409, "{\"message\": \"" + fileSha + " does not match the supplied SHA\"}");
                        return;
                    }
                    boolean creating = fileSha == null;
                    fileContent = Base64.getDecoder().decode(json.getString("content"));
                    fileSha = "blob-" + received.size();
                    respond(exchange, creating ? 201 : 200, Json.createObjectBuilder().
                        add("commit", Json.createObjectBuilder().add("sha", "commit-" + received.size())).
                        add("content", Json.createObjectBuilder().add("sha", fileSha)).
                        build().toString());
                }
                case "DELETE" ->
                {
                    if (conflictResponses > 0)
                    {
                        conflictResponses--;
                        fileSha = "blob-conflict-" + received.size(); // the competing write moved the file, which is what the conflict reports
                        respond(exchange, 409, "{\"message\": \"" + fileSha + " does not match the supplied SHA\"}");
                        return;
                    }
                    fileSha = null;
                    fileContent = null;
                    respond(exchange, 200, "{}");
                }
                default -> respond(exchange, 405, "{}");
            }
            return;
        }

        if (path.equals("/repos/acme/graphs/commits"))
        {
            // serve the requested page of a synthetic history of commitCount commits, most recent first
            int page = Integer.parseInt(queryParam(exchange.getRequestURI().getQuery(), "page").orElse("1"));
            int offset = (page - 1) * GitHubClient.COMMITS_PER_PAGE;

            JsonArrayBuilder array = Json.createArrayBuilder();
            for (int i = offset; i < Math.min(offset + GitHubClient.COMMITS_PER_PAGE, commitCount); i++)
            {
                int sequence = commitCount - i; // sha-N counts down from the newest commit
                array.add(Json.createObjectBuilder().
                    add("sha", "sha-" + sequence).
                    add("commit", Json.createObjectBuilder().
                        add("author", Json.createObjectBuilder().
                            add("date", Instant.parse("2026-08-17T10:00:00Z").plusSeconds(3600L * (sequence - 1)).toString()).
                            add("name", "https://localhost/agent#this"))));
            }

            respond(exchange, 200, array.build().toString());
            return;
        }

        if (path.startsWith("/repos/acme/graphs/commits/"))
        {
            respond(exchange, 200, Json.createObjectBuilder().
                add("commit", Json.createObjectBuilder().
                    add("committer", Json.createObjectBuilder().add("date", "2026-08-17T10:00:00Z"))).
                build().toString());
            return;
        }

        respond(exchange, 404, "{}");
    }

    private void respond(HttpExchange exchange, int status, String json) throws IOException
    {
        byte[] bytes = json.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, bytes.length);
        exchange.getResponseBody().write(bytes);
        exchange.close();
    }

    @Test
    public void testPutFileCreatesWithoutSha()
    {
        GitHubClient.Commit commit = gitHubClient.putFile("graphs/doc.nt", "<a> <b> <c> .\n".getBytes(StandardCharsets.UTF_8), "PUT https://localhost/doc/", "https://localhost/agent#this");

        // create: SHA probe 404s, then PUT without "sha"
        assertEquals(2, received.size());
        assertEquals("GET", received.get(0).method());
        assertEquals("PUT", received.get(1).method());
        JsonObject put = Json.createReader(new ByteArrayInputStream(received.get(1).body().getBytes(StandardCharsets.UTF_8))).readObject();
        assertTrue(!put.containsKey("sha"));
        assertEquals("main", put.getString("branch"));
        assertEquals("https://localhost/agent#this", put.getJsonObject("author").getString("name"));
        assertEquals("<a> <b> <c> .\n", new String(Base64.getDecoder().decode(put.getString("content")), StandardCharsets.UTF_8));
        assertEquals("commit-2", commit.commitSha());
    }

    @Test
    public void testPutFileUpdatesWithSha()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();

        gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "PUT", "agent");

        // update: SHA probe succeeds, then PUT with "sha"
        assertEquals(2, received.size());
        JsonObject put = Json.createReader(new ByteArrayInputStream(received.get(1).body().getBytes(StandardCharsets.UTF_8))).readObject();
        assertTrue(put.containsKey("sha"));
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), fileContent);
    }

    @Test
    public void testGetFileAtCommitUsesRawMediaType()
    {
        gitHubClient.putFile("graphs/doc.nt", "raw content".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();

        Optional<byte[]> content = gitHubClient.getFileAtCommit("graphs/doc.nt", "commit-2");

        assertArrayEquals("raw content".getBytes(StandardCharsets.UTF_8), content.get());
        assertEquals("application/vnd.github.raw+json", received.get(0).accept());
    }

    @Test
    public void testGetFileAtCommitNotFound()
    {
        assertTrue(gitHubClient.getFileAtCommit("graphs/missing.nt", "commit-1").isEmpty());
    }

    @Test
    public void testDeleteFile()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();

        gitHubClient.deleteFile("graphs/doc.nt", "DELETE https://localhost/doc/", "agent");

        assertEquals(2, received.size()); // SHA probe + DELETE
        assertEquals("DELETE", received.get(1).method());
        JsonObject delete = Json.createReader(new ByteArrayInputStream(received.get(1).body().getBytes(StandardCharsets.UTF_8))).readObject();
        assertTrue(delete.containsKey("sha"));
    }

    @Test
    public void testDeleteMissingFileIsNoOp()
    {
        gitHubClient.deleteFile("graphs/missing.nt", "DELETE", "agent");

        assertEquals(1, received.size()); // only the SHA probe, no DELETE
    }

    @Test
    public void testConflictingCommitIsRetriedWithRefreshedSha()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        conflictResponses = 1;

        GitHubClient.Commit commit = gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "PUT", "agent");

        // SHA probe + conflicting PUT, then a fresh probe + the PUT that succeeds
        assertEquals(4, received.size());
        assertEquals("GET", received.get(2).method());
        assertEquals("PUT", received.get(3).method());
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), fileContent);
        assertEquals(fileSha, commit.blobSha());

        // the retried request carries the SHA read after the conflict, not the one it conflicted on
        JsonObject conflicted = Json.createReader(new ByteArrayInputStream(received.get(1).body().getBytes(StandardCharsets.UTF_8))).readObject();
        JsonObject retried = Json.createReader(new ByteArrayInputStream(received.get(3).body().getBytes(StandardCharsets.UTF_8))).readObject();
        assertNotEquals(conflicted.getString("sha"), retried.getString("sha"));
    }

    /**
     * A caller that knows the file's blob SHA, from its own last commit, sends it: the host is not asked for it.
     */
    @Test
    public void testKnownShaIsSentWithoutAProbe()
    {
        GitHubClient.Commit first = gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();

        GitHubClient.Commit second = gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "PATCH", "agent", first.blobSha());

        assertEquals(1, received.size()); // the PUT alone
        assertEquals("PUT", received.get(0).method());
        JsonObject sent = Json.createReader(new ByteArrayInputStream(received.get(0).body().getBytes(StandardCharsets.UTF_8))).readObject();
        assertEquals(first.blobSha(), sent.getString("sha"));
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), fileContent);
        assertEquals(fileSha, second.blobSha());
    }

    /**
     * A caller that knows the branch has no file at the path creates it with one request: the host is not asked for
     * a blob SHA there cannot be.
     */
    @Test
    public void testCreateFileMakesNoProbe()
    {
        GitHubClient.Commit commit = gitHubClient.createFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");

        assertEquals(1, received.size()); // the PUT alone
        assertEquals("PUT", received.get(0).method());
        JsonObject sent = Json.createReader(new ByteArrayInputStream(received.get(0).body().getBytes(StandardCharsets.UTF_8))).readObject();
        assertTrue(!sent.containsKey("sha"));
        assertArrayEquals("v1".getBytes(StandardCharsets.UTF_8), fileContent);
        assertEquals(fileSha, commit.blobSha());
    }

    /**
     * A file that is there after all is not overwritten blindly: the host refuses the write without a SHA (422), the
     * SHA is read and the write sent again.
     */
    @Test
    public void testCreateFileThatExistsIsReadAndSentAgain()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();

        GitHubClient.Commit commit = gitHubClient.createFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "PUT", "agent");

        assertEquals(3, received.size()); // the refused PUT, a probe, the PUT that succeeds
        assertEquals("PUT", received.get(0).method());
        assertEquals("GET", received.get(1).method());
        assertEquals("PUT", received.get(2).method());
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), fileContent);
        assertEquals(fileSha, commit.blobSha());
    }

    /**
     * A known SHA that is no longer the file's (something else wrote the branch) is refused; the SHA is then read from
     * the host and the write sent again.
     */
    @Test
    public void testStaleKnownShaIsReadAgain()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();

        gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "PATCH", "agent", "blob-of-an-older-state");

        assertEquals(3, received.size()); // the refused PUT, a probe, the PUT that succeeds
        assertEquals("GET", received.get(1).method());
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), fileContent);
    }

    /**
     * The host's reading of a file lags behind a commit made a moment before: a probe right after a create can answer
     * that the file does not exist, and the write that follows, sent without a SHA, is refused with 422. It is sent
     * again with the SHA read once the host has caught up.
     */
    @Test
    public void testWriteRefusedAfterALaggingProbeIsRetried()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        laggingProbes = 1;

        GitHubClient.Commit commit = gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "POST", "agent");

        assertEquals(4, received.size()); // lagging probe + refused PUT, then probe + the PUT that succeeds
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), fileContent);
        assertEquals(fileSha, commit.blobSha());
    }

    /**
     * A write the host keeps refusing fails with the reason the host gave, which is the caller's to log.
     */
    @Test
    public void testRefusedWriteFailsWithTheHostsReason()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        laggingProbes = GitHubClient.MAX_CONFLICT_RETRIES + 1;

        RuntimeException ex = assertThrows(RuntimeException.class, () -> gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "POST", "agent"));

        assertTrue(ex.getMessage().contains("failed with status 422"), ex.getMessage());
        assertTrue(ex.getMessage().contains("wasn't supplied"), ex.getMessage());
    }

    @Test
    public void testConflictingDeletionIsRetried()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        conflictResponses = 1;

        gitHubClient.deleteFile("graphs/doc.nt", "DELETE", "agent");

        assertEquals(4, received.size()); // probe + conflicting DELETE, then probe + the DELETE that succeeds
        assertEquals("DELETE", received.get(3).method());
        assertNull(fileSha);
    }

    @Test
    public void testConflictFailsWhenRetriesAreExhausted()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        conflictResponses = GitHubClient.MAX_CONFLICT_RETRIES + 1;

        // a lost commit is the caller's to log: versioning is best-effort, but it must not be silent
        assertThrows(RuntimeException.class, () -> gitHubClient.putFile("graphs/doc.nt", "v2".getBytes(StandardCharsets.UTF_8), "PUT", "agent"));
        assertEquals(2 * (GitHubClient.MAX_CONFLICT_RETRIES + 1), received.size()); // probe + PUT per attempt
    }

    @Test
    public void testRequestGitHubFailsToServeIsRetried()
    {
        serverErrorResponses = 2;

        GitHubClient.Commit commit = gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");

        assertNotNull(commit.commitSha());
        assertEquals(0, serverErrorResponses, "both failures were answered and asked again");
    }

    @Test
    public void testRequestGitHubKeepsFailingToServeFailsWhenRetriesAreExhausted()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        serverErrorResponses = 100;

        RuntimeException ex = assertThrows(RuntimeException.class, () -> gitHubClient.getFileAtCommit("graphs/doc.nt", "commit-2"));

        assertTrue(ex.getMessage().contains("failed with status 500"), ex.getMessage());
        assertEquals(1 + GitHubClient.MAX_SERVER_ERROR_RETRIES, received.size(), "the request, then a bounded number of retries");
    }

    @Test
    public void testRateLimitedRequestIsRetried()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        rateLimitResponses = 1;

        Optional<byte[]> content = gitHubClient.getFileAtCommit("graphs/doc.nt", "commit-2");

        assertTrue(content.isPresent());
        assertEquals(2, received.size()); // 429 response, then the retry
    }

    /**
     * A spent quota (403, <code>x-ratelimit-remaining: 0</code>, no <code>Retry-After</code>) that resets in minutes
     * fails the request at once: a retry seconds later is refused again, and waiting for it held up a document's GET
     * (its Memento link) long enough for a WebID read during authentication to time out.
     */
    @Test
    public void testSpentQuotaIsNotRetriedBeforeItsReset()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        spentQuotaResponses = 100;
        quotaReset = Instant.now().getEpochSecond() + 3600;

        long start = System.nanoTime();
        RuntimeException ex = assertThrows(RuntimeException.class, () -> gitHubClient.getLatestCommit("graphs/doc.nt"));
        long elapsedMillis = (System.nanoTime() - start) / 1_000_000;

        assertTrue(ex.getMessage().contains("failed with status 403"), ex.getMessage());
        assertEquals(1, received.size(), "the request is not sent again before the quota is reset");
        assertTrue(elapsedMillis < 1000, "no wait for a reset an hour off, took " + elapsedMillis + "ms");
    }

    /**
     * A spent quota that resets within {@link GitHubClient#MAX_RATE_LIMIT_RESET_WAIT_SECONDS} is waited for and the
     * request retried.
     */
    @Test
    public void testSpentQuotaResettingNowIsRetried()
    {
        gitHubClient.putFile("graphs/doc.nt", "v1".getBytes(StandardCharsets.UTF_8), "PUT", "agent");
        received.clear();
        spentQuotaResponses = 1;
        quotaReset = Instant.now().getEpochSecond() - 1; // already reset

        assertTrue(gitHubClient.getLatestCommit("graphs/doc.nt").isPresent());
        assertEquals(2, received.size()); // 403 response, then the retry
    }

    @Test
    public void testGetCommitDate()
    {
        assertEquals(Optional.of(Instant.parse("2026-08-17T10:00:00Z")), gitHubClient.getCommitDate("commit-1"));
    }

    @Test
    public void testListCommits()
    {
        var commits = gitHubClient.listCommits("graphs/doc.nt");

        assertEquals(2, commits.size());
        assertEquals(new GitHubClient.CommitInfo("sha-2", Instant.parse("2026-08-17T11:00:00Z"), "https://localhost/agent#this"), commits.get(0));
        assertTrue(received.get(0).uri().contains("path=graphs") && received.get(0).uri().contains("sha=main"));
    }

    @Test
    public void testListCommitsPagesThroughHistory()
    {
        commitCount = GitHubClient.COMMITS_PER_PAGE + 50;

        var commits = gitHubClient.listCommits("graphs/doc.nt");

        // a TimeMap has to be comprehensive, so a full first page must not end the walk
        assertEquals(GitHubClient.COMMITS_PER_PAGE + 50, commits.size());
        assertEquals(2, received.size());
        assertTrue(received.get(1).uri().contains("page=2"));
        assertEquals("sha-" + (GitHubClient.COMMITS_PER_PAGE + 50), commits.get(0).sha()); // newest first
        assertEquals("sha-1", commits.get(commits.size() - 1).sha());
    }

    @Test
    public void testListCommitsStopsOnExactPageBoundary()
    {
        commitCount = GitHubClient.COMMITS_PER_PAGE;

        var commits = gitHubClient.listCommits("graphs/doc.nt");

        // a full page is followed by an empty one, which ends the walk
        assertEquals(GitHubClient.COMMITS_PER_PAGE, commits.size());
        assertEquals(2, received.size());
    }

}
