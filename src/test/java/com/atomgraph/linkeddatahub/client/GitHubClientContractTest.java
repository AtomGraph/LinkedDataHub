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

import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * The client's whole contract with a GitHub REST API, run against a real one: GitHub itself, or the test server the
 * HTTP suites version their writes to (<code>tests/github-api</code>). The same test passing against both is what
 * keeps the test server honest. It runs only when told where:
 * <dl>
 *   <dt><code>GITHUB_API_CONTRACT_REPO</code></dt><dd><code>owner/repo</code> to write to</dd>
 *   <dt><code>GITHUB_API_CONTRACT_BASE</code></dt><dd>the API base, <code>https://api.github.com</code> when unset</dd>
 *   <dt><code>GITHUB_API_CONTRACT_TOKEN</code></dt><dd>the token, none when unset</dd>
 *   <dt><code>GITHUB_API_CONTRACT_BRANCH</code></dt><dd>an existing branch to commit on, <code>main</code> when unset</dd>
 * </dl>
 * Its files go under a path of their own and are deleted at the end.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@EnabledIfEnvironmentVariable(named = "GITHUB_API_CONTRACT_REPO", matches = ".+/.+")
public class GitHubClientContractTest
{

    private Client http;
    private GitHubClient client;
    private String prefix;

    @BeforeEach
    public void setUp()
    {
        String[] repo = System.getenv("GITHUB_API_CONTRACT_REPO").split("/");
        String base = System.getenv("GITHUB_API_CONTRACT_BASE");
        String token = System.getenv("GITHUB_API_CONTRACT_TOKEN");
        String branch = System.getenv("GITHUB_API_CONTRACT_BRANCH");

        http = ClientBuilder.newClient();
        client = new GitHubClient(http, base != null && !base.isEmpty() ? URI.create(base) : GitHubClient.API_BASE,
            token != null && !token.isEmpty() ? token : null, repo[0], repo[1], branch != null && !branch.isEmpty() ? branch : "main");
        prefix = "contract-" + UUID.randomUUID();
    }

    @AfterEach
    public void tearDown()
    {
        http.close();
    }

    @Test
    public void testFileLifecycle()
    {
        String path = prefix + "/doc.nt";
        byte[] v1 = "<urn:a> <urn:b> \"v1\" .\n".getBytes(StandardCharsets.UTF_8);
        byte[] v2 = "<urn:a> <urn:b> \"v2\" .\n".getBytes(StandardCharsets.UTF_8);

        assertTrue(client.getFileSha(path).isEmpty(), "no file yet");
        assertTrue(client.listCommits(path).isEmpty(), "no history yet");

        GitHubClient.Commit first = client.putFile(path, v1, "PUT " + path, "https://localhost/agent#this");
        assertEquals(first.blobSha(), client.getFileSha(path).orElseThrow(), "the file is at the blob the commit made");
        assertTrue(first.datetime() != null, "the commit carries its committer datetime");

        GitHubClient.Commit second = client.putFile(path, v2, "PUT " + path, "https://localhost/agent#this");
        assertArrayEquals(v1, client.getFileAtCommit(path, first.commitSha()).orElseThrow(), "the first version at the first commit");
        assertArrayEquals(v2, client.getFileAtCommit(path, second.commitSha()).orElseThrow(), "the second at the second");
        assertTrue(client.getFileAtCommit(prefix + "/missing.nt", second.commitSha()).isEmpty());

        List<GitHubClient.CommitInfo> history = client.listCommits(path);
        assertEquals(List.of(second.commitSha(), first.commitSha()), history.stream().map(GitHubClient.CommitInfo::sha).toList(), "most recent first");
        assertEquals("https://localhost/agent#this", history.get(0).authorName(), "authored as the agent");

        GitHubClient.CommitInfo latest = client.getLatestCommit(path).orElseThrow();
        assertEquals(second.commitSha(), latest.sha());
        assertEquals(second.datetime(), client.getCommitDate(second.commitSha()).orElseThrow(), "the commit's date is the committer datetime the write answered");

        client.deleteFile(path, "DELETE " + path, "https://localhost/agent#this");
        assertTrue(client.getFileSha(path).isEmpty(), "deleted");
        assertEquals(3, client.listCommits(path).size(), "the deletion is in the file's history");
        client.deleteFile(path, "DELETE " + path, "https://localhost/agent#this"); // a no-op
    }

    @Test
    public void testConcurrentWritersAllLand() throws Exception
    {
        // writers of different files race for the one branch head; the client's conflict handling lands every write
        int writers = 3;
        ExecutorService pool = Executors.newFixedThreadPool(writers);
        List<Future<GitHubClient.Commit>> commits = new ArrayList<>();
        for (int i = 0; i < writers; i++)
        {
            String path = prefix + "/concurrent-" + i + ".nt";
            byte[] content = ("<urn:a> <urn:b> \"" + i + "\" .\n").getBytes(StandardCharsets.UTF_8);
            commits.add(pool.submit((Callable<GitHubClient.Commit>)() -> client.putFile(path, content, "PUT " + path, "https://localhost/agent#this")));
        }
        pool.shutdown();

        for (int i = 0; i < writers; i++)
        {
            String path = prefix + "/concurrent-" + i + ".nt";
            assertEquals(commits.get(i).get().blobSha(), client.getFileSha(path).orElseThrow(), "write " + i + " landed");
            client.deleteFile(path, "DELETE " + path, "https://localhost/agent#this");
        }
    }

}
