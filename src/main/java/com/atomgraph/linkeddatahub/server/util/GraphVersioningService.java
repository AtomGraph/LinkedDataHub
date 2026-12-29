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

import com.atomgraph.core.vocabulary.A;
import com.atomgraph.linkeddatahub.client.GitHubClient;
import com.atomgraph.linkeddatahub.client.GitRepositoryClient;
import com.atomgraph.linkeddatahub.client.LocalGitClient;
import com.atomgraph.linkeddatahub.model.ServiceContext;
import com.atomgraph.linkeddatahub.vocabulary.GitHub;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import com.atomgraph.linkeddatahub.vocabulary.PROV;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.CacheControl;
import java.io.ByteArrayInputStream;
import java.net.URI;
import java.net.URISyntaxException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import net.jodah.expiringmap.ExpirationPolicy;
import net.jodah.expiringmap.ExpiringMap;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Property;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.rdf.model.Statement;
import org.apache.jena.rdf.model.StmtIterator;
import org.apache.jena.datatypes.xsd.XSDDatatype;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFDataMgr;
import org.apache.jena.sparql.vocabulary.DOAP;
import org.apache.jena.vocabulary.DCTerms;
import org.apache.jena.vocabulary.RDF;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Mirrors named graphs of versioning-enabled applications into git repositories: on GitHub, or bare repositories on the
 * platform's file system ({@link GitRepositoryClient}).
 * The unit of work is reconciliation: a task re-reads the graph from the application's
 * SPARQL service at execution time and makes the repository file match — including deleting
 * the file when the graph is gone. Tasks for the same repository branch are chained sequentially:
 * the GitHub Contents API takes its optimistic lock on the branch head rather than on the file, so
 * commits to one branch conflict with each other no matter which files they touch.
 * Versioning is best-effort: task failures are logged, never propagated to the write. What the service knows of a
 * graph's commits is kept for the TimeGate: whether one is still queued ({@link #isCommitPending}) and whether the last
 * one failed ({@link #isCommitFailed}), so that a client asking for the most recent version is not given an older
 * one while the newest is on its way, or after it was lost.
 * Every read of a versioned document links its latest Memento, so what the service knows of a graph's versions is kept
 * per graph: the commit it last made of the graph, as the repository host answered it, and the history last read. Both
 * are replaced or dropped when a commit of the graph ends, so a read is not a call to the repository host.
 * A commit SHA names one state forever, so what it names is kept as well: the datetime and the file content of the
 * versions read or committed, the content up to a total size. A version read again is not a call to the host either.
 * A reconcile makes a commit only when it would record something: not when a later reconcile of the same graph is
 * queued behind it, which commits the same state or a newer one, and not when the file already holds the graph.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GraphVersioningService
{

    private static final Logger log = LoggerFactory.getLogger(GraphVersioningService.class);

    /** Auth token property (established by <code>select-root-services.rq</code>; Core's A vocabulary class lacks the constant) */
    public static final Property authToken = ResourceFactory.createProperty(A.NS + "authToken");

    /** Per-repository client and file path prefix */
    public record Repository(GitRepositoryClient client, String pathPrefix) { }

    private final java.util.function.Function<String, Optional<Repository>> repositories; // by application URI
    private final Map<String, CompletableFuture<Void>> commitChains = new ConcurrentHashMap<>(); // keyed by repository branch
    private final ExecutorService executor = Executors.newFixedThreadPool(4);
    private final Map<URI, Integer> pending = new ConcurrentHashMap<>(); // queued and running commits, keyed by graph
    private final Set<URI> failed = ConcurrentHashMap.newKeySet(); // graphs whose last commit failed
    private final Map<String, Integer> backlog = new ConcurrentHashMap<>(); // queued and running commits, keyed by repository branch
    private final Map<String, Resolved> resolved = new ConcurrentHashMap<>(); // the repository last built for an application, with the description it was built from
    // the most recent commit of each graph. Recorded from the commit this service made, as the host answered it: the host
    // lists a file's commits seconds after making them. Read from the host otherwise, and kept, a graph without commits too.
    // Bounded and idle-expiring: an entry evicted is read again
    private final Map<URI, Latest> latest = ExpiringMap.builder().
        maxSize(10000).
        expirationPolicy(ExpirationPolicy.ACCESSED).
        expiration(1, TimeUnit.HOURS).
        build();
    // the commit histories of graphs, most recent first, as last read from the host; dropped when a commit of the graph ends
    private final Map<URI, List<GitRepositoryClient.CommitInfo>> histories = ExpiringMap.builder().
        maxSize(10000).
        expirationPolicy(ExpirationPolicy.ACCESSED).
        expiration(1, TimeUnit.HOURS).
        build();
    // the blob SHA of each graph's file, as the commit this service last made of the graph returned it: sent with the next
    // commit of the graph, which then needs no read of the file's SHA from the host. Bounded and idle-expiring: without
    // an entry the SHA is read from the host, as before
    private final Map<URI, String> blobs = ExpiringMap.builder().
        maxSize(10000).
        expirationPolicy(ExpirationPolicy.ACCESSED).
        expiration(1, TimeUnit.HOURS).
        build();
    // the committer datetime of a graph's version, by the full commit SHA: read from the host once, or known from the
    // commit this service made. A commit SHA names one state forever, so an entry is never wrong, only evicted
    private final Map<VersionKey, Instant> versionDates = ExpiringMap.builder().
        maxSize(10000).
        expirationPolicy(ExpirationPolicy.ACCESSED).
        expiration(1, TimeUnit.HOURS).
        build();
    // the file content of a graph's version, by the full commit SHA, bounded by total size
    private final BoundedBytes<VersionKey> versionContents = new BoundedBytes<>(VERSION_CONTENTS_MAX_BYTES, VERSION_CONTENT_MAX_BYTES);
    // graphs created by a write whose commit has not ended: their file is not in the repository, so the commit asks
    // the host for no blob SHA
    private final Set<URI> created = ConcurrentHashMap.newKeySet();
    private volatile java.util.function.Consumer<URI> commitEndedListener = graphURI -> { }; // told when a graph's commit ended
    private final AtomicLong commitsEnded = new AtomicLong(); // counts the commits that ended, so what is read from the host while one ended is not kept

    /** The most recent commit of a graph, or null when it has none: a map cannot hold an absent value. */
    private record Latest(GitRepositoryClient.CommitInfo commit) { }

    /** A version of a graph: the graph and the full commit SHA. */
    private record VersionKey(URI graphURI, String sha) { }

    /** How a reconcile ended. */
    private enum Outcome
    {
        /** A commit wrote the file */
        COMMITTED,
        /** The file was deleted, or was not there to delete */
        DELETED,
        /** The file already held the graph: no commit was made */
        UNCHANGED,
        /** A later reconcile of the graph is queued, which commits this state or a newer one: nothing was read or written */
        SUPERSEDED
    }

    /** What a reconcile did, with the commit it made, if it made one. */
    private record Reconciled(Outcome outcome, GitRepositoryClient.Commit commit) { }

    /** A repository built from a description: the statements about the repository node, and what they made (empty when they do not make one). */
    private record Resolved(Set<Statement> description, Optional<Repository> repository) { }

    /**
     * Versions the applications the descriptions say are versioned, as the descriptions are when asked: an
     * application described, or given a <code>lds:versioningRepository</code>, after the platform started is
     * versioned from then on, and one whose repository is taken away is no longer. A repository is built once per
     * description and built anew when its description changes.
     * Applications without a <code>lds:versioningRepository</code> are not versioned.
     *
     * @param context the dataspace descriptions as they are now (the union of the context dataset), asked on every use
     * @param client HTTP client with standard TLS server verification
     */
    public GraphVersioningService(java.util.function.Supplier<Model> context, Client client)
    {
        if (context == null) throw new IllegalArgumentException("Context supplier cannot be null");
        if (client == null) throw new IllegalArgumentException("Client cannot be null");
        this.repositories = appURI -> resolve(context.get(), appURI, client);
    }

    /**
     * Builds the service over the descriptions as they are now, and as they stay: a change to them later is not seen.
     *
     * @param contextModel union model of the context dataset
     * @param client HTTP client with standard TLS server verification
     */
    public GraphVersioningService(Model contextModel, Client client)
    {
        this(() -> contextModel, client);
    }

    /**
     * Builds the service over a given per-application repository map.
     *
     * @param repositories repositories keyed by application URI
     */
    protected GraphVersioningService(Map<String, Repository> repositories)
    {
        Map<String, Repository> fixed = new HashMap<>(repositories);
        this.repositories = appURI -> Optional.ofNullable(fixed.get(appURI));
    }

    /** The repository the descriptions give the application now, built again only when its description changed. */
    private Optional<Repository> resolve(Model context, String appURI, Client client)
    {
        if (appURI == null) return Optional.empty();
        Resource repo = context.createResource(appURI).getPropertyResourceValue(LDS.versioningRepository);
        if (repo == null)
        {
            resolved.remove(appURI);
            return Optional.empty();
        }

        Set<Statement> description = repo.listProperties().toSet();
        Resolved last = resolved.get(appURI);
        if (last != null && last.description().equals(description)) return last.repository();

        Optional<Repository> repository = Optional.ofNullable(repository(context.createResource(appURI), repo, client));
        resolved.put(appURI, new Resolved(description, repository));
        return repository;
    }

    private Repository repository(Resource app, Resource repo, Client client)
    {
        if (!repo.hasProperty(DOAP.location))
        {
            if (log.isWarnEnabled()) log.warn("Versioning repository of application <{}> is missing doap:location, versioning disabled for it", app.getURI());
            return null;
        }

        URI location = URI.create(repo.getPropertyResourceValue(DOAP.location).getURI());
        String branch = repo.hasProperty(GitHub.branch) ? repo.getProperty(GitHub.branch).getString() : "main";
        String pathPrefix = repo.hasProperty(GitHub.pathPrefix) ? repo.getProperty(GitHub.pathPrefix).getString() : "graphs";

        // a file: location is a bare repository on the platform's own file system, which needs no token and no host
        if ("file".equalsIgnoreCase(location.getScheme()))
        {
            try
            {
                LocalGitClient local = new LocalGitClient(java.nio.file.Path.of(location), branch);
                if (log.isInfoEnabled()) log.info("Graph versioning enabled for application <{}> into local repository {} (branch '{}', path prefix '{}')", app.getURI(), location, branch, pathPrefix);
                return new Repository(local, pathPrefix);
            }
            catch (RuntimeException ex)
            {
                if (log.isErrorEnabled()) log.error("Versioning repository <{}> of application <{}> cannot be opened, versioning disabled for it", location, app.getURI(), ex);
                return null;
            }
        }

        if (!repo.hasProperty(authToken))
        {
            if (log.isWarnEnabled()) log.warn("Versioning repository of application <{}> is missing a:authToken, versioning disabled for it", app.getURI());
            return null;
        }

        String[] segments = location.getPath().substring(1).split("/");
        if (segments.length != 2)
        {
            if (log.isWarnEnabled()) log.warn("Versioning repository location <{}> of application <{}> is not an owner/repository URL, versioning disabled for it", location, app.getURI());
            return null;
        }

        String token = repo.getProperty(authToken).getString();

        if (log.isInfoEnabled()) log.info("Graph versioning enabled for application <{}> into {} (branch '{}', path prefix '{}')", app.getURI(), location, branch, pathPrefix);
        return new Repository(new GitHubClient(client, GitHubClient.API_BASE, token, segments[0], segments[1], branch), pathPrefix);
    }

    /**
     * Returns the repository configured for an application, if any.
     *
     * @param appURI application URI
     * @return repository, or empty if the application is not versioned
     */
    public Optional<Repository> getRepository(String appURI)
    {
        return repositories.apply(appURI);
    }

    /**
     * Schedules asynchronous reconciliation of a graph's repository file with its current store state.
     * Chained per repository branch; returns immediately.
     *
     * @param serviceContext deployment context of the application's SPARQL service
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @param agentWebID WebID of the agent whose write triggered the commit (author of the commit)
     * @param method HTTP method of the triggering request (part of the commit message)
     */
    public void commitAsync(ServiceContext serviceContext, String appURI, URI appBase, URI graphURI, String agentWebID, String method)
    {
        commitAsync(serviceContext, appURI, appBase, graphURI, agentWebID, method, false);
    }

    /**
     * Schedules asynchronous reconciliation of a graph's repository file with its current store state, as
     * {@link #commitAsync(ServiceContext, String, URI, URI, String, String)} does, by a caller that knows whether its
     * write created the graph. The file of a graph just created is not in the repository, so its commit is sent
     * without asking the host for the file's blob SHA; should the host hold a file after all, it refuses the write
     * and the repository client reads the SHA and sends it again.
     *
     * @param serviceContext deployment context of the application's SPARQL service
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @param agentWebID WebID of the agent whose write triggered the commit (author of the commit)
     * @param method HTTP method of the triggering request (part of the commit message)
     * @param graphCreated true if the write created the graph (it was answered <code>201 Created</code>)
     */
    public void commitAsync(ServiceContext serviceContext, String appURI, URI appBase, URI graphURI, String agentWebID, String method, boolean graphCreated)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return;

        String path = path(repository.pathPrefix(), appBase, graphURI);
        String message = method + " " + graphURI;
        if (graphCreated) created.add(graphURI); // before the commit is queued, and kept until a commit of the graph ends
        pending.merge(graphURI, 1, Integer::sum); // before the commit is queued: the write's response is not sent until this returns
        // all commits to a branch share one chain: two files committed concurrently would race the branch head
        String repositoryBranch = branchKey(repository);
        backlog.merge(repositoryBranch, 1, Integer::sum);

        CompletableFuture<Void> next = commitChains.compute(repositoryBranch, (key, chain) ->
        {
            CompletableFuture<Void> previous = chain != null ? chain : CompletableFuture.completedFuture(null);
            return previous.thenApplyAsync(ignored -> reconcile(serviceContext, repository, path, graphURI, message, agentWebID), executor).
                handle((reconciled, ex) ->
                {
                    // a reconcile that left its work to a later one of the graph changes nothing that is known of
                    // it: the graph stays pending, and failed if it was, until that one ends
                    if (ex == null && reconciled.outcome() == Outcome.SUPERSEDED)
                    {
                        pending.computeIfPresent(graphURI, (graph, count) -> count == 1 ? null : count - 1);
                        backlog.computeIfPresent(repositoryBranch, (branch, count) -> count == 1 ? null : count - 1);
                        return null;
                    }
                    // nor does one that found the file holding the graph already, but that the graph is no longer
                    // pending: the commit known as its latest still is, and so is the file's blob
                    if (ex == null && reconciled.outcome() == Outcome.UNCHANGED)
                    {
                        failed.remove(graphURI);
                        created.remove(graphURI);
                        pending.computeIfPresent(graphURI, (graph, count) -> count == 1 ? null : count - 1);
                        backlog.computeIfPresent(repositoryBranch, (branch, count) -> count == 1 ? null : count - 1);
                        tellCommitEnded(graphURI);
                        return null;
                    }

                    GitRepositoryClient.Commit commit = ex == null ? reconciled.commit() : null;
                    created.remove(graphURI); // the file is there now, or what the repository holds is not known
                    // the outcome is recorded before the commit stops being pending, so the TimeGate never sees a
                    // failed commit as neither pending nor failed
                    if (ex != null)
                    {
                        if (log.isErrorEnabled()) log.error("Failed to version graph <{}> as '{}': {}", graphURI, path, ex.getMessage());
                        failed.add(graphURI);
                    }
                    else failed.remove(graphURI);
                    // the file's blob, for the next commit of the graph; not known after a failure or a deletion
                    if (ex == null && commit != null && commit.blobSha() != null) blobs.put(graphURI, commit.blobSha());
                    else blobs.remove(graphURI);
                    // what is known of the graph's versions changed: replaced or dropped before the commit stops being
                    // pending, so that a read which sees no commit pending never sees what was known before it
                    commitsEnded.incrementAndGet();
                    histories.remove(graphURI);
                    if (ex == null && commit != null && commit.datetime() != null)
                        latest.put(graphURI, new Latest(new GitRepositoryClient.CommitInfo(commit.commitSha(), commit.datetime(), agentWebID)));
                    else if (ex == null && commit == null) latest.put(graphURI, new Latest(null)); // the file was deleted
                    else latest.remove(graphURI); // read from the host again when asked
                    pending.computeIfPresent(graphURI, (graph, count) -> count == 1 ? null : count - 1);
                    backlog.computeIfPresent(repositoryBranch, (branch, count) -> count == 1 ? null : count - 1);
                    // after it stops being pending: a response made from now on links the commit
                    tellCommitEnded(graphURI);
                    return null;
                });
        });
        // cleanup is registered after compute() returns: whenComplete runs on the calling thread when the
        // future is already done, and ConcurrentHashMap forbids re-entrant updates from inside compute -
        // registered inside, a fast completion removes the entry before compute installs it, leaking it forever
        next.whenComplete((result, ex) -> commitChains.remove(repositoryBranch, next));
    }

    private void tellCommitEnded(URI graphURI)
    {
        try
        {
            commitEndedListener.accept(graphURI);
        }
        catch (RuntimeException listenerEx)
        {
            if (log.isWarnEnabled()) log.warn("Commit-ended listener failed for <{}>", graphURI, listenerEx);
        }
    }

    /**
     * Sets what is told when a commit of a graph ends, successfully or not, after it stopped being pending.
     * The application purges the graph's cached responses with it: they were made without the link to the commit.
     *
     * @param listener called with the graph (document) URI, on the commit executor
     */
    public void setCommitEndedListener(java.util.function.Consumer<URI> listener)
    {
        if (listener == null) throw new IllegalArgumentException("Listener cannot be null");
        this.commitEndedListener = listener;
    }

    /**
     * Whether a commit of a graph is queued or running: its most recent version is not yet in the repository.
     *
     * @param graphURI graph (document) URI
     * @return true while a commit scheduled by {@link #commitAsync} has not ended
     */
    public boolean isCommitPending(URI graphURI)
    {
        return pending.containsKey(graphURI);
    }

    /**
     * How many commits are queued or running on an application's repository branch: they are made one at a time, so a
     * commit waits for the ones before it, and this is how long a client asking for the most recent version of a
     * graph waits at most, in commits.
     *
     * @param appURI application URI
     * @return the commits not yet ended on its branch, 0 for an application that is not versioned
     */
    public int getCommitBacklog(String appURI)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return 0;
        return backlog.getOrDefault(branchKey(repository), 0);
    }

    private static String branchKey(Repository repository)
    {
        return repository.client().getRepositoryId() + "/" + repository.client().getBranch();
    }

    /**
     * Whether the last commit of a graph failed: the repository does not hold its current state, and will not until a
     * later write commits it.
     *
     * @param graphURI graph (document) URI
     * @return true when the last commit scheduled by {@link #commitAsync} failed
     */
    public boolean isCommitFailed(URI graphURI)
    {
        return failed.contains(graphURI);
    }

    /**
     * Makes the repository file match the graph, and returns what it did, with the commit that wrote the file if one
     * did. No commit is made when a later reconcile of the graph is queued behind this one - reconciles read the graph
     * when they run, so that one commits this state or a newer one - or when the file already holds the graph: the
     * content's git blob SHA is the one the graph's last commit returned.
     */
    private Reconciled reconcile(ServiceContext serviceContext, Repository repository, String path, URI graphURI, String message, String agentWebID)
    {
        // this reconcile is counted too: more than one means another of the graph waits behind it
        if (pending.getOrDefault(graphURI, 0) > 1)
        {
            if (log.isDebugEnabled()) log.debug("Not committing graph <{}>: a later commit of it is queued", graphURI);
            return new Reconciled(Outcome.SUPERSEDED, null);
        }

        Model model;
        try
        {
            model = serviceContext.getGraphStoreClient().getModel(graphURI.toString());
        }
        catch (NotFoundException ex)
        {
            repository.client().deleteFile(path, message, agentWebID);
            if (log.isDebugEnabled()) log.debug("Deleted '{}' (graph <{}> is gone)", path, graphURI);
            return new Reconciled(Outcome.DELETED, null);
        }

        byte[] content = toSortedNTriples(model);
        String knownSha = blobs.get(graphURI);
        if (knownSha != null && knownSha.equals(blobSha(content)))
        {
            if (log.isDebugEnabled()) log.debug("Not committing graph <{}>: '{}' already holds it", graphURI, path);
            return new Reconciled(Outcome.UNCHANGED, null);
        }

        // the blob this service last committed for the graph is the file's, unless something else wrote the branch: the
        // client then reads it from the host and sends the write again
        // without it, the file of a graph just created is not there to have one, and the host is not asked either
        GitRepositoryClient.Commit commit = knownSha == null && created.contains(graphURI) ?
            repository.client().createFile(path, content, message, agentWebID) :
            repository.client().putFile(path, content, message, agentWebID, knownSha);
        if (log.isDebugEnabled()) log.debug("Committed graph <{}> as '{}': {}", graphURI, path, commit.commitSha());
        // the version just made is known without asking the host for it
        if (isFullSha(commit.commitSha()))
        {
            VersionKey version = new VersionKey(graphURI, commit.commitSha());
            versionContents.put(version, content);
            if (commit.datetime() != null) versionDates.put(version, commit.datetime());
        }
        return new Reconciled(Outcome.COMMITTED, commit);
    }

    /**
     * Returns the SHA git gives a file's content: the blob SHA the repository host answers a commit of the file with.
     *
     * @param content file content
     * @return SHA-1 of the blob, as lowercase hex
     */
    public static String blobSha(byte[] content)
    {
        if (content == null) throw new IllegalArgumentException("Content cannot be null");

        try
        {
            MessageDigest digest = MessageDigest.getInstance("SHA-1");
            digest.update(("blob " + content.length + "\0").getBytes(StandardCharsets.US_ASCII));
            return HexFormat.of().formatHex(digest.digest(content));
        }
        catch (NoSuchAlgorithmException ex)
        {
            throw new IllegalStateException(ex);
        }
    }

    /** Whether a version is named by a full commit SHA, which names one state forever; an abbreviated one could come to name another. */
    private static boolean isFullSha(String ref)
    {
        return ref != null && ref.matches("[0-9a-f]{40}|[0-9a-f]{64}");
    }

    /**
     * Schedules the commit of a graph written into a dataspace's store directly, rather than through its document
     * resource, whose writes are committed by the response filter. Every such write calls this after it has written,
     * so that no change to a document of a versioned dataspace is missing from its history. A no-op for a dataspace that
     * is not versioned.
     *
     * @param system system application, which supplies the dataspace's service context
     * @param dataspace the dataspace the graph is a document of
     * @param graphURI graph (document) URI
     * @param agentWebID WebID of the agent the write was made for (author of the commit)
     * @param method HTTP method the write corresponds to (part of the commit message)
     */
    public void commitAsync(com.atomgraph.linkeddatahub.Application system, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace dataspace, URI graphURI, String agentWebID, String method)
    {
        if (dataspace == null || getRepository(dataspace.getURI()).isEmpty()) return;

        commitAsync(system.getServiceContext(dataspace.getService()), dataspace.getURI(), dataspace.getBaseURI(), graphURI, agentWebID, method);
    }

    /**
     * Returns the most recent commit of a graph: the Memento that holds its current state. There is none while a
     * commit of the graph is queued or running, or after the last one failed - the most recent Memento is then an
     * older state - and none for a graph without commits. The commit this service made is used rather than the host's
     * listing, which lags behind it; otherwise the host is asked once and the answer kept until a commit of the graph
     * ends.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @return the commit, or empty if there is none or the application is not versioned
     */
    public Optional<GitRepositoryClient.CommitInfo> getLatestMemento(String appURI, URI appBase, URI graphURI)
    {
        if (isCommitPending(graphURI) || isCommitFailed(graphURI)) return Optional.empty();

        return getLatestCommit(appURI, appBase, graphURI);
    }

    /** The most recent commit of a graph, whatever the state of its commits. */
    private Optional<GitRepositoryClient.CommitInfo> getLatestCommit(String appURI, URI appBase, URI graphURI)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return Optional.empty();

        Latest known = latest.get(graphURI);
        if (known != null) return Optional.ofNullable(known.commit());

        long ended = commitsEnded.get();
        Optional<GitRepositoryClient.CommitInfo> commit = repository.client().getLatestCommit(path(repository.pathPrefix(), appBase, graphURI));
        if (commitsEnded.get() == ended) latest.putIfAbsent(graphURI, new Latest(commit.orElse(null)));

        return commit;
    }

    /**
     * Returns a graph's commit history, most recent first: from the cache when it holds it, otherwise from the
     * repository host, keeping it unless a commit ended while it was read. An empty history is not kept: the
     * repository client answers a failed read with one. Nor is one that does not list the commit this service last
     * made of the graph, as the host lists a commit seconds after making it.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @return the history, or empty if the application is not versioned
     */
    public Optional<List<GitRepositoryClient.CommitInfo>> getHistory(String appURI, URI appBase, URI graphURI)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return Optional.empty();

        List<GitRepositoryClient.CommitInfo> history = histories.get(graphURI);
        if (history != null) return Optional.of(history);

        long ended = commitsEnded.get();
        Latest known = latest.get(graphURI);
        history = List.copyOf(repository.client().listCommits(path(repository.pathPrefix(), appBase, graphURI)));
        if (!history.isEmpty() && commitsEnded.get() == ended &&
                (known == null || known.commit() == null || history.stream().anyMatch(commit -> commit.sha().equals(known.commit().sha()))))
            histories.put(graphURI, history);

        return Optional.of(history);
    }

    /**
     * Returns the Memento before the one at a given commit, by the graph's history.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @param sha commit SHA of the Memento, possibly abbreviated
     * @return the previous commit; empty for the first Memento of the graph, for a commit the history does not list
     * (see {@link #isListed}) and for an application that is not versioned
     */
    public Optional<GitRepositoryClient.CommitInfo> getPriorMemento(String appURI, URI appBase, URI graphURI, String sha)
    {
        return getHistory(appURI, appBase, graphURI).flatMap(history -> getPrior(history, sha));
    }

    /**
     * Returns whether a graph's history lists a commit: whether the Memento's place among the graph's versions is known.
     * A commit just made may not be listed yet, and one that did not change the graph's file never is.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @param sha commit SHA, possibly abbreviated
     * @return true if the history lists it
     */
    public boolean isListed(String appURI, URI appBase, URI graphURI, String sha)
    {
        return getHistory(appURI, appBase, graphURI).
            map(history -> history.stream().anyMatch(commit -> commit.sha().startsWith(sha))).
            orElse(false);
    }

    /**
     * Returns the commit before a given one in a file's history: the one the given commit is a revision of.
     * The commit is matched by its SHA or by a prefix of it, as a Memento may be requested by an abbreviated SHA.
     *
     * @param history commit history of the file, most recent first
     * @param sha commit SHA, possibly abbreviated
     * @return the previous commit; empty for the first commit and for a commit that is not in the history
     */
    public static Optional<GitRepositoryClient.CommitInfo> getPrior(List<GitRepositoryClient.CommitInfo> history, String sha)
    {
        if (history == null) throw new IllegalArgumentException("History cannot be null");
        if (sha == null) throw new IllegalArgumentException("Commit SHA cannot be null");

        for (int i = 0; i < history.size(); i++)
            if (history.get(i).sha().startsWith(sha))
                return i + 1 < history.size() ? Optional.of(history.get(i + 1)) : Optional.empty();

        return Optional.empty();
    }

    /**
     * Retrieves a graph's state at a given commit.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @param ref commit SHA
     * @return the graph model with its blob SHA, or empty if not versioned at that commit
     */
    public Optional<Version> getVersion(String appURI, URI appBase, URI graphURI, String ref)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return Optional.empty();

        // what a full commit SHA names never changes: the host is asked for it once
        VersionKey version = isFullSha(ref) ? new VersionKey(graphURI, ref) : null;
        byte[] content = version != null ? versionContents.get(version) : null;
        if (content == null)
        {
            Optional<byte[]> read = repository.client().getFileAtCommit(path(repository.pathPrefix(), appBase, graphURI), ref);
            if (read.isEmpty()) return Optional.empty();
            content = read.get();
            if (version != null) versionContents.put(version, content);
        }

        Instant datetime = version != null ? versionDates.get(version) : null;
        if (datetime == null)
        {
            datetime = repository.client().getCommitDate(ref).orElse(null);
            if (version != null && datetime != null) versionDates.put(version, datetime); // a failed read is not kept
        }

        Model model = ModelFactory.createDefaultModel();
        RDFDataMgr.read(model, new ByteArrayInputStream(content), graphURI.toString(), Lang.NTRIPLES);
        return Optional.of(new Version(model, datetime));
    }

    /**
     * Returns the commit datetime of a graph's version, if this service holds it: the version was read or committed
     * here, so it exists, and the host is not asked. A conditional request for the version can be answered with it.
     *
     * @param appURI application URI
     * @param graphURI graph (document) URI
     * @param ref commit SHA
     * @return the commit datetime, or empty if it is not held or the application is not versioned
     */
    public Optional<Instant> getKnownVersionDatetime(String appURI, URI graphURI, String ref)
    {
        if (repositories.apply(appURI).isEmpty() || !isFullSha(ref)) return Optional.empty();

        return Optional.ofNullable(versionDates.get(new VersionKey(graphURI, ref)));
    }

    /** Total size of the version file contents kept, in bytes */
    public static final long VERSION_CONTENTS_MAX_BYTES = 32L * 1024 * 1024;
    /** Size above which a version's file content is not kept, in bytes: it is read from the host each time */
    public static final int VERSION_CONTENT_MAX_BYTES = 1024 * 1024;

    /**
     * Byte arrays by key, bounded by their total size: the least recently used go first.
     *
     * @param <K> key type
     */
    static final class BoundedBytes<K>
    {

        private final long maxBytes;
        private final int maxEntryBytes;
        private final LinkedHashMap<K, byte[]> entries = new LinkedHashMap<>(16, 0.75f, true); // in access order
        private long bytes = 0;

        BoundedBytes(long maxBytes, int maxEntryBytes)
        {
            this.maxBytes = maxBytes;
            this.maxEntryBytes = maxEntryBytes;
        }

        synchronized byte[] get(K key)
        {
            return entries.get(key);
        }

        synchronized void put(K key, byte[] value)
        {
            if (value.length > maxEntryBytes) return;

            byte[] replaced = entries.put(key, value);
            if (replaced != null) bytes -= replaced.length;
            bytes += value.length;

            for (Iterator<Map.Entry<K, byte[]>> it = entries.entrySet().iterator(); bytes > maxBytes && it.hasNext(); )
            {
                bytes -= it.next().getValue().length;
                it.remove();
            }
        }

        synchronized long size()
        {
            return bytes;
        }

    }

    /** Max age of a version whose commit date is known: a commit SHA names one state forever */
    public static final int IMMUTABLE_MAX_AGE = 31536000;
    /** Max age of a version whose commit date could not be fetched: short, so the dated response replaces it soon */
    public static final int UNDATED_MAX_AGE = 60;

    /**
     * A historical graph version: the model and the commit datetime.
     *
     * @param model graph state at the commit
     * @param datetime commit datetime, or null if it could not be fetched
     */
    public record Version(Model model, Instant datetime)
    {

        /**
         * Returns how long the version can be cached.
         * A version whose commit date is known is immutable. One whose date could not be fetched is a Memento without
         * its <code>Memento-Datetime</code> (RFC 7089 section 2.1.1), so it is cached briefly rather than for a year:
         * the fetch may succeed on the next request.
         *
         * @return cache control
         */
        public CacheControl getCacheControl()
        {
            CacheControl cacheControl = new CacheControl();

            if (datetime() != null)
            {
                cacheControl.setMaxAge(IMMUTABLE_MAX_AGE);
                cacheControl.getCacheExtension().put("immutable", "");
            }
            else cacheControl.setMaxAge(UNDATED_MAX_AGE);

            return cacheControl;
        }

    }

    /**
     * Selects the graph's Memento for a requested datetime, as a TimeGate does.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @param datetime the requested datetime, or null for the most recent Memento
     * @return the selected commit, or empty if the application is not versioned or the graph has no history
     */
    public Optional<GitRepositoryClient.CommitInfo> getMemento(String appURI, URI appBase, URI graphURI, Instant datetime)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return Optional.empty();

        // the most recent Memento is the commit this service last made, which the host's listing shows seconds later
        if (datetime == null) return getLatestCommit(appURI, appBase, graphURI);

        String path = path(repository.pathPrefix(), appBase, graphURI);
        return selectMemento(repository.client().listCommits(path), datetime);
    }

    /**
     * Selects the commit closest in time to a requested datetime.
     * RFC 7089 leaves the algorithm to the server but requires it to be consistent: this one takes the
     * smallest absolute distance, resolving ties towards the more recent Memento. With no datetime
     * requested the most recent Memento is selected.
     *
     * @param commits commit history, most recent first
     * @param datetime the requested datetime, or null for the most recent commit
     * @return the selected commit, or empty if there is no history
     */
    public static Optional<GitRepositoryClient.CommitInfo> selectMemento(List<GitRepositoryClient.CommitInfo> commits, Instant datetime)
    {
        if (commits.isEmpty()) return Optional.empty();
        if (datetime == null) return Optional.of(commits.get(0));

        // min() keeps the first of equally distant commits, and the most recent one comes first
        return commits.stream().min(Comparator.comparing(commit -> Duration.between(commit.datetime(), datetime).abs()));
    }

    /**
     * Retrieves a graph's version history as a TimeMap model.
     *
     * @param appURI application URI
     * @param appBase application base URI
     * @param graphURI graph (document) URI
     * @return TimeMap model, or empty if the application is not versioned or the graph has no history
     */
    public Optional<Model> getTimeMap(String appURI, URI appBase, URI graphURI)
    {
        Repository repository = repositories.apply(appURI).orElse(null);
        if (repository == null) return Optional.empty();

        String path = path(repository.pathPrefix(), appBase, graphURI);
        // a document of a versioned dataspace has a TimeMap whether or not it has been written since versioning
        // began - every one is advertised with rel=timemap - so one with no commits yet has an empty TimeMap
        // rather than none: a 404 there was a History link leading nowhere for every document that predated it
        return Optional.of(toTimeMap(graphURI, repository.client().listCommits(path)));
    }

    /**
     * Builds a TimeMap model from a graph's commit history, described with PROV-O.
     * The TimeMap is a <code>prov:Collection</code> of Mementos, each a <code>prov:Entity</code> that is a
     * <code>prov:specializationOf</code> the Original Resource. Memento URIs use the <code>version</code>
     * query parameter with the commit SHA.
     *
     * @param graphURI graph (document) URI
     * @param commits commit history, most recent first
     * @return TimeMap model
     */
    public static Model toTimeMap(URI graphURI, List<GitRepositoryClient.CommitInfo> commits)
    {
        Model model = ModelFactory.createDefaultModel();
        Resource original = model.createResource(graphURI.toString());
        Resource timeMap = model.createResource(graphURI + "?timemap").
            addProperty(RDF.type, PROV.Collection);

        Resource successor = null; // the memento of the next-more-recent commit that touched this file
        for (GitRepositoryClient.CommitInfo commit : commits)
        {
            Resource memento = model.createResource(graphURI + "?version=" + commit.sha()).
                addProperty(RDF.type, PROV.Entity).
                addProperty(PROV.specializationOf, original).
                addProperty(PROV.generatedAtTime, model.createTypedLiteral(commit.datetime().toString(), XSDDatatype.XSDdateTime));
            if (isAbsoluteURI(commit.authorName())) memento.addProperty(DCTerms.creator, model.createResource(commit.authorName()));

            timeMap.addProperty(PROV.hadMember, memento);
            // the commit list is filtered by path, so adjacent entries are adjacent revisions of this graph
            // (unlike git parents, which are repository-wide and usually did not touch the file)
            if (successor != null) successor.addProperty(PROV.wasRevisionOf, memento);
            successor = memento;
        }

        return model;
    }

    private static boolean isAbsoluteURI(String string)
    {
        if (string == null) return false;

        try
        {
            return new URI(string).isAbsolute();
        }
        catch (URISyntaxException ex)
        {
            return false;
        }
    }

    /**
     * Maps a graph URI to its repository file path.
     *
     * @param pathPrefix repository path prefix
     * @param base application base URI
     * @param graphURI graph URI
     * @return file path
     */
    public static String path(String pathPrefix, URI base, URI graphURI)
    {
        String relative = base.relativize(graphURI).getPath();
        if (relative.isEmpty()) relative = "root"; // the app base document itself
        if (relative.endsWith("/")) relative = relative.substring(0, relative.length() - 1);

        return pathPrefix + "/" + relative + ".nt";
    }

    /**
     * Serializes a model as N-Triples with sorted lines, so successive serializations
     * of the same graph are byte-identical and git diffs are minimal.
     *
     * @param model the model
     * @return sorted N-Triples bytes
     */
    public static byte[] toSortedNTriples(Model model)
    {
        return EntityTags.toSortedNTriples(model); // shared with the entity tag, which is a digest of exactly this
    }

    /**
     * Shuts down the background executor.
     */
    public void shutdown()
    {
        executor.shutdown();
    }

}
