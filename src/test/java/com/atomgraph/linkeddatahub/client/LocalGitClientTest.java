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

import com.atomgraph.linkeddatahub.server.util.GraphVersioningService;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import org.eclipse.jgit.lib.Constants;
import org.eclipse.jgit.lib.Repository;
import org.eclipse.jgit.revwalk.RevCommit;
import org.eclipse.jgit.revwalk.RevWalk;
import org.eclipse.jgit.storage.file.FileRepositoryBuilder;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/**
 * Graph versioning into a bare repository on the local file system.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LocalGitClientTest
{

    private static final String AGENT = "https://localhost:4443/agent#this";

    @TempDir
    Path dir;

    private Path repoDir;
    private LocalGitClient client;

    @BeforeEach
    public void setUp()
    {
        repoDir = dir.resolve("versions.git");
        client = new LocalGitClient(repoDir, "main");
    }

    private static byte[] bytes(String string)
    {
        return string.getBytes(StandardCharsets.UTF_8);
    }

    @Test
    public void testCreatesABareRepositoryWhoseHeadIsTheBranch() throws Exception
    {
        assertTrue(Files.isDirectory(repoDir.resolve("objects")));
        try (Repository repository = new FileRepositoryBuilder().setGitDir(repoDir.toFile()).setBare().build())
        {
            assertTrue(repository.isBare());
            assertEquals(Constants.R_HEADS + "main", repository.exactRef(Constants.HEAD).getTarget().getName());
        }
    }

    @Test
    public void testPutCommitsTheFileAuthoredByTheAgent() throws Exception
    {
        Instant before = Instant.now().truncatedTo(ChronoUnit.SECONDS);
        GitRepositoryClient.Commit commit = client.putFile("graphs/doc.nt", bytes("<a> <b> <c> .\n"), "PUT https://localhost/doc/", AGENT);

        assertEquals(40, commit.commitSha().length());
        assertNotNull(commit.datetime());
        assertFalse(commit.datetime().isBefore(before));
        assertArrayEquals(bytes("<a> <b> <c> .\n"), client.getFileAtCommit("graphs/doc.nt", commit.commitSha()).orElseThrow());
        assertEquals(commit.datetime(), client.getCommitDate(commit.commitSha()).orElseThrow());

        // what plain git reads: the commit on the branch, its author the agent's WebID and its message the write
        try (Repository repository = new FileRepositoryBuilder().setGitDir(repoDir.toFile()).setBare().build();
            RevWalk walk = new RevWalk(repository))
        {
            RevCommit head = walk.parseCommit(repository.resolve("refs/heads/main"));
            assertEquals(commit.commitSha(), head.name());
            assertEquals(AGENT, head.getAuthorIdent().getName());
            assertEquals(GitRepositoryClient.AUTHOR_EMAIL, head.getAuthorIdent().getEmailAddress());
            assertEquals("PUT https://localhost/doc/", head.getFullMessage());
        }
    }

    @Test
    public void testHistoryListsTheCommitsOfOneFileMostRecentFirst()
    {
        GitRepositoryClient.Commit first = client.putFile("graphs/doc.nt", bytes("v1"), "PUT", AGENT);
        GitRepositoryClient.Commit other = client.putFile("graphs/other.nt", bytes("x"), "PUT", AGENT);
        GitRepositoryClient.Commit second = client.putFile("graphs/doc.nt", bytes("v2"), "PUT", "Not A URI");

        List<GitRepositoryClient.CommitInfo> history = client.listCommits("graphs/doc.nt");
        assertEquals(List.of(second.commitSha(), first.commitSha()), history.stream().map(GitRepositoryClient.CommitInfo::sha).toList(),
            "a commit of another file is not in this file's history");
        assertEquals("Not A URI", history.get(0).authorName());
        assertEquals(second.datetime(), history.get(0).datetime());
        assertEquals(second.commitSha(), client.getLatestCommit("graphs/doc.nt").orElseThrow().sha());
        assertEquals(other.commitSha(), client.getLatestCommit("graphs/other.nt").orElseThrow().sha());

        // each version holds the content it was committed with, and the other file is in both trees untouched
        assertArrayEquals(bytes("v1"), client.getFileAtCommit("graphs/doc.nt", first.commitSha()).orElseThrow());
        assertArrayEquals(bytes("v2"), client.getFileAtCommit("graphs/doc.nt", second.commitSha()).orElseThrow());
        assertArrayEquals(bytes("x"), client.getFileAtCommit("graphs/other.nt", second.commitSha()).orElseThrow());
        assertTrue(client.getFileAtCommit("graphs/other.nt", first.commitSha()).isEmpty(), "not written yet at the first commit");
    }

    @Test
    public void testNoHistoryBeforeTheFirstCommit()
    {
        assertTrue(client.listCommits("graphs/doc.nt").isEmpty());
        assertTrue(client.getLatestCommit("graphs/doc.nt").isEmpty());
        client.deleteFile("graphs/doc.nt", "DELETE", AGENT); // nothing to delete: no commit
        assertTrue(client.getLatestCommit("graphs/doc.nt").isEmpty());
    }

    @Test
    public void testDeleteRemovesTheFileAndIsInItsHistory()
    {
        GitRepositoryClient.Commit put = client.putFile("graphs/doc.nt", bytes("v1"), "PUT", AGENT);
        client.deleteFile("graphs/doc.nt", "DELETE", AGENT);

        List<GitRepositoryClient.CommitInfo> history = client.listCommits("graphs/doc.nt");
        assertEquals(2, history.size());
        assertEquals(put.commitSha(), history.get(1).sha());
        assertTrue(client.getFileAtCommit("graphs/doc.nt", history.get(0).sha()).isEmpty(), "gone at the deleting commit");
        assertArrayEquals(bytes("v1"), client.getFileAtCommit("graphs/doc.nt", put.commitSha()).orElseThrow(), "still in the version before");

        client.deleteFile("graphs/doc.nt", "DELETE", AGENT); // already gone: no commit
        assertEquals(2, client.listCommits("graphs/doc.nt").size());
    }

    @Test
    public void testAVersionIsNamedByAFullOrAbbreviatedShaOnly()
    {
        GitRepositoryClient.Commit commit = client.putFile("graphs/doc.nt", bytes("v1"), "PUT", AGENT);

        assertTrue(client.getFileAtCommit("graphs/doc.nt", commit.commitSha().substring(0, 7)).isPresent());
        assertTrue(client.getCommitDate(commit.commitSha().substring(0, 7)).isPresent());
        assertTrue(client.getFileAtCommit("graphs/doc.nt", "main").isEmpty(), "a branch name names no version");
        assertTrue(client.getFileAtCommit("graphs/doc.nt", "HEAD~0").isEmpty(), "nor does a revision expression");
        assertTrue(client.getFileAtCommit("graphs/doc.nt", "0000000").isEmpty(), "an unknown commit");
        assertTrue(client.getFileAtCommit("graphs/doc.nt", commit.blobSha()).isEmpty(), "a blob is not a commit");
        assertTrue(client.getCommitDate("deadbeef").isEmpty());
        assertTrue(client.getFileAtCommit("graphs", commit.commitSha()).isEmpty(), "a directory is not a file");
    }

    @Test
    public void testTwoClientsOfOneRepositoryCommitToTheSameBranchOneAfterTheOther() throws Exception
    {
        LocalGitClient admin = new LocalGitClient(repoDir, "main");
        assertEquals(client.getRepositoryId(), admin.getRepositoryId(), "one repository: one commit chain");

        // concurrent commits, as two dataspaces' writes would make without the service's chain: none is lost
        ExecutorService executor = Executors.newFixedThreadPool(4);
        try
        {
            List<Future<GitRepositoryClient.Commit>> futures = new ArrayList<>();
            for (int i = 0; i < 4; i++)
            {
                String path = "graphs/doc-" + i + ".nt";
                LocalGitClient writer = i % 2 == 0 ? client : admin;
                futures.add(executor.submit(() -> writer.putFile(path, bytes(path), "PUT", AGENT)));
            }
            for (Future<GitRepositoryClient.Commit> future : futures) future.get();
        }
        finally
        {
            executor.shutdown();
        }

        String head;
        try (Repository repository = new FileRepositoryBuilder().setGitDir(repoDir.toFile()).setBare().build())
        {
            head = repository.resolve("refs/heads/main").name();
        }
        for (int i = 0; i < 4; i++)
            assertArrayEquals(bytes("graphs/doc-" + i + ".nt"), client.getFileAtCommit("graphs/doc-" + i + ".nt", head).orElseThrow());
    }

    @Test
    public void testBranchesOfOneRepositoryAreApart()
    {
        LocalGitClient other = new LocalGitClient(repoDir, "ci-1");
        client.putFile("graphs/doc.nt", bytes("main"), "PUT", AGENT);
        other.putFile("graphs/doc.nt", bytes("ci"), "PUT", AGENT);

        assertEquals(1, client.listCommits("graphs/doc.nt").size());
        assertEquals(1, other.listCommits("graphs/doc.nt").size());
        assertArrayEquals(bytes("ci"), other.getFileAtCommit("graphs/doc.nt", other.getLatestCommit("graphs/doc.nt").orElseThrow().sha()).orElseThrow());
    }

    @Test
    public void testAnInvalidBranchIsRefused()
    {
        assertThrows(IllegalArgumentException.class, () -> new LocalGitClient(repoDir, "bad..branch"));
    }
    @Test
    public void testTheBlobShaIsGitsShaOfTheContent()
    {
        // the versioning service skips a commit when the content's blob SHA is the one the last commit returned
        GitRepositoryClient.Commit commit = client.putFile("graphs/doc.nt", bytes("<a> <b> <c> .\n"), "PUT", AGENT);

        assertEquals(GraphVersioningService.blobSha(bytes("<a> <b> <c> .\n")), commit.blobSha());
    }

    @Test
    public void testAKnownShaOrAKnownAbsenceIsOnlyAHint()
    {
        GitRepositoryClient.Commit first = client.createFile("graphs/doc.nt", bytes("v1"), "PUT", AGENT);
        GitRepositoryClient.Commit second = client.putFile("graphs/doc.nt", bytes("v2"), "PATCH", AGENT, first.blobSha());
        // a stale SHA, and a file that is there after all, are written over all the same
        GitRepositoryClient.Commit third = client.putFile("graphs/doc.nt", bytes("v3"), "PATCH", AGENT, first.blobSha());
        GitRepositoryClient.Commit fourth = client.createFile("graphs/doc.nt", bytes("v4"), "PUT", AGENT);

        assertArrayEquals(bytes("v2"), client.getFileAtCommit("graphs/doc.nt", second.commitSha()).orElseThrow());
        assertArrayEquals(bytes("v3"), client.getFileAtCommit("graphs/doc.nt", third.commitSha()).orElseThrow());
        assertArrayEquals(bytes("v4"), client.getFileAtCommit("graphs/doc.nt", fourth.commitSha()).orElseThrow());
        assertEquals(4, client.listCommits("graphs/doc.nt").size());
    }

}
