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

import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;
import org.eclipse.jgit.dircache.DirCache;
import org.eclipse.jgit.dircache.DirCacheBuilder;
import org.eclipse.jgit.dircache.DirCacheEditor;
import org.eclipse.jgit.dircache.DirCacheEntry;
import org.eclipse.jgit.errors.IncorrectObjectTypeException;
import org.eclipse.jgit.errors.MissingObjectException;
import org.eclipse.jgit.lib.AbbreviatedObjectId;
import org.eclipse.jgit.lib.CommitBuilder;
import org.eclipse.jgit.lib.Constants;
import org.eclipse.jgit.lib.FileMode;
import org.eclipse.jgit.lib.ObjectId;
import org.eclipse.jgit.lib.ObjectInserter;
import org.eclipse.jgit.lib.ObjectReader;
import org.eclipse.jgit.lib.PersonIdent;
import org.eclipse.jgit.lib.Ref;
import org.eclipse.jgit.lib.RefUpdate;
import org.eclipse.jgit.lib.Repository;
import org.eclipse.jgit.revwalk.RevCommit;
import org.eclipse.jgit.revwalk.RevWalk;
import org.eclipse.jgit.storage.file.FileRepositoryBuilder;
import org.eclipse.jgit.treewalk.TreeWalk;
import org.eclipse.jgit.treewalk.filter.AndTreeFilter;
import org.eclipse.jgit.treewalk.filter.PathFilter;
import org.eclipse.jgit.treewalk.filter.TreeFilter;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Graph versioning into a bare git repository on the platform's own file system, with JGit.
 * It needs no host and no credentials, and makes no network request: a commit is written into the repository's object
 * database and the branch is moved to it. Commits are the ones git would make, so the repository can be cloned,
 * pushed and read with plain git tooling, and its commit SHAs are version ids as GitHub's are.
 * The repository is created, bare, when it does not exist yet.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LocalGitClient implements GitRepositoryClient
{

    private static final Logger log = LoggerFactory.getLogger(LocalGitClient.class);

    /** Maximum retries of a commit whose branch moved while it was made */
    public static final int MAX_CONFLICT_RETRIES = 3;
    /** Maximum commits listed in a file's history, as many as the GitHub client retrieves */
    public static final int MAX_COMMITS = GitHubClient.COMMITS_PER_PAGE * GitHubClient.MAX_COMMIT_PAGES;

    private static final Pattern HEX_SHA = Pattern.compile("[0-9a-f]{4,40}");
    // one repository object per directory: clients of one repository (dataspaces sharing it, a client built again from a
    // changed description) share its caches rather than opening it again
    private static final Map<Path, Repository> REPOSITORIES = new ConcurrentHashMap<>();
    // commits to one repository are made one at a time in this process: a branch is moved only from the head it was read
    // at, so two concurrent commits would race it. The check of the head stays, for a writer outside the process
    private static final Map<Path, Object> LOCKS = new ConcurrentHashMap<>();

    private final Path directory;
    private final Repository repository;
    private final Object lock;
    private final String branch, ref;

    /**
     * Constructs a client for one branch of a bare repository, creating the repository when the directory holds none.
     *
     * @param directory the bare repository's directory
     * @param branch branch name
     * @throws UncheckedIOException if the repository cannot be opened or created
     */
    public LocalGitClient(Path directory, String branch)
    {
        if (directory == null) throw new IllegalArgumentException("Repository directory cannot be null");
        if (branch == null) throw new IllegalArgumentException("Branch cannot be null");
        if (!Repository.isValidRefName(Constants.R_HEADS + branch)) throw new IllegalArgumentException("'" + branch + "' is not a valid branch name");

        this.directory = directory.toAbsolutePath().normalize();
        this.branch = branch;
        this.ref = Constants.R_HEADS + branch;
        this.repository = REPOSITORIES.computeIfAbsent(this.directory, dir -> open(dir, branch));
        this.lock = LOCKS.computeIfAbsent(this.directory, dir -> new Object());
    }

    private static Repository open(Path directory, String branch)
    {
        try
        {
            Repository repository = new FileRepositoryBuilder().setGitDir(directory.toFile()).setBare().build();
            if (!repository.getObjectDatabase().exists())
            {
                Files.createDirectories(directory);
                repository.create(true);
                // HEAD names the branch versioning writes to, so that plain git shows it without naming it
                repository.updateRef(Constants.HEAD).link(Constants.R_HEADS + branch);
                if (log.isInfoEnabled()) log.info("Created bare versioning repository at {}", directory);
            }
            return repository;
        }
        catch (IOException ex)
        {
            throw new UncheckedIOException("Cannot open the versioning repository at " + directory, ex);
        }
    }

    @Override
    public Commit putFile(String path, byte[] content, String message, String authorName)
    {
        synchronized (lock)
        {
            return put(path, content, message, authorName);
        }
    }

    private Commit put(String path, byte[] content, String message, String authorName)
    {
        try
        {
            for (int attempt = 0; ; attempt++)
            {
                ObjectId head = head();
                try (ObjectInserter inserter = repository.newObjectInserter())
                {
                    ObjectId blob = inserter.insert(Constants.OBJ_BLOB, content);
                    DirCache index = index(head);
                    DirCacheEditor editor = index.editor();
                    editor.add(new DirCacheEditor.PathEdit(path)
                    {
                        @Override
                        public void apply(DirCacheEntry entry)
                        {
                            entry.setFileMode(FileMode.REGULAR_FILE);
                            entry.setObjectId(blob);
                        }
                    });
                    editor.finish();

                    Instant datetime = Instant.now().truncatedTo(ChronoUnit.SECONDS); // what git records
                    Optional<ObjectId> commit = commit(inserter, head, index.writeTree(inserter), message, authorName, datetime);
                    if (commit.isPresent()) return new Commit(commit.get().name(), blob.name(), datetime);
                }

                if (attempt >= MAX_CONFLICT_RETRIES) throw new IllegalStateException("Branch '" + branch + "' of " + directory + " kept moving while '" + path + "' was committed");
                if (log.isWarnEnabled()) log.warn("Branch '{}' of {} moved while '{}' was committed, retrying", branch, directory, path);
            }
        }
        catch (IOException ex)
        {
            throw new UncheckedIOException("Commit of '" + path + "' to " + directory + " failed", ex);
        }
    }

    @Override
    public void deleteFile(String path, String message, String authorName)
    {
        synchronized (lock)
        {
            delete(path, message, authorName);
        }
    }

    private void delete(String path, String message, String authorName)
    {
        try
        {
            for (int attempt = 0; ; attempt++)
            {
                ObjectId head = head();
                if (head == null || !exists(head, path))
                {
                    if (log.isDebugEnabled()) log.debug("File '{}' not found in {}, nothing to delete", path, directory);
                    return;
                }

                try (ObjectInserter inserter = repository.newObjectInserter())
                {
                    DirCache index = index(head);
                    DirCacheEditor editor = index.editor();
                    editor.add(new DirCacheEditor.DeletePath(path));
                    editor.finish();

                    Instant datetime = Instant.now().truncatedTo(ChronoUnit.SECONDS);
                    if (commit(inserter, head, index.writeTree(inserter), message, authorName, datetime).isPresent()) return;
                }

                if (attempt >= MAX_CONFLICT_RETRIES) throw new IllegalStateException("Branch '" + branch + "' of " + directory + " kept moving while '" + path + "' was deleted");
                if (log.isWarnEnabled()) log.warn("Branch '{}' of {} moved while '{}' was deleted, retrying", branch, directory, path);
            }
        }
        catch (IOException ex)
        {
            throw new UncheckedIOException("Deletion of '" + path + "' from " + directory + " failed", ex);
        }
    }

    @Override
    public Optional<byte[]> getFileAtCommit(String path, String sha)
    {
        try (RevWalk walk = new RevWalk(repository))
        {
            Optional<RevCommit> commit = parseCommit(walk, sha);
            if (commit.isEmpty()) return Optional.empty();

            try (TreeWalk tree = TreeWalk.forPath(walk.getObjectReader(), path, commit.get().getTree()))
            {
                if (tree == null) return Optional.empty();
                if (!FileMode.REGULAR_FILE.equals(tree.getFileMode(0))) return Optional.empty(); // a directory at the path is no file

                try (InputStream stream = walk.getObjectReader().open(tree.getObjectId(0), Constants.OBJ_BLOB).openStream())
                {
                    return Optional.of(stream.readAllBytes());
                }
            }
        }
        catch (IOException ex)
        {
            throw new UncheckedIOException("Retrieval of '" + path + "' at '" + sha + "' from " + directory + " failed", ex);
        }
    }

    @Override
    public List<CommitInfo> listCommits(String path)
    {
        return history(path, MAX_COMMITS);
    }

    @Override
    public Optional<CommitInfo> getLatestCommit(String path)
    {
        return history(path, 1).stream().findFirst();
    }

    @Override
    public Optional<Instant> getCommitDate(String sha)
    {
        try (RevWalk walk = new RevWalk(repository))
        {
            return parseCommit(walk, sha).map(commit -> commit.getCommitterIdent().getWhenAsInstant());
        }
        catch (IOException ex)
        {
            throw new UncheckedIOException("Reading commit '" + sha + "' of " + directory + " failed", ex);
        }
    }

    /**
     * Identifies the repository by its directory.
     *
     * @return the repository's absolute directory path
     */
    @Override
    public String getRepositoryId()
    {
        return directory.toString();
    }

    @Override
    public String getBranch()
    {
        return branch;
    }

    /**
     * The commits on the branch that changed a file, most recent first: the history <code>git log -- path</code> shows.
     */
    private List<CommitInfo> history(String path, int limit)
    {
        List<CommitInfo> commits = new ArrayList<>();

        try (RevWalk walk = new RevWalk(repository))
        {
            ObjectId head = head();
            if (head == null) return commits;

            walk.markStart(walk.parseCommit(head));
            walk.setTreeFilter(AndTreeFilter.create(PathFilter.create(path), TreeFilter.ANY_DIFF));
            for (RevCommit commit : walk)
            {
                if (commits.size() == limit)
                {
                    if (limit > 1 && log.isWarnEnabled()) log.warn("History of '{}' in {} exceeds {} commits, TimeMap is truncated to the most recent ones", path, directory, limit);
                    break;
                }

                PersonIdent author = commit.getAuthorIdent();
                commits.add(new CommitInfo(commit.name(), author.getWhenAsInstant(), author.getName()));
            }

            return commits;
        }
        catch (IOException ex)
        {
            throw new UncheckedIOException("Listing the commits of '" + path + "' in " + directory + " failed", ex);
        }
    }

    /** The branch's head commit, or null before the first commit. */
    private ObjectId head() throws IOException
    {
        Ref head = repository.exactRef(ref);
        return head != null ? head.getObjectId() : null;
    }

    /** An index holding the tree of a commit, or an empty one for none. */
    private DirCache index(ObjectId commit) throws IOException
    {
        DirCache index = DirCache.newInCore();
        if (commit == null) return index;

        try (RevWalk walk = new RevWalk(repository))
        {
            DirCacheBuilder builder = index.builder();
            builder.addTree(new byte[0], DirCacheEntry.STAGE_0, walk.getObjectReader(), walk.parseCommit(commit).getTree());
            builder.finish();
        }
        return index;
    }

    private boolean exists(ObjectId commit, String path) throws IOException
    {
        try (RevWalk walk = new RevWalk(repository);
            TreeWalk tree = TreeWalk.forPath(walk.getObjectReader(), path, walk.parseCommit(commit).getTree()))
        {
            return tree != null;
        }
    }

    /**
     * Writes a commit of a tree on the branch head and moves the branch to it, unless the branch moved since the head
     * was read.
     *
     * @return the commit, or empty if the branch moved and the commit was not made
     */
    private Optional<ObjectId> commit(ObjectInserter inserter, ObjectId head, ObjectId tree, String message, String authorName, Instant datetime) throws IOException
    {
        PersonIdent ident = new PersonIdent(authorName, AUTHOR_EMAIL, datetime, ZoneOffset.UTC);
        CommitBuilder builder = new CommitBuilder();
        builder.setTreeId(tree);
        if (head != null) builder.setParentId(head);
        builder.setAuthor(ident);
        builder.setCommitter(ident);
        builder.setMessage(message);
        ObjectId commit = inserter.insert(builder);
        inserter.flush();

        RefUpdate update = repository.updateRef(ref);
        update.setNewObjectId(commit);
        update.setExpectedOldObjectId(head != null ? head : ObjectId.zeroId());
        update.setRefLogMessage("commit: " + message, false);
        RefUpdate.Result result = update.update();

        return switch (result)
        {
            case NEW, FAST_FORWARD, FORCED -> Optional.of(commit);
            case LOCK_FAILURE, REJECTED -> Optional.empty();
            default -> throw new IOException("Moving branch '" + branch + "' of " + directory + " failed: " + result);
        };
    }

    /** A commit named by its full or abbreviated SHA; nothing else (no branch, no revision expression) names one here. */
    private Optional<RevCommit> parseCommit(RevWalk walk, String sha) throws IOException
    {
        if (sha == null || !HEX_SHA.matcher(sha).matches()) return Optional.empty();

        ObjectReader reader = walk.getObjectReader();
        Collection<ObjectId> ids = reader.resolve(AbbreviatedObjectId.fromString(sha));
        if (ids.size() != 1) return Optional.empty(); // unknown, or ambiguous

        try
        {
            return Optional.of(walk.parseCommit(ids.iterator().next()));
        }
        catch (MissingObjectException | IncorrectObjectTypeException ex)
        {
            return Optional.empty(); // not a commit
        }
    }

}
