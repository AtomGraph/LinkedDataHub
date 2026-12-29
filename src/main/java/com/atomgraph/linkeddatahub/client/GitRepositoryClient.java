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

import java.time.Instant;
import java.util.List;
import java.util.Optional;

/**
 * A branch of a git repository that graph versioning writes files to and reads their history from.
 * Implemented by the GitHub REST API client and by a client of a bare repository on the local file system; the
 * versioning service above it is the same for both. Commit SHAs are git's, so a version id is the same whichever
 * host holds the repository.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see GitHubClient
 * @see LocalGitClient
 */
public interface GitRepositoryClient
{

    /** Author email used on commits (the author name carries the agent's WebID) */
    String AUTHOR_EMAIL = "noreply@linkeddatahub.invalid";

    /**
     * Result of a file commit: the commit SHA, the file's new blob SHA and the commit's committer datetime.
     *
     * @param commitSha commit SHA
     * @param blobSha the file's blob SHA
     * @param datetime committer datetime, or null if the host did not tell it
     */
    record Commit(String commitSha, String blobSha, Instant datetime)
    {

        /**
         * Constructs a commit result without a datetime.
         *
         * @param commitSha commit SHA
         * @param blobSha the file's blob SHA
         */
        public Commit(String commitSha, String blobSha)
        {
            this(commitSha, blobSha, null);
        }

    }

    /**
     * A commit in a file's history.
     *
     * @param sha commit SHA
     * @param datetime author datetime
     * @param authorName author name (the agent's WebID)
     */
    record CommitInfo(String sha, Instant datetime, String authorName) { }

    /**
     * Creates or updates a file on the branch.
     *
     * @param path file path within the repository
     * @param content file content
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     * @return commit and blob SHAs
     */
    Commit putFile(String path, byte[] content, String message, String authorName);

    /**
     * Creates or updates a file on the branch, as {@link #putFile(String, byte[], String, String)} does, by a caller
     * that knows the blob SHA the file has: the one its own last commit of the path returned ({@link Commit#blobSha()}).
     * The SHA is a hint that saves a client the read of the file's SHA from its host; the file written is the same
     * either way, and a SHA that turns out not to be the file's is read again by the client, not an error. A client
     * that reads its repository at no cost ignores it, as this default does.
     *
     * @param path file path within the repository
     * @param content file content
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     * @param knownSha blob SHA the file is known to have, or null when it is not known
     * @return the commit that was created
     */
    default Commit putFile(String path, byte[] content, String message, String authorName, String knownSha)
    {
        return putFile(path, content, message, authorName);
    }

    /**
     * Creates a file on the branch, by a caller that knows the branch has no file at the path: the graph it holds was
     * just created. As with {@link #putFile(String, byte[], String, String, String)}, that is a hint: a file there after
     * all is replaced, as {@link #putFile(String, byte[], String, String)} would. This default ignores it.
     *
     * @param path file path within the repository
     * @param content file content
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     * @return the commit that was created
     */
    default Commit createFile(String path, byte[] content, String message, String authorName)
    {
        return putFile(path, content, message, authorName);
    }

    /**
     * Deletes a file from the branch. A no-op if the file does not exist.
     *
     * @param path file path within the repository
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     */
    void deleteFile(String path, String message, String authorName);

    /**
     * Retrieves file content at a given commit.
     *
     * @param path file path within the repository
     * @param ref commit SHA, possibly abbreviated
     * @return file content, or empty if not found at that commit
     */
    Optional<byte[]> getFileAtCommit(String path, String ref);

    /**
     * Lists the commits that touched a file on the branch, most recent first.
     *
     * @param path file path within the repository
     * @return commit list, empty if the file has no history
     */
    List<CommitInfo> listCommits(String path);

    /**
     * Returns the most recent commit that touched a file on the branch.
     *
     * @param path file path within the repository
     * @return the most recent commit, or empty if the file has no history
     * @throws RuntimeException if the repository cannot be read
     */
    Optional<CommitInfo> getLatestCommit(String path);

    /**
     * Returns the committer datetime of a commit.
     *
     * @param sha commit SHA, possibly abbreviated
     * @return commit datetime, or empty if the commit is not found
     */
    Optional<Instant> getCommitDate(String sha);

    /**
     * Identifies the repository among the ones versioning writes to: two clients of one repository have the same id.
     * Commits to one branch of one repository are made one at a time.
     *
     * @return repository id
     */
    String getRepositoryId();

    /**
     * Returns the branch that commits are made on.
     *
     * @return branch name
     */
    String getBranch();

}
