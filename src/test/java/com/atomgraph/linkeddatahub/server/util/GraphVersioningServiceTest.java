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

import com.atomgraph.linkeddatahub.client.GitRepositoryClient;
import com.atomgraph.linkeddatahub.vocabulary.PROV;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.List;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFParser;
import org.apache.jena.vocabulary.DCTerms;
import org.apache.jena.vocabulary.RDF;
import org.apache.jena.vocabulary.RDFS;
import jakarta.ws.rs.core.CacheControl;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import com.atomgraph.core.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.model.ServiceContext;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Tests the pure graph-to-file mapping and serialization methods.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GraphVersioningServiceTest
{

    private static final URI BASE = URI.create("https://localhost:4443/");

    @Test
    public void testContainerPath()
    {
        assertEquals("graphs/data/products.nt", GraphVersioningService.path("graphs", BASE, URI.create("https://localhost:4443/data/products/")));
    }

    @Test
    public void testNestedPath()
    {
        assertEquals("graphs/data/products/one.nt", GraphVersioningService.path("graphs", BASE, URI.create("https://localhost:4443/data/products/one/")));
    }

    @Test
    public void testBasePath()
    {
        assertEquals("graphs/root.nt", GraphVersioningService.path("graphs", BASE, BASE));
    }

    @Test
    public void testSortedNTriplesIsDeterministic()
    {
        Model first = ModelFactory.createDefaultModel();
        first.add(first.createResource("https://localhost:4443/doc/"), RDF.type, first.createResource("https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item"));
        first.add(first.createResource("https://localhost:4443/doc/"), DCTerms.title, "Document");
        first.add(first.createResource("https://localhost:4443/doc/"), RDFS.seeAlso, first.createResource("https://localhost:4443/other/"));

        // same statements, inserted in a different order
        Model second = ModelFactory.createDefaultModel();
        second.add(second.createResource("https://localhost:4443/doc/"), RDFS.seeAlso, second.createResource("https://localhost:4443/other/"));
        second.add(second.createResource("https://localhost:4443/doc/"), DCTerms.title, "Document");
        second.add(second.createResource("https://localhost:4443/doc/"), RDF.type, second.createResource("https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item"));

        assertArrayEquals(GraphVersioningService.toSortedNTriples(first), GraphVersioningService.toSortedNTriples(second));
    }

    @Test
    public void testSortedNTriplesLinesAreSorted()
    {
        Model model = ModelFactory.createDefaultModel();
        model.add(model.createResource("https://localhost:4443/z/"), DCTerms.title, "Z");
        model.add(model.createResource("https://localhost:4443/a/"), DCTerms.title, "A");

        String[] lines = new String(GraphVersioningService.toSortedNTriples(model), StandardCharsets.UTF_8).split("\n");
        assertEquals(2, lines.length);
        assertTrue(lines[0].compareTo(lines[1]) < 0);
    }

    @Test
    public void testTimeMap()
    {
        URI graphURI = URI.create("https://localhost:4443/doc/");
        Model model = GraphVersioningService.toTimeMap(graphURI, List.of(
            new GitRepositoryClient.CommitInfo("sha-2", Instant.parse("2026-08-17T11:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-1", Instant.parse("2026-08-17T10:00:00Z"), "Not A URI")));

        Resource timeMap = model.createResource("https://localhost:4443/doc/?timemap");
        Resource memento = model.createResource("https://localhost:4443/doc/?version=sha-2");
        Resource earlier = model.createResource("https://localhost:4443/doc/?version=sha-1");
        assertTrue(model.contains(timeMap, RDF.type, PROV.Collection));
        assertTrue(model.contains(timeMap, PROV.hadMember, memento));
        assertTrue(model.contains(memento, RDF.type, PROV.Entity));
        assertTrue(model.contains(memento, PROV.specializationOf, model.createResource(graphURI.toString())));
        assertEquals("2026-08-17T11:00:00Z", memento.getProperty(PROV.generatedAtTime).getString());
        assertEquals("https://localhost/agent#this", memento.getPropertyResourceValue(DCTerms.creator).getURI());
        // the non-URI author name must not become a creator resource
        assertTrue(earlier.getPropertyResourceValue(DCTerms.creator) == null);
    }

    @Test
    public void testTimeMapWithoutCommitsIsEmpty()
    {
        Model model = GraphVersioningService.toTimeMap(URI.create("https://localhost:4443/doc/"), List.of());

        Resource timeMap = model.createResource("https://localhost:4443/doc/?timemap");
        assertTrue(model.contains(timeMap, RDF.type, PROV.Collection));
        assertTrue(timeMap.getPropertyResourceValue(PROV.hadMember) == null);
    }

    @Test
    public void testTimeMapRevisionChain()
    {
        URI graphURI = URI.create("https://localhost:4443/doc/");
        Model model = GraphVersioningService.toTimeMap(graphURI, List.of(
            new GitRepositoryClient.CommitInfo("sha-3", Instant.parse("2026-08-17T12:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-2", Instant.parse("2026-08-17T11:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-1", Instant.parse("2026-08-17T10:00:00Z"), "https://localhost/agent#this")));

        Resource latest = model.createResource("https://localhost:4443/doc/?version=sha-3");
        Resource middle = model.createResource("https://localhost:4443/doc/?version=sha-2");
        Resource earliest = model.createResource("https://localhost:4443/doc/?version=sha-1");
        // each memento is a revision of the next-older one; the earliest has no predecessor
        assertTrue(model.contains(latest, PROV.wasRevisionOf, middle));
        assertTrue(model.contains(middle, PROV.wasRevisionOf, earliest));
        assertTrue(earliest.getPropertyResourceValue(PROV.wasRevisionOf) == null);
    }

    @Test
    public void testSelectMementoClosestToRequestedDatetime()
    {
        // most recent first, as the commits API returns them
        List<GitRepositoryClient.CommitInfo> commits = List.of(
            new GitRepositoryClient.CommitInfo("sha-3", Instant.parse("2026-08-17T12:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-2", Instant.parse("2026-08-17T11:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-1", Instant.parse("2026-08-17T10:00:00Z"), "https://localhost/agent#this"));

        // closest in either direction, not merely the closest preceding
        assertEquals("sha-2", GraphVersioningService.selectMemento(commits, Instant.parse("2026-08-17T11:10:00Z")).get().sha());
        assertEquals("sha-3", GraphVersioningService.selectMemento(commits, Instant.parse("2026-08-17T11:50:00Z")).get().sha());
        // outside the covered interval the nearest end wins
        assertEquals("sha-1", GraphVersioningService.selectMemento(commits, Instant.parse("2020-01-01T00:00:00Z")).get().sha());
        assertEquals("sha-3", GraphVersioningService.selectMemento(commits, Instant.parse("2030-01-01T00:00:00Z")).get().sha());
    }

    @Test
    public void testSelectMementoResolvesTiesTowardsTheMoreRecent()
    {
        List<GitRepositoryClient.CommitInfo> commits = List.of(
            new GitRepositoryClient.CommitInfo("sha-2", Instant.parse("2026-08-17T12:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-1", Instant.parse("2026-08-17T10:00:00Z"), "https://localhost/agent#this"));

        assertEquals("sha-2", GraphVersioningService.selectMemento(commits, Instant.parse("2026-08-17T11:00:00Z")).get().sha());
    }

    /**
     * The TimeGate's choice agrees with the Lean model's (<code>formal/http</code>, <code>selectMemento</code>) on the
     * cases <code>ldh-http --select-cases</code> generates: <code>memento-cases.tsv</code>, one line per case, the commit
     * times in seconds most recent first, the datetime or <code>-</code>, and the index of the commit selected or
     * <code>-</code>. The <code>Formal</code> workflow regenerates the file from the model and fails on a difference.
     */
    @Test
    public void testSelectMementoAgreesWithTheModel() throws java.io.IOException
    {
        try (java.io.InputStream is = getClass().getResourceAsStream("memento-cases.tsv"))
        {
            List<String> lines = new String(is.readAllBytes(), StandardCharsets.UTF_8).lines().filter(line -> !line.isBlank()).toList();
            assertEquals(500, lines.size());

            for (String line : lines)
            {
                String[] fields = line.split("\t", -1);
                List<GitRepositoryClient.CommitInfo> commits = new java.util.ArrayList<>();
                if (!fields[0].isEmpty())
                {
                    String[] times = fields[0].split(",");
                    for (int i = 0; i < times.length; i++)
                        commits.add(new GitRepositoryClient.CommitInfo(String.valueOf(i), Instant.ofEpochSecond(Long.parseLong(times[i])), "https://localhost/agent#this"));
                }
                Instant datetime = fields[1].equals("-") ? null : Instant.ofEpochSecond(Long.parseLong(fields[1]));

                Optional<GitRepositoryClient.CommitInfo> selected = GraphVersioningService.selectMemento(commits, datetime);
                assertEquals(fields[2], selected.map(GitRepositoryClient.CommitInfo::sha).orElse("-"), line);
            }
        }
    }

    @Test
    public void testSelectMementoWithoutDatetimeIsMostRecent()
    {
        List<GitRepositoryClient.CommitInfo> commits = List.of(
            new GitRepositoryClient.CommitInfo("sha-2", Instant.parse("2026-08-17T12:00:00Z"), "https://localhost/agent#this"),
            new GitRepositoryClient.CommitInfo("sha-1", Instant.parse("2026-08-17T10:00:00Z"), "https://localhost/agent#this"));

        assertEquals("sha-2", GraphVersioningService.selectMemento(commits, null).get().sha());
        assertTrue(GraphVersioningService.selectMemento(List.of(), null).isEmpty());
    }

    @Test
    public void testSortedNTriplesRoundTrips()
    {
        Model model = ModelFactory.createDefaultModel();
        model.add(model.createResource("https://localhost:4443/doc/"), DCTerms.title, ResourceFactory.createLangLiteral("multi\nline", "en"));

        Model parsed = ModelFactory.createDefaultModel();
        RDFParser.source(new java.io.ByteArrayInputStream(GraphVersioningService.toSortedNTriples(model))).lang(Lang.NTRIPLES).parse(parsed);

        assertTrue(model.isIsomorphicWith(parsed));
    }

    /**
     * A version whose commit date could not be fetched is served without Memento-Datetime, so it must not be cached
     * as immutable for a year.
     */
    @Test
    public void testVersionWithoutCommitDateIsNotImmutable()
    {
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.getFileAtCommit("graphs/doc.nt", "abc123")).thenReturn(Optional.of("<https://localhost:4443/doc/> <http://purl.org/dc/terms/title> \"Doc\" .\n".getBytes(StandardCharsets.UTF_8)));
        when(client.getCommitDate("abc123")).thenReturn(Optional.empty());

        GraphVersioningService service = new GraphVersioningService(Map.of("https://localhost:4443/", new GraphVersioningService.Repository(client, "graphs")));
        GraphVersioningService.Version version = service.getVersion("https://localhost:4443/", BASE, URI.create("https://localhost:4443/doc/"), "abc123").orElseThrow();

        assertNull(version.datetime());
        CacheControl cacheControl = version.getCacheControl();
        assertFalse(cacheControl.getCacheExtension().containsKey("immutable"));
        assertEquals(GraphVersioningService.UNDATED_MAX_AGE, cacheControl.getMaxAge());
    }

    @Test
    public void testVersionWithCommitDateIsImmutable()
    {
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.getFileAtCommit("graphs/doc.nt", "abc123")).thenReturn(Optional.of(new byte[0]));
        when(client.getCommitDate("abc123")).thenReturn(Optional.of(Instant.parse("2026-08-17T12:00:00Z")));

        GraphVersioningService service = new GraphVersioningService(Map.of("https://localhost:4443/", new GraphVersioningService.Repository(client, "graphs")));
        GraphVersioningService.Version version = service.getVersion("https://localhost:4443/", BASE, URI.create("https://localhost:4443/doc/"), "abc123").orElseThrow();

        CacheControl cacheControl = version.getCacheControl();
        assertTrue(cacheControl.getCacheExtension().containsKey("immutable"));
        assertEquals(GraphVersioningService.IMMUTABLE_MAX_AGE, cacheControl.getMaxAge());
    }

    /**
     * A commit runs after the write's response, so the history lags the store: the service says so while a commit of
     * the graph is queued or running, and stops saying so when it has ended.
     */
    @Test
    public void testACommitIsPendingUntilItEnds() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        CountDownLatch started = new CountDownLatch(1), release = new CountDownLatch(1);
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).thenAnswer(invocation ->
        {
            started.countDown();
            release.await();
            return new GitRepositoryClient.Commit("abc123", "def456");
        });
        GraphVersioningService service = new GraphVersioningService(Map.of("https://localhost:4443/", new GraphVersioningService.Repository(client, "graphs")));

        service.commitAsync(serviceContext(doc), "https://localhost:4443/", BASE, doc, "https://localhost:4443/agent#this", "PUT");
        assertTrue(service.isCommitPending(doc), "pending as soon as the write has scheduled it");
        assertTrue(started.await(5, TimeUnit.SECONDS));
        assertTrue(service.isCommitPending(doc), "pending while it runs");
        assertFalse(service.isCommitPending(URI.create("https://localhost:4443/other/")), "only the graph written");

        assertEquals(1, service.getCommitBacklog("https://localhost:4443/"), "one commit on the branch");
        URI other = URI.create("https://localhost:4443/other/");
        service.commitAsync(serviceContext(other), "https://localhost:4443/", BASE, other, "https://localhost:4443/agent#this", "PUT");
        assertEquals(2, service.getCommitBacklog("https://localhost:4443/"), "the second waits behind the first on the same branch");
        assertEquals(0, service.getCommitBacklog("https://localhost:4443/unversioned/"));

        release.countDown();
        awaitSettled(service, doc);
        awaitSettled(service, other);
        assertFalse(service.isCommitFailed(doc));
        assertEquals(0, service.getCommitBacklog("https://localhost:4443/"), "none once both have ended");
    }

    /**
     * A failed commit leaves the history behind the store until a later write commits the graph: the service says so,
     * and stops once a later commit of the graph succeeds.
     */
    @Test
    public void testAFailedCommitIsReportedUntilALaterOneSucceeds() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).
            thenThrow(new IllegalStateException("repository unreachable")).
            thenReturn(new GitRepositoryClient.Commit("abc123", "def456"));
        GraphVersioningService service = new GraphVersioningService(Map.of("https://localhost:4443/", new GraphVersioningService.Repository(client, "graphs")));

        service.commitAsync(serviceContext(doc), "https://localhost:4443/", BASE, doc, "https://localhost:4443/agent#this", "PUT");
        awaitSettled(service, doc);
        assertTrue(service.isCommitFailed(doc), "the failure is kept once the commit has ended");

        service.commitAsync(serviceContext(doc), "https://localhost:4443/", BASE, doc, "https://localhost:4443/agent#this", "PATCH");
        awaitSettled(service, doc);
        assertFalse(service.isCommitFailed(doc), "a later commit that succeeds clears it");
    }

    /**
     * The listener is told of each commit that ends, successful or failed, once it is no longer pending: the application
     * purges the document's cached responses then, as they were made without the link to the commit.
     */
    @Test
    public void testTheListenerIsToldWhenACommitEnds() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).
            thenReturn(new GitRepositoryClient.Commit("abc123", "def456")).
            thenThrow(new IllegalStateException("repository unreachable"));
        GraphVersioningService service = new GraphVersioningService(Map.of("https://localhost:4443/", new GraphVersioningService.Repository(client, "graphs")));
        java.util.concurrent.BlockingQueue<Boolean> pendingWhenTold = new java.util.concurrent.LinkedBlockingQueue<>();
        service.setCommitEndedListener(graph ->
        {
            assertEquals(doc, graph);
            pendingWhenTold.add(service.isCommitPending(graph));
        });

        service.commitAsync(serviceContext(doc), "https://localhost:4443/", BASE, doc, "https://localhost:4443/agent#this", "PUT");
        assertEquals(Boolean.FALSE, pendingWhenTold.poll(5, TimeUnit.SECONDS), "told of a successful commit, after it stopped being pending");

        service.commitAsync(serviceContext(doc), "https://localhost:4443/", BASE, doc, "https://localhost:4443/agent#this", "PATCH");
        assertEquals(Boolean.FALSE, pendingWhenTold.poll(5, TimeUnit.SECONDS), "told of a failed one too");
    }

    /**
     * An application without a versioning repository schedules nothing, so nothing about its graphs is ever pending or
     * failed: its TimeGate keeps answering as before.
     */
    @Test
    public void testAnUnversionedApplicationHasNoCommitState()
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GraphVersioningService service = new GraphVersioningService(Map.of());

        service.commitAsync(serviceContext(doc), "https://localhost:4443/", BASE, doc, "https://localhost:4443/agent#this", "PUT");
        assertFalse(service.isCommitPending(doc));
        assertFalse(service.isCommitFailed(doc));
    }

    private static final String APP = "https://localhost:4443/";
    private static final Instant T1 = Instant.parse("2026-12-10T10:00:00Z"), T2 = Instant.parse("2026-12-10T11:00:00Z");

    private static GraphVersioningService service(GitRepositoryClient client)
    {
        return new GraphVersioningService(Map.of(APP, new GraphVersioningService.Repository(client, "graphs")));
    }

    /**
     * The latest Memento of a graph is linked from every read of it: the host is asked once, and again only after a
     * commit of the graph has ended - and then not at all, as the commit made says which it is.
     */
    @Test
    public void testLatestMementoIsReadOnceAndReplacedByTheCommitMade() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        URI other = URI.create("https://localhost:4443/other/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.getLatestCommit("graphs/doc.nt")).thenReturn(Optional.of(new GitRepositoryClient.CommitInfo("sha-1", T1, "agent")));
        when(client.getLatestCommit("graphs/other.nt")).thenReturn(Optional.of(new GitRepositoryClient.CommitInfo("sha-0", T1, "agent")));
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).thenReturn(new GitRepositoryClient.Commit("sha-2", "blob", T2));
        GraphVersioningService service = service(client);

        assertEquals("sha-1", service.getLatestMemento(APP, BASE, doc).orElseThrow().sha());
        assertEquals("sha-1", service.getLatestMemento(APP, BASE, doc).orElseThrow().sha());
        assertEquals("sha-0", service.getLatestMemento(APP, BASE, other).orElseThrow().sha());
        verify(client, times(1)).getLatestCommit("graphs/doc.nt");

        service.commitAsync(serviceContext(doc), APP, BASE, doc, "https://localhost:4443/agent#this", "PUT");
        awaitSettled(service, doc);

        GitRepositoryClient.CommitInfo latest = service.getLatestMemento(APP, BASE, doc).orElseThrow();
        assertEquals("sha-2", latest.sha(), "the commit made, whether or not the host lists it yet");
        assertEquals(T2, latest.datetime(), "with its committer datetime, the Memento's Memento-Datetime");
        verify(client, times(1)).getLatestCommit("graphs/doc.nt"); // not asked again
        service.getLatestMemento(APP, BASE, other);
        verify(client, times(1)).getLatestCommit("graphs/other.nt"); // only the graph committed changed
    }

    /**
     * A graph without commits has no latest Memento, and that is kept too: a document never written since versioning
     * began is not a call to the host on every read.
     */
    @Test
    public void testGraphWithoutCommitsIsReadOnce()
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.getLatestCommit("graphs/doc.nt")).thenReturn(Optional.empty());
        GraphVersioningService service = service(client);

        assertTrue(service.getLatestMemento(APP, BASE, doc).isEmpty());
        assertTrue(service.getLatestMemento(APP, BASE, doc).isEmpty());
        verify(client, times(1)).getLatestCommit("graphs/doc.nt");
    }

    /**
     * A failed read of the host is not taken for a graph without commits: it is not kept, and the next read asks again.
     */
    @Test
    public void testFailedReadIsNotKept()
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.getLatestCommit("graphs/doc.nt")).
            thenThrow(new IllegalStateException("host unreachable")).
            thenReturn(Optional.of(new GitRepositoryClient.CommitInfo("sha-1", T1, "agent")));
        GraphVersioningService service = service(client);

        assertThrows(IllegalStateException.class, () -> service.getLatestMemento(APP, BASE, doc));
        assertEquals("sha-1", service.getLatestMemento(APP, BASE, doc).orElseThrow().sha());
    }

    /**
     * While a commit of a graph is on its way, or after it failed, no Memento holds the graph's current state, so none
     * is the latest, though the host has one.
     */
    @Test
    public void testNoLatestMementoWhileACommitIsPendingOrFailed() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        CountDownLatch release = new CountDownLatch(1);
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.getLatestCommit("graphs/doc.nt")).thenReturn(Optional.of(new GitRepositoryClient.CommitInfo("sha-1", T1, "agent")));
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).thenAnswer(invocation ->
        {
            release.await();
            throw new IllegalStateException("repository unreachable");
        });
        GraphVersioningService service = service(client);

        service.commitAsync(serviceContext(doc), APP, BASE, doc, "https://localhost:4443/agent#this", "PUT");
        assertTrue(service.getLatestMemento(APP, BASE, doc).isEmpty(), "pending");

        release.countDown();
        awaitSettled(service, doc);
        assertTrue(service.isCommitFailed(doc));
        assertTrue(service.getLatestMemento(APP, BASE, doc).isEmpty(), "failed");
    }

    /**
     * The TimeGate asked for the most recent Memento (no Accept-Datetime) selects the commit made, not the head of a
     * listing that does not show it yet.
     */
    @Test
    public void testTimeGateWithoutDatetimeSelectsTheCommitMade() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.listCommits("graphs/doc.nt")).thenReturn(List.of(new GitRepositoryClient.CommitInfo("sha-1", T1, "agent"))); // lagging
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).thenReturn(new GitRepositoryClient.Commit("sha-2", "blob", T2));
        GraphVersioningService service = service(client);

        service.commitAsync(serviceContext(doc), APP, BASE, doc, "https://localhost:4443/agent#this", "PUT");
        awaitSettled(service, doc);

        assertEquals("sha-2", service.getMemento(APP, BASE, doc, null).orElseThrow().sha());
        assertEquals("sha-1", service.getMemento(APP, BASE, doc, T1).orElseThrow().sha(), "a datetime is still selected from the listing");
    }

    /**
     * The history the Memento before another is read from is kept until a commit of the graph ends, unless it does not
     * list the commit made yet.
     */
    @Test
    public void testHistoryIsKeptOnlyOnceItListsTheCommitMade() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        List<GitRepositoryClient.CommitInfo> lagging = List.of(new GitRepositoryClient.CommitInfo("sha-1", T1, "agent"));
        List<GitRepositoryClient.CommitInfo> caughtUp = List.of(new GitRepositoryClient.CommitInfo("sha-2", T2, "agent"), new GitRepositoryClient.CommitInfo("sha-1", T1, "agent"));
        when(client.listCommits("graphs/doc.nt")).thenReturn(lagging).thenReturn(caughtUp);
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).thenReturn(new GitRepositoryClient.Commit("sha-2", "blob", T2));
        GraphVersioningService service = service(client);

        service.commitAsync(serviceContext(doc), APP, BASE, doc, "https://localhost:4443/agent#this", "PUT");
        awaitSettled(service, doc);

        assertFalse(service.isListed(APP, BASE, doc, "sha-2"), "not listed yet");
        assertTrue(service.isListed(APP, BASE, doc, "sha-2"), "the lagging listing was not kept");
        assertEquals("sha-1", service.getPriorMemento(APP, BASE, doc, "sha-2").orElseThrow().sha());
        assertTrue(service.getPriorMemento(APP, BASE, doc, "sha-1").isEmpty(), "the first Memento has no prior one");
        verify(client, times(2)).listCommits("graphs/doc.nt"); // the listing that caught up is kept
    }

    @Test
    public void testPriorIsTheNextOlderCommit()
    {
        List<GitRepositoryClient.CommitInfo> history = List.of(
            new GitRepositoryClient.CommitInfo("ccc333", T2, "agent"),
            new GitRepositoryClient.CommitInfo("bbb222", T1, "agent"),
            new GitRepositoryClient.CommitInfo("aaa111", T1, "agent"));

        assertEquals("bbb222", GraphVersioningService.getPrior(history, "ccc333").orElseThrow().sha());
        assertEquals("aaa111", GraphVersioningService.getPrior(history, "bbb").orElseThrow().sha(), "an abbreviated SHA");
        assertTrue(GraphVersioningService.getPrior(history, "aaa111").isEmpty(), "the first version has none");
        assertTrue(GraphVersioningService.getPrior(history, "ddd444").isEmpty(), "a commit that did not change the file");
    }

    @Test
    public void testUnversionedApplicationHasNoVersions()
    {
        GraphVersioningService service = new GraphVersioningService(Map.of());
        URI doc = URI.create("https://localhost:4443/doc/");

        assertTrue(service.getHistory(APP, BASE, doc).isEmpty());
        assertTrue(service.getLatestMemento(APP, BASE, doc).isEmpty());
        assertTrue(service.getMemento(APP, BASE, doc, null).isEmpty());
    }

    /**
     * A write around the document resource is committed through the dataspace it belongs to, and not at all in one that
     * is not versioned.
     */
    @Test
    public void testCommitOfADataspacesGraph() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).thenReturn(new GitRepositoryClient.Commit("sha-1", "blob", T1));
        GraphVersioningService service = service(client);
        com.atomgraph.linkeddatahub.model.Service store = mock(com.atomgraph.linkeddatahub.model.Service.class);
        com.atomgraph.linkeddatahub.Application system = mock(com.atomgraph.linkeddatahub.Application.class);
        ServiceContext context = serviceContext(doc);
        when(system.getServiceContext(store)).thenReturn(context);
        com.atomgraph.linkeddatahub.dataspaces.model.Dataspace versioned = mock(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class);
        when(versioned.getURI()).thenReturn(APP);
        when(versioned.getBaseURI()).thenReturn(BASE);
        when(versioned.getService()).thenReturn(store);
        com.atomgraph.linkeddatahub.dataspaces.model.Dataspace unversioned = mock(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class);
        when(unversioned.getURI()).thenReturn("https://localhost:4443/unversioned/");

        service.commitAsync(system, unversioned, doc, "https://localhost:4443/agent#this", "PUT");
        assertFalse(service.isCommitPending(doc));

        service.commitAsync(system, versioned, doc, "https://localhost:4443/agent#this", "PUT");
        awaitSettled(service, doc);
        verify(client).putFile(org.mockito.ArgumentMatchers.eq("graphs/doc.nt"), any(byte[].class), org.mockito.ArgumentMatchers.eq("PUT " + doc), org.mockito.ArgumentMatchers.eq("https://localhost:4443/agent#this"), org.mockito.ArgumentMatchers.isNull());
    }

    /**
     * The next commit of a graph sends the blob SHA its last commit returned, so the host is not asked for it; after a
     * commit that failed the SHA is not known, and none is sent.
     */
    @Test
    public void testACommitSendsTheBlobOfTheOneBeforeIt() throws Exception
    {
        URI doc = URI.create("https://localhost:4443/doc/");
        GitRepositoryClient client = mock(GitRepositoryClient.class);
        when(client.putFile(anyString(), any(byte[].class), anyString(), anyString(), any())).
            thenReturn(new GitRepositoryClient.Commit("sha-1", "blob-1", T1)).
            thenThrow(new RuntimeException("GitHub commit failed with status 500")).
            thenReturn(new GitRepositoryClient.Commit("sha-3", "blob-3", T2));
        GraphVersioningService service = service(client);
        ServiceContext context = serviceContext(doc);

        service.commitAsync(context, APP, BASE, doc, "agent", "PUT");
        awaitSettled(service, doc);
        service.commitAsync(context, APP, BASE, doc, "agent", "PATCH");
        awaitSettled(service, doc);
        service.commitAsync(context, APP, BASE, doc, "agent", "PATCH");
        awaitSettled(service, doc);

        org.mockito.InOrder inOrder = org.mockito.Mockito.inOrder(client);
        inOrder.verify(client).putFile(org.mockito.ArgumentMatchers.eq("graphs/doc.nt"), any(byte[].class), anyString(), anyString(), org.mockito.ArgumentMatchers.isNull());
        inOrder.verify(client).putFile(org.mockito.ArgumentMatchers.eq("graphs/doc.nt"), any(byte[].class), anyString(), anyString(), org.mockito.ArgumentMatchers.eq("blob-1"));
        inOrder.verify(client).putFile(org.mockito.ArgumentMatchers.eq("graphs/doc.nt"), any(byte[].class), anyString(), anyString(), org.mockito.ArgumentMatchers.isNull());
    }

    private static ServiceContext serviceContext(URI doc)
    {
        Model model = ModelFactory.createDefaultModel();
        model.add(model.createResource(doc.toString()), DCTerms.title, "Doc");
        GraphStoreClient graphStore = mock(GraphStoreClient.class);
        when(graphStore.getModel(doc.toString())).thenReturn(model);
        ServiceContext context = mock(ServiceContext.class);
        when(context.getGraphStoreClient()).thenReturn(graphStore);
        return context;
    }

    private static void awaitSettled(GraphVersioningService service, URI doc) throws InterruptedException
    {
        for (int i = 0; i < 500 && service.isCommitPending(doc); i++) Thread.sleep(10);
        assertFalse(service.isCommitPending(doc), "the commit ended");
    }

    @Test
    public void testADataspaceDescribedLaterIsVersionedFromThen()
    {
        // the descriptions change while the platform runs: a dataspace made on the fly is described after the service was built
        Model context = ModelFactory.createDefaultModel();
        GraphVersioningService service = new GraphVersioningService(() -> context, mock(jakarta.ws.rs.client.Client.class));
        String app = "urn:linkeddatahub:apps/workday";
        assertTrue(service.getRepository(app).isEmpty(), "not described yet: not versioned");

        Resource repo = context.createResource("urn:linkeddatahub:versioning/workday").
            addProperty(RDF.type, context.createResource(org.apache.jena.sparql.vocabulary.DOAP.NS + "GitRepository")).
            addProperty(org.apache.jena.sparql.vocabulary.DOAP.location, context.createResource("https://github.com/example/versions")).
            addProperty(GraphVersioningService.authToken, "token").
            addProperty(com.atomgraph.linkeddatahub.vocabulary.GitHub.pathPrefix, "workday");
        context.createResource(app).addProperty(com.atomgraph.linkeddatahub.vocabulary.LDS.versioningRepository, repo);
        GraphVersioningService.Repository repository = service.getRepository(app).orElseThrow();
        assertEquals("workday", repository.pathPrefix());
        assertEquals("example/versions", repository.client().getRepositoryId());
        assertTrue(repository == service.getRepository(app).orElseThrow(), "built once for one description");

        repo.removeAll(com.atomgraph.linkeddatahub.vocabulary.GitHub.pathPrefix).addProperty(com.atomgraph.linkeddatahub.vocabulary.GitHub.pathPrefix, "elsewhere");
        assertEquals("elsewhere", service.getRepository(app).orElseThrow().pathPrefix(), "described otherwise: built anew");

        context.removeAll(context.createResource(app), com.atomgraph.linkeddatahub.vocabulary.LDS.versioningRepository, null);
        assertTrue(service.getRepository(app).isEmpty(), "its repository taken away: no longer versioned");
    }

    /**
     * A <code>file:</code> location is a bare repository on the platform's file system: it needs no token, and a graph
     * written is committed into it, a commit the versioning service then reads back as the graph's latest Memento.
     */
    @Test
    public void testAFileLocationVersionsIntoALocalRepository(@org.junit.jupiter.api.io.TempDir java.nio.file.Path dir) throws Exception
    {
        java.nio.file.Path repoDir = dir.resolve("versions.git");
        Model context = ModelFactory.createDefaultModel();
        GraphVersioningService service = new GraphVersioningService(() -> context, mock(jakarta.ws.rs.client.Client.class));
        Resource repo = context.createResource("urn:linkeddatahub:versioning/end-user").
            addProperty(RDF.type, context.createResource(org.apache.jena.sparql.vocabulary.DOAP.NS + "GitRepository")).
            addProperty(org.apache.jena.sparql.vocabulary.DOAP.location, context.createResource(repoDir.toUri().toString())).
            addProperty(com.atomgraph.linkeddatahub.vocabulary.GitHub.branch, "ci");
        context.createResource(APP).addProperty(com.atomgraph.linkeddatahub.vocabulary.LDS.versioningRepository, repo);

        GraphVersioningService.Repository repository = service.getRepository(APP).orElseThrow();
        assertTrue(repository.client() instanceof com.atomgraph.linkeddatahub.client.LocalGitClient, "a file: location is a local repository");
        assertEquals("ci", repository.client().getBranch());
        assertEquals("graphs", repository.pathPrefix(), "the default path prefix");
        assertTrue(java.nio.file.Files.isDirectory(repoDir.resolve("objects")), "the bare repository is created");

        URI doc = URI.create("https://localhost:4443/doc/");
        service.commitAsync(serviceContext(doc), APP, BASE, doc, "https://localhost:4443/agent#this", "PUT");
        awaitSettled(service, doc);
        assertFalse(service.isCommitFailed(doc));

        GitRepositoryClient.CommitInfo latest = service.getLatestMemento(APP, BASE, doc).orElseThrow();
        assertEquals(List.of(latest.sha()), service.getHistory(APP, BASE, doc).orElseThrow().stream().map(GitRepositoryClient.CommitInfo::sha).toList());
        GraphVersioningService.Version version = service.getVersion(APP, BASE, doc, latest.sha().substring(0, 7)).orElseThrow();
        assertTrue(version.model().contains(version.model().createResource(doc.toString()), DCTerms.title, "Doc"));
        assertEquals(latest.datetime(), version.datetime());
    }

}
