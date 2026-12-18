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
package com.atomgraph.linkeddatahub.github;

import jakarta.json.Json;
import jakarta.json.JsonArray;
import jakarta.json.JsonObject;
import jakarta.json.JsonObjectBuilder;
import jakarta.json.JsonStructure;
import java.io.File;
import java.io.IOException;
import java.io.StringReader;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Checks the test server against GitHub's REST API documentation, endpoint by endpoint: the statuses and response
 * fields of <a href="https://docs.github.com/en/rest/repos/contents">Contents</a> and
 * <a href="https://docs.github.com/en/rest/commits/commits">Commits</a> that graph versioning relies on.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GitHubApiServerTest
{

    private GitHubApiServer server;
    private HttpClient http;
    private String base;

    @BeforeEach
    public void setUp() throws IOException
    {
        File dir = Files.createTempDirectory("github-api-test").toFile();
        server = new GitHubApiServer(dir, "main");
        server.start(new InetSocketAddress("localhost", 0));
        http = HttpClient.newHttpClient();
        base = "http://localhost:" + server.getPort() + "/repos/acme/graphs/";
    }

    @AfterEach
    public void tearDown()
    {
        http.close();
        server.stop();
    }

    private record Answer(int status, byte[] body)
    {
        JsonStructure json()
        {
            return Json.createReader(new StringReader(new String(body, StandardCharsets.UTF_8))).read();
        }

        JsonObject object()
        {
            return (JsonObject)json();
        }

        JsonArray array()
        {
            return (JsonArray)json();
        }
    }

    private Answer send(String method, String path, String accept, JsonObject body) throws IOException, InterruptedException
    {
        HttpRequest.Builder request = HttpRequest.newBuilder(URI.create(base + path)).
            header("Accept", accept).
            method(method, body != null ? HttpRequest.BodyPublishers.ofString(body.toString()) : HttpRequest.BodyPublishers.noBody());
        HttpResponse<byte[]> response = http.send(request.build(), HttpResponse.BodyHandlers.ofByteArray());
        return new Answer(response.statusCode(), response.body());
    }

    private Answer get(String path) throws IOException, InterruptedException
    {
        return send("GET", path, "application/vnd.github+json", null);
    }

    private Answer put(String path, String content, String sha) throws IOException, InterruptedException
    {
        JsonObjectBuilder body = Json.createObjectBuilder().
            add("message", "PUT " + path).
            add("content", Base64.getEncoder().encodeToString(content.getBytes(StandardCharsets.UTF_8))).
            add("branch", "main").
            add("author", Json.createObjectBuilder().add("name", "https://localhost/agent#this").add("email", "noreply@linkeddatahub.invalid"));
        if (sha != null) body.add("sha", sha);
        return send("PUT", "contents/" + path, "application/vnd.github+json", body.build());
    }

    private Answer delete(String path, String sha) throws IOException, InterruptedException
    {
        JsonObjectBuilder body = Json.createObjectBuilder().add("message", "DELETE " + path).add("branch", "main").
            add("author", Json.createObjectBuilder().add("name", "https://localhost/agent#this").add("email", "noreply@linkeddatahub.invalid"));
        if (sha != null) body.add("sha", sha);
        return send("DELETE", "contents/" + path, "application/vnd.github+json", body.build());
    }

    /** The git blob SHA of content, which is what GitHub's <code>sha</code> of a file is. */
    private static String blobSha(String content) throws Exception
    {
        byte[] bytes = content.getBytes(StandardCharsets.UTF_8);
        MessageDigest sha1 = MessageDigest.getInstance("SHA-1");
        sha1.update(("blob " + bytes.length + "\0").getBytes(StandardCharsets.US_ASCII));
        return HexFormat.of().formatHex(sha1.digest(bytes));
    }

    @Test
    public void testCreateAnswers201WithBlobAndCommit() throws Exception
    {
        // "201 Created" for a new file, with content.sha the file's blob SHA and commit.sha the commit's
        Answer created = put("graphs/doc.nt", "<a> <b> <c> .\n", null);
        assertEquals(201, created.status());
        assertEquals(blobSha("<a> <b> <c> .\n"), created.object().getJsonObject("content").getString("sha"));
        JsonObject commit = created.object().getJsonObject("commit");
        assertEquals("https://localhost/agent#this", commit.getJsonObject("author").getString("name"));
        assertTrue(commit.getJsonObject("committer").getString("date").matches("\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\dZ"), "ISO 8601 to the second, UTC");
        assertEquals(1, commit.getJsonArray("parents").size());

        // the file at the branch: its blob SHA as JSON, its bytes under the raw media type
        Answer file = get("contents/graphs/doc.nt?ref=main");
        assertEquals(200, file.status());
        assertEquals(blobSha("<a> <b> <c> .\n"), file.object().getString("sha"));
        assertEquals("<a> <b> <c> .\n", new String(Base64.getMimeDecoder().decode(file.object().getString("content")), StandardCharsets.UTF_8));
        Answer raw = send("GET", "contents/graphs/doc.nt?ref=" + commit.getString("sha"), "application/vnd.github.raw+json", null);
        assertEquals(200, raw.status());
        assertArrayEquals("<a> <b> <c> .\n".getBytes(StandardCharsets.UTF_8), raw.body());
    }

    @Test
    public void testUpdateNeedsTheFilesSha() throws Exception
    {
        String sha = put("graphs/doc.nt", "v1", null).object().getJsonObject("content").getString("sha");

        // an existing file written without its SHA: "422 Validation failed"
        assertEquals(422, put("graphs/doc.nt", "v2", null).status());
        // with another SHA: "409 Conflict"
        assertEquals(409, put("graphs/doc.nt", "v2", blobSha("v0")).status());
        // with its SHA: "200 OK"
        Answer updated = put("graphs/doc.nt", "v2", sha);
        assertEquals(200, updated.status());
        assertEquals(blobSha("v2"), updated.object().getJsonObject("content").getString("sha"));
    }

    @Test
    public void testMissingFileAnswers404() throws Exception
    {
        assertEquals(404, get("contents/graphs/missing.nt?ref=main").status());
        assertEquals(404, send("GET", "contents/graphs/missing.nt", "application/vnd.github.raw+json", null).status());
    }

    @Test
    public void testDelete() throws Exception
    {
        String sha = put("graphs/doc.nt", "v1", null).object().getJsonObject("content").getString("sha");

        assertEquals(422, delete("graphs/doc.nt", null).status(), "sha is required");
        assertEquals(409, delete("graphs/doc.nt", blobSha("v0")).status(), "another SHA conflicts");
        Answer deleted = delete("graphs/doc.nt", sha);
        assertEquals(200, deleted.status());
        assertTrue(deleted.object().isNull("content"));
        assertEquals(404, get("contents/graphs/doc.nt?ref=main").status());
        assertEquals(404, delete("graphs/doc.nt", sha).status(), "a file that is not there");
    }

    @Test
    public void testWriteToAMissingBranchFails() throws Exception
    {
        JsonObject body = Json.createObjectBuilder().add("message", "m").add("content", "djE=").add("branch", "nowhere").build();
        assertEquals(404, send("PUT", "contents/graphs/doc.nt", "application/vnd.github+json", body).status());
    }

    @Test
    public void testFileAtAnEarlierCommit() throws Exception
    {
        Answer first = put("graphs/doc.nt", "v1", null);
        put("graphs/doc.nt", "v2", first.object().getJsonObject("content").getString("sha"));

        String firstSha = first.object().getJsonObject("commit").getString("sha");
        assertArrayEquals("v1".getBytes(StandardCharsets.UTF_8), send("GET", "contents/graphs/doc.nt?ref=" + firstSha, "application/vnd.github.raw+json", null).body());
        assertArrayEquals("v2".getBytes(StandardCharsets.UTF_8), send("GET", "contents/graphs/doc.nt?ref=main", "application/vnd.github.raw+json", null).body());
    }

    @Test
    public void testListCommitsOfAPathNewestFirstAndPaged() throws Exception
    {
        String sha = put("graphs/doc.nt", "v1", null).object().getJsonObject("content").getString("sha");
        put("graphs/other.nt", "x", null); // another file's commit is not in the path's history
        sha = put("graphs/doc.nt", "v2", sha).object().getJsonObject("content").getString("sha");
        String deletion = delete("graphs/doc.nt", sha).object().getJsonObject("commit").getString("sha");

        JsonArray all = get("commits?path=graphs/doc.nt&sha=main&per_page=100&page=1").array();
        assertEquals(3, all.size(), "creation, update and deletion");
        assertEquals(deletion, all.getJsonObject(0).getString("sha"), "most recent first");
        JsonObject author = all.getJsonObject(0).getJsonObject("commit").getJsonObject("author");
        assertEquals("https://localhost/agent#this", author.getString("name"));
        assertTrue(author.getString("date").endsWith("Z"));

        assertEquals(1, get("commits?path=graphs/doc.nt&sha=main&per_page=1").array().size());
        JsonArray second = get("commits?path=graphs/doc.nt&sha=main&per_page=2&page=2").array();
        assertEquals(1, second.size());
        assertEquals(all.getJsonObject(2).getString("sha"), second.getJsonObject(0).getString("sha"));
        assertEquals(0, get("commits?path=graphs/never.nt&sha=main").array().size(), "a path without history lists none");
    }

    @Test
    public void testGetCommit() throws Exception
    {
        JsonObject commit = put("graphs/doc.nt", "v1", null).object().getJsonObject("commit");

        Answer answer = get("commits/" + commit.getString("sha"));
        assertEquals(200, answer.status());
        assertEquals(commit.getJsonObject("committer").getString("date"), answer.object().getJsonObject("commit").getJsonObject("committer").getString("date"));
        assertEquals(422, get("commits/" + "0".repeat(40)).status(), "no commit for that SHA");
    }

    @Test
    public void testConcurrentWritesTakeTheBranchHeadOptimistically() throws Exception
    {
        // writers of different files race for one branch head: each lands, or answers 409 and changes nothing
        int writers = 24;
        ExecutorService pool = Executors.newFixedThreadPool(writers);
        List<Future<Answer>> answers = new ArrayList<>();
        for (int i = 0; i < writers; i++)
        {
            final int n = i;
            answers.add(pool.submit((Callable<Answer>)() -> put("graphs/doc-" + n + ".nt", "v" + n, null)));
        }
        pool.shutdown();

        int landed = 0;
        for (int i = 0; i < writers; i++)
        {
            Answer answer = answers.get(i).get();
            assertTrue(answer.status() == 201 || answer.status() == 409, "201 or 409, not " + answer.status());
            boolean there = get("contents/graphs/doc-" + i + ".nt?ref=main").status() == 200;
            assertEquals(answer.status() == 201, there, "a file is at the head exactly when its write answered 201");
            if (there) landed++;
        }
        assertEquals(landed + 1, get("commits?sha=main&per_page=100").array().size(), "one commit per write that landed, after the first");
    }

}
