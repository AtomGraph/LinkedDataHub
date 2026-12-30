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
package com.atomgraph.linkeddatahub.server.util;

import com.atomgraph.core.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.client.GitHubClient;
import com.atomgraph.linkeddatahub.model.ServiceContext;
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
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.vocabulary.DCTerms;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * Counts the requests versioning makes to the repository host: the service runs over the real repository client, and
 * the host is a server that keeps the files and commits it is sent and every request it receives.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GraphVersioningRequestsTest
{

    private static final String APP = "https://localhost:4443/";
    private static final URI BASE = URI.create(APP);
    private static final URI DOC = URI.create("https://localhost:4443/doc/");
    private static final String DOC_PATH = "graphs/doc.nt";
    private static final String AGENT = "https://localhost:4443/agent#this";
    private static final String CONTENTS = "/repos/acme/versions/contents/", COMMITS = "/repos/acme/versions/commits";
    private static final Instant COMMITTED = Instant.parse("2026-12-10T10:00:00Z");

    /** A commit of a file, as the host keeps it */
    private record FileCommit(String sha, String path, byte[] content, Instant datetime) { }

    private HttpServer server;
    private Client httpClient;
    private final List<String> received = new ArrayList<>(); // method and path of every request the host received
    private final Map<String, byte[]> files = new HashMap<>(); // the branch's files
    private final List<FileCommit> commits = new ArrayList<>(); // oldest first

    @BeforeEach
    public void setUp() throws IOException
    {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", this::handle);
        server.start();
        httpClient = ClientBuilder.newClient();
    }

    @AfterEach
    public void tearDown()
    {
        httpClient.close();
        server.stop(0);
    }

    private synchronized void handle(HttpExchange exchange) throws IOException
    {
        byte[] body;
        try (InputStream in = exchange.getRequestBody())
        {
            body = in.readAllBytes();
        }
        String path = exchange.getRequestURI().getPath();
        String query = exchange.getRequestURI().getQuery();
        received.add(exchange.getRequestMethod() + " " + path);

        if (path.startsWith(CONTENTS) && exchange.getRequestMethod().equals("PUT"))
        {
            String file = path.substring(CONTENTS.length());
            JsonObject json = Json.createReader(new ByteArrayInputStream(body)).readObject();
            // as the host does: a file that exists is written only with its blob SHA
            if (files.containsKey(file) && !json.containsKey("sha"))
            {
                respond(exchange, 422, "{\"message\": \"Invalid request. \\\"sha\\\" wasn't supplied.\"}");
                return;
            }
            if (files.containsKey(file) && !GraphVersioningService.blobSha(files.get(file)).equals(json.getString("sha")))
            {
                respond(exchange, 409, "{\"message\": \"the file does not match the supplied SHA\"}");
                return;
            }
            boolean creating = !files.containsKey(file);
            byte[] content = Base64.getDecoder().decode(json.getString("content"));
            FileCommit commit = new FileCommit(String.format("%040x", commits.size() + 1), file, content, COMMITTED.plusSeconds(commits.size()));
            files.put(file, content);
            commits.add(commit);
            respond(exchange, creating ? 201 : 200, Json.createObjectBuilder().
                add("commit", Json.createObjectBuilder().
                    add("sha", commit.sha()).
                    add("committer", Json.createObjectBuilder().add("date", commit.datetime().toString()))).
                add("content", Json.createObjectBuilder().add("sha", GraphVersioningService.blobSha(content))).
                build().toString());
            return;
        }

        if (path.startsWith(CONTENTS) && exchange.getRequestMethod().equals("GET"))
        {
            String file = path.substring(CONTENTS.length());
            if ("application/vnd.github.raw+json".equals(exchange.getRequestHeaders().getFirst("Accept")))
            {
                String ref = query.substring(query.indexOf("ref=") + 4);
                byte[] content = commits.stream().filter(commit -> commit.sha().equals(ref) && commit.path().equals(file)).
                    map(FileCommit::content).findFirst().orElse(null);
                if (content == null) respond(exchange, 404, "{\"message\": \"Not Found\"}");
                else
                {
                    exchange.sendResponseHeaders(200, content.length);
                    exchange.getResponseBody().write(content);
                    exchange.close();
                }
                return;
            }
            if (!files.containsKey(file)) respond(exchange, 404, "{\"message\": \"Not Found\"}");
            else respond(exchange, 200, Json.createObjectBuilder().add("sha", GraphVersioningService.blobSha(files.get(file))).build().toString());
            return;
        }

        if (path.equals(COMMITS)) // a file's history, most recent first
        {
            JsonArrayBuilder array = Json.createArrayBuilder();
            for (int i = commits.size() - 1; i >= 0; i--)
                if (query.contains("path=" + commits.get(i).path()))
                    array.add(Json.createObjectBuilder().
                        add("sha", commits.get(i).sha()).
                        add("commit", Json.createObjectBuilder().
                            add("author", Json.createObjectBuilder().add("date", commits.get(i).datetime().toString()).add("name", AGENT))));
            respond(exchange, 200, array.build().toString());
            return;
        }

        if (path.startsWith(COMMITS + "/"))
        {
            String sha = path.substring(COMMITS.length() + 1);
            FileCommit commit = commits.stream().filter(c -> c.sha().equals(sha)).findFirst().orElse(null);
            if (commit == null) respond(exchange, 404, "{\"message\": \"Not Found\"}");
            else respond(exchange, 200, Json.createObjectBuilder().
                add("commit", Json.createObjectBuilder().
                    add("committer", Json.createObjectBuilder().add("date", commit.datetime().toString()))).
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

    private synchronized int requests()
    {
        return received.size();
    }

    private synchronized long requests(String request)
    {
        return received.stream().filter(request::equals).count();
    }

    private synchronized List<String> requestsSince(int count)
    {
        return List.copyOf(received.subList(count, received.size()));
    }

    private synchronized byte[] file(String path)
    {
        return files.get(path);
    }

    private synchronized int commits()
    {
        return commits.size();
    }

    /** A service over the repository client, with nothing kept: as after the platform started. */
    private GraphVersioningService service()
    {
        GitHubClient client = new GitHubClient(httpClient, URI.create("http://127.0.0.1:" + server.getAddress().getPort()), "test-token", "acme", "versions", "main");
        return new GraphVersioningService(Map.of(APP, new GraphVersioningService.Repository(client, "graphs")));
    }

    /** A store that holds the given graph as the document's: reconciles read it when they run. */
    private static ServiceContext store(URI doc, Model model)
    {
        GraphStoreClient graphStore = mock(GraphStoreClient.class);
        when(graphStore.getModel(doc.toString())).thenReturn(model);
        ServiceContext context = mock(ServiceContext.class);
        when(context.getGraphStoreClient()).thenReturn(graphStore);
        return context;
    }

    private static Model graph(URI doc, String title)
    {
        Model model = ModelFactory.createDefaultModel();
        model.add(model.createResource(doc.toString()), DCTerms.title, title);
        return model;
    }

    private static void awaitSettled(GraphVersioningService service, URI doc) throws InterruptedException
    {
        for (int i = 0; i < 500 && service.isCommitPending(doc); i++) Thread.sleep(10);
        assertFalse(service.isCommitPending(doc), "the commit ended");
    }

    /**
     * A version does not change, so the host is asked for it once: its file and its commit's date. Read again, however
     * often, it is no request.
     */
    @Test
    public void testAVersionReadAgainMakesNoRequest() throws Exception
    {
        Model model = graph(DOC, "Doc");
        GraphVersioningService writer = service();
        writer.commitAsync(store(DOC, model), APP, BASE, DOC, AGENT, "PUT");
        awaitSettled(writer, DOC);
        String sha = writer.getLatestMemento(APP, BASE, DOC).orElseThrow().sha();

        GraphVersioningService service = service(); // knows nothing of the commit
        assertTrue(service.getKnownVersionDatetime(APP, DOC, sha).isEmpty(), "not read yet");
        int before = requests();
        GraphVersioningService.Version first = service.getVersion(APP, BASE, DOC, sha).orElseThrow();
        assertEquals(List.of("GET " + CONTENTS + DOC_PATH, "GET " + COMMITS + "/" + sha), requestsSince(before), "the file and the commit's date");
        assertTrue(first.model().isIsomorphicWith(model));
        assertEquals(COMMITTED, first.datetime());

        before = requests();
        for (int i = 0; i < 10; i++)
        {
            GraphVersioningService.Version again = service.getVersion(APP, BASE, DOC, sha).orElseThrow();
            assertTrue(again.model().isIsomorphicWith(model));
            assertEquals(COMMITTED, again.datetime());
            assertEquals(GraphVersioningService.IMMUTABLE_MAX_AGE, again.getCacheControl().getMaxAge());
        }
        assertEquals(COMMITTED, service.getKnownVersionDatetime(APP, DOC, sha).orElseThrow(), "what a conditional request is answered with");
        assertEquals(List.of(), requestsSince(before), "ten reads, no request");

        assertTrue(service.getKnownVersionDatetime(APP, URI.create("https://localhost:4443/other/"), sha).isEmpty(), "known of the document read only");
        assertTrue(service.getKnownVersionDatetime("https://localhost:4443/unversioned/", DOC, sha).isEmpty());
    }

    /**
     * The version a commit of this service made is known from the commit: reading it is no request at all.
     */
    @Test
    public void testAVersionThisServiceCommittedIsReadWithoutARequest() throws Exception
    {
        Model model = graph(DOC, "Doc");
        GraphVersioningService service = service();
        service.commitAsync(store(DOC, model), APP, BASE, DOC, AGENT, "PUT");
        awaitSettled(service, DOC);
        String sha = service.getLatestMemento(APP, BASE, DOC).orElseThrow().sha();

        int before = requests();
        GraphVersioningService.Version version = service.getVersion(APP, BASE, DOC, sha).orElseThrow();
        assertTrue(version.model().isIsomorphicWith(model));
        assertEquals(COMMITTED, version.datetime());
        assertEquals(COMMITTED, service.getKnownVersionDatetime(APP, DOC, sha).orElseThrow());
        assertEquals(List.of(), requestsSince(before));
    }

    /**
     * Only a full commit SHA names one state forever: a version asked for by an abbreviated one is read each time, and
     * so is one that is not there.
     */
    @Test
    public void testAnAbbreviatedOrUnknownVersionIsNotKept() throws Exception
    {
        GraphVersioningService writer = service();
        writer.commitAsync(store(DOC, graph(DOC, "Doc")), APP, BASE, DOC, AGENT, "PUT");
        awaitSettled(writer, DOC);

        GraphVersioningService service = service();
        int before = requests();
        assertTrue(service.getVersion(APP, BASE, DOC, "0000000").isEmpty());
        assertTrue(service.getVersion(APP, BASE, DOC, "0000000").isEmpty());
        assertEquals(2, requestsSince(before).size(), "asked each time");
        assertTrue(service.getKnownVersionDatetime(APP, DOC, "0000000").isEmpty());

        String missing = "f".repeat(40);
        before = requests();
        assertTrue(service.getVersion(APP, BASE, DOC, missing).isEmpty());
        assertTrue(service.getVersion(APP, BASE, DOC, missing).isEmpty());
        assertEquals(2, requestsSince(before).size(), "a version that is not there is not kept as absent");
        assertTrue(service.getKnownVersionDatetime(APP, DOC, missing).isEmpty());
    }

    /**
     * The file of a document a write created is not in the repository, so its commit is one request: the host is not
     * asked for a blob SHA first.
     */
    @Test
    public void testACreatedDocumentIsCommittedWithOneRequest() throws Exception
    {
        GraphVersioningService service = service();

        service.commitAsync(store(DOC, graph(DOC, "Doc")), APP, BASE, DOC, AGENT, "PUT", true);
        awaitSettled(service, DOC);

        assertEquals(List.of("PUT " + CONTENTS + DOC_PATH), requestsSince(0), "the write alone, no probe");
        assertFalse(service.isCommitFailed(DOC));
        assertEquals(String.format("%040x", 1), service.getLatestMemento(APP, BASE, DOC).orElseThrow().sha());

        // a document not said to be created is probed for, as before
        URI other = URI.create("https://localhost:4443/other/");
        int before = requests();
        service.commitAsync(store(other, graph(other, "Other")), APP, BASE, other, AGENT, "PUT");
        awaitSettled(service, other);
        assertEquals(List.of("GET " + CONTENTS + "graphs/other.nt", "PUT " + CONTENTS + "graphs/other.nt"), requestsSince(before));
    }

    /**
     * Should the repository hold a file for a document that was created after all, the host refuses the write, and it
     * is sent again with the SHA read from the host: the commit is made.
     */
    @Test
    public void testACreatedDocumentWhoseFileIsThereIsCommittedAfterARefusal() throws Exception
    {
        GraphVersioningService earlier = service();
        earlier.commitAsync(store(DOC, graph(DOC, "Left behind")), APP, BASE, DOC, AGENT, "PUT");
        awaitSettled(earlier, DOC);

        GraphVersioningService service = service();
        Model model = graph(DOC, "Created again");
        int before = requests();
        service.commitAsync(store(DOC, model), APP, BASE, DOC, AGENT, "PUT", true);
        awaitSettled(service, DOC);

        assertEquals(List.of("PUT " + CONTENTS + DOC_PATH, "GET " + CONTENTS + DOC_PATH, "PUT " + CONTENTS + DOC_PATH), requestsSince(before),
            "the refused write, the SHA, the write");
        assertFalse(service.isCommitFailed(DOC));
        assertArrayEquals(GraphVersioningService.toSortedNTriples(model), file(DOC_PATH));
    }

    /**
     * Writes of one document made while its branch is busy queue a commit each, and each would commit the graph as it is
     * when it runs: the state after the last write, several times over. Only the last of them makes a commit, and what it
     * commits is the last state.
     */
    @Test
    public void testABurstOfWritesMakesOneCommitOfTheLastState() throws Exception
    {
        GraphVersioningService service = service();
        // a commit of another document holds the branch's chain until released
        URI other = URI.create("https://localhost:4443/other/");
        CountDownLatch started = new CountDownLatch(1), release = new CountDownLatch(1);
        GraphStoreClient busyStore = mock(GraphStoreClient.class);
        when(busyStore.getModel(other.toString())).thenAnswer(invocation ->
        {
            started.countDown();
            release.await();
            return graph(other, "Other");
        });
        ServiceContext busy = mock(ServiceContext.class);
        when(busy.getGraphStoreClient()).thenReturn(busyStore);
        service.commitAsync(busy, APP, BASE, other, AGENT, "PUT", true);
        assertTrue(started.await(5, TimeUnit.SECONDS));

        Model model = graph(DOC, "Progress 0");
        ServiceContext store = store(DOC, model);
        AtomicInteger told = new AtomicInteger();
        service.setCommitEndedListener(graph -> { if (graph.equals(DOC)) told.incrementAndGet(); });
        int writes = 5;
        for (int i = 1; i <= writes; i++)
        {
            model.removeAll().add(model.createResource(DOC.toString()), DCTerms.title, "Progress " + i);
            service.commitAsync(store, APP, BASE, DOC, AGENT, "PATCH", i == 1);
        }
        assertEquals(writes + 1, service.getCommitBacklog(APP), "each write queued a commit");
        assertTrue(service.isCommitPending(DOC));
        assertTrue(service.getLatestMemento(APP, BASE, DOC).isEmpty(), "no latest version while a commit is on its way");

        release.countDown();
        awaitSettled(service, DOC);
        awaitSettled(service, other);

        assertEquals(1, requests("PUT " + CONTENTS + DOC_PATH), "five writes, one commit");
        assertEquals(0, requests("GET " + CONTENTS + DOC_PATH), "and no probe: the document was created by the first of them");
        assertEquals(2, commits(), "the other document's and this one's");
        assertArrayEquals(GraphVersioningService.toSortedNTriples(graph(DOC, "Progress " + writes)), file(DOC_PATH), "the last state is committed");
        assertFalse(service.isCommitFailed(DOC));
        assertEquals(0, service.getCommitBacklog(APP));
        assertEquals(1, told.get(), "told once, when the document stopped being pending");
        String sha = service.getLatestMemento(APP, BASE, DOC).orElseThrow().sha();
        assertTrue(service.getVersion(APP, BASE, DOC, sha).orElseThrow().model().isIsomorphicWith(graph(DOC, "Progress " + writes)));
    }

    /**
     * A commit that failed stays reported while the commits queued after it leave their work to a later one, and is
     * cleared by the one that commits.
     */
    @Test
    public void testASupersededCommitLeavesAFailureReported() throws Exception
    {
        GitHubClient client = mock(GitHubClient.class);
        CountDownLatch started = new CountDownLatch(1), release = new CountDownLatch(1);
        when(client.getOwner()).thenReturn("acme");
        when(client.getRepo()).thenReturn("versions");
        when(client.getBranch()).thenReturn("main");
        when(client.putFile(org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.any(byte[].class), org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.any())).
            thenAnswer(invocation ->
            {
                started.countDown();
                release.await();
                throw new IllegalStateException("repository unreachable");
            }).
            thenReturn(new GitHubClient.Commit("a".repeat(40), "blob", COMMITTED));
        GraphVersioningService service = new GraphVersioningService(Map.of(APP, new GraphVersioningService.Repository(client, "graphs")));
        ServiceContext store = store(DOC, graph(DOC, "Doc"));

        service.commitAsync(store, APP, BASE, DOC, AGENT, "PUT"); // fails
        assertTrue(started.await(5, TimeUnit.SECONDS));
        service.commitAsync(store, APP, BASE, DOC, AGENT, "PATCH"); // superseded
        service.commitAsync(store, APP, BASE, DOC, AGENT, "PATCH"); // commits
        // the last one waits until the superseded one has ended, with the failure still reported
        CountDownLatch superseded = new CountDownLatch(1), proceed = new CountDownLatch(1);
        when(store.getGraphStoreClient().getModel(DOC.toString())).thenAnswer(invocation ->
        {
            superseded.countDown();
            proceed.await();
            return graph(DOC, "Doc");
        });
        release.countDown();
        assertTrue(superseded.await(5, TimeUnit.SECONDS));
        assertTrue(service.isCommitFailed(DOC), "still failed after the commit that left its work to the next");
        assertTrue(service.isCommitPending(DOC));
        proceed.countDown();
        awaitSettled(service, DOC);

        org.mockito.Mockito.verify(client, org.mockito.Mockito.times(2)).putFile(org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.any(byte[].class), org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.anyString(), org.mockito.ArgumentMatchers.any());
        assertFalse(service.isCommitFailed(DOC), "the last commit succeeded");
        assertEquals("a".repeat(40), service.getLatestMemento(APP, BASE, DOC).orElseThrow().sha());
    }

    /**
     * A write that leaves the graph as it was (a <code>PATCH</code> whose pattern matches nothing, which stamps no new
     * modification date) has nothing to commit: the file already holds the graph, which the blob SHA of the graph's last
     * commit says. No request is made, and the latest version stays the commit that wrote it.
     */
    @Test
    public void testAWriteThatChangesNothingMakesNoCommit() throws Exception
    {
        GraphVersioningService service = service();
        Model model = graph(DOC, "Doc");
        ServiceContext store = store(DOC, model);
        service.commitAsync(store, APP, BASE, DOC, AGENT, "PUT", true);
        awaitSettled(service, DOC);
        String sha = service.getLatestMemento(APP, BASE, DOC).orElseThrow().sha();
        AtomicInteger told = new AtomicInteger();
        service.setCommitEndedListener(graph -> told.incrementAndGet());

        int before = requests();
        service.commitAsync(store, APP, BASE, DOC, AGENT, "PATCH");
        awaitSettled(service, DOC);

        assertEquals(List.of(), requestsSince(before), "nothing to commit, nothing asked");
        assertEquals(1, commits());
        assertFalse(service.isCommitFailed(DOC));
        assertEquals(sha, service.getLatestMemento(APP, BASE, DOC).orElseThrow().sha(), "the latest version is the commit that holds the graph");
        assertEquals(sha, service.getMemento(APP, BASE, DOC, null).orElseThrow().sha(), "and the TimeGate's choice");
        for (int i = 0; i < 500 && told.get() == 0; i++) Thread.sleep(10);
        assertEquals(1, told.get(), "responses made while it was pending carry no link to the version, so they are purged");

        // a write that changes the graph is committed, with the blob SHA kept: one request
        model.add(model.createResource(DOC.toString()), DCTerms.description, "Changed");
        before = requests();
        service.commitAsync(store, APP, BASE, DOC, AGENT, "PATCH");
        awaitSettled(service, DOC);
        assertEquals(List.of("PUT " + CONTENTS + DOC_PATH), requestsSince(before));
        assertEquals(2, commits());
        assertArrayEquals(GraphVersioningService.toSortedNTriples(model), file(DOC_PATH));
    }

    /** The blob SHA is git's: <code>git hash-object</code> of the same bytes. */
    @Test
    public void testBlobShaIsGits()
    {
        assertEquals("e69de29bb2d1d6434b8b29ae775ad8c2e48c5391", GraphVersioningService.blobSha(new byte[0]));
        assertEquals("ce013625030ba8dba906f756967f9e9ca394464a", GraphVersioningService.blobSha("hello\n".getBytes(StandardCharsets.UTF_8)));
    }

    /** The contents kept are bounded by their total size, the least recently used going first, and one too large is not kept. */
    @Test
    public void testKeptContentsAreBoundedBySize()
    {
        GraphVersioningService.BoundedBytes<String> contents = new GraphVersioningService.BoundedBytes<>(10, 6);

        contents.put("a", new byte[4]);
        contents.put("b", new byte[4]);
        assertEquals(8, contents.size());
        contents.get("a"); // b is now the least recently used
        contents.put("c", new byte[4]);
        assertEquals(8, contents.size());
        assertNull(contents.get("b"), "evicted to make room");
        assertEquals(4, contents.get("a").length);
        assertEquals(4, contents.get("c").length);

        contents.put("large", new byte[7]);
        assertNull(contents.get("large"), "larger than an entry may be");
        assertEquals(8, contents.size());

        contents.put("a", new byte[2]);
        assertEquals(6, contents.size(), "a replaced entry counts once");
    }

}
