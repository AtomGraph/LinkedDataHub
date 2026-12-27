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

import jakarta.json.Json;
import jakarta.json.JsonArray;
import jakarta.json.JsonObject;
import jakarta.json.JsonObjectBuilder;
import jakarta.json.JsonValue;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.client.Invocation;
import jakarta.ws.rs.client.WebTarget;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Optional;
import java.util.function.Supplier;
import org.glassfish.jersey.client.ClientProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * GitHub REST API client for graph versioning.
 * Wraps the Contents and Commits endpoints used to mirror named graphs as files in a repository.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://docs.github.com/en/rest/repos/contents">GitHub Contents API</a>
 */
public class GitHubClient
{

    private static final Logger log = LoggerFactory.getLogger(GitHubClient.class);

    /** Default GitHub API base URI */
    public static final URI API_BASE = URI.create("https://api.github.com");
    /** GitHub API JSON media type */
    public static final String GITHUB_JSON = "application/vnd.github+json";
    /** GitHub API raw content media type */
    public static final String GITHUB_RAW = "application/vnd.github.raw+json";
    /** Author email used on commits (the author name carries the agent's WebID) */
    public static final String AUTHOR_EMAIL = "noreply@linkeddatahub.invalid";
    /** Maximum retries on rate-limited requests */
    public static final int MAX_RETRIES = 2;
    /** Longest wait for a spent quota to be reset (<code>x-ratelimit-reset</code>) before retrying; a reset further off fails the request at once */
    public static final long MAX_RATE_LIMIT_RESET_WAIT_SECONDS = 5;
    /** Maximum retries on requests GitHub fails to serve (a <code>5xx</code> response) */
    public static final int MAX_SERVER_ERROR_RETRIES = 3;
    /** Delay before the first retry of a request GitHub failed to serve, multiplied by the attempt number on subsequent ones */
    public static final long SERVER_ERROR_RETRY_DELAY_MILLIS = 1000;
    /** Maximum retries on conflicting writes */
    public static final int MAX_CONFLICT_RETRIES = 3;
    /** Status of a write the host cannot apply to the file it holds (the Contents API's answer to a missing or wrong blob SHA) */
    public static final int UNPROCESSABLE_CONTENT = 422;
    /** Delay before the first conflict retry, multiplied by the attempt number on subsequent ones */
    public static final long CONFLICT_RETRY_DELAY_MILLIS = 200;
    /** Commits requested per page when walking a file's history */
    public static final int COMMITS_PER_PAGE = 100;
    /** Maximum history pages retrieved, bounding the API calls a single TimeMap request can make */
    public static final int MAX_COMMIT_PAGES = 10;

    private final WebTarget endpoint;
    private final String authorization;
    private final String owner, repo, branch;

    /**
     * Result of a file commit: the commit SHA, the file's new blob SHA and the commit's committer datetime.
     *
     * @param commitSha commit SHA
     * @param blobSha the file's blob SHA
     * @param datetime committer datetime, or null if the response did not carry it
     */
    public record Commit(String commitSha, String blobSha, Instant datetime)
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
     * Constructs a client for one repository branch.
     *
     * @param client HTTP client (must perform standard TLS server verification)
     * @param apiBase API base URI (<code>https://api.github.com</code> in production, overridable for tests)
     * @param token access token
     * @param owner repository owner
     * @param repo repository name
     * @param branch branch name
     */
    public GitHubClient(Client client, URI apiBase, String token, String owner, String repo, String branch)
    {
        this.endpoint = client.target(apiBase);
        this.authorization = "Bearer " + token;
        this.owner = owner;
        this.repo = repo;
        this.branch = branch;
    }

    /**
     * Creates or updates a file on the branch.
     * The current blob SHA is fetched first, as the Contents API requires it for updates (optimistic locking);
     * a conflicting write is retried with a re-read SHA, up to {@link #MAX_CONFLICT_RETRIES} times.
     *
     * @param path file path within the repository
     * @param content file content
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     * @return commit and blob SHAs
     */
    public Commit putFile(String path, byte[] content, String message, String authorName)
    {
        return putFile(path, content, message, authorName, null);
    }

    /**
     * Creates or updates a file on the branch, as {@link #putFile(String, byte[], String, String)} does, by a caller
     * that knows the blob SHA the file has: the one its own last commit of the path returned ({@link Commit#blobSha()}).
     * The first attempt then sends that SHA without asking the host for it, which saves a request for every write and
     * does not depend on the host's reading catching up with a commit made a moment before. If the host refuses the
     * write as conflicting (409) or as not matching the file it holds (422: no SHA for a file that exists, or a SHA
     * that is not the file's), the SHA is read from the host and the write sent again.
     *
     * @param path file path within the repository
     * @param content file content
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     * @param knownSha blob SHA the file is known to have, or null when it is not known
     * @return the commit that was created
     */
    public Commit putFile(String path, byte[] content, String message, String authorName, String knownSha)
    {
        return putFile(path, content, message, authorName, knownSha, false);
    }

    /**
     * Creates a file on the branch, by a caller that knows the branch has no file at the path: the graph it holds
     * was just created. The first attempt sends no blob SHA and does not ask the host for one, which saves a request
     * for every file created. If the host refuses the write because a file is there after all (422), or as
     * conflicting (409), the SHA is read from the host and the write sent again, as
     * {@link #putFile(String, byte[], String, String, String)} does for a SHA that is not the file's.
     *
     * @param path file path within the repository
     * @param content file content
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     * @return the commit that was created
     */
    public Commit createFile(String path, byte[] content, String message, String authorName)
    {
        return putFile(path, content, message, authorName, null, true);
    }

    private Commit putFile(String path, byte[] content, String message, String authorName, String knownSha, boolean knownAbsent)
    {
        for (int attempt = 0; ; attempt++)
        {
            // re-probed on every retry: a refusal means the SHA sent is not the file's, or that there is a file
            Optional<String> sha = attempt == 0 && knownSha != null ? Optional.of(knownSha) :
                attempt == 0 && knownAbsent ? Optional.empty() : getFileSha(path);

            JsonObjectBuilder builder = Json.createObjectBuilder().
                add("message", message).
                add("content", Base64.getEncoder().encodeToString(content)).
                add("branch", branch).
                add("author", author(authorName));
            sha.ifPresent(s -> builder.add("sha", s));
            JsonObject json = builder.build(); // built once: a builder yields its object only to the first build()

            try (Response response = invoke(() -> contents(path).
                    request(GITHUB_JSON).
                    header(HttpHeaders.AUTHORIZATION, authorization).
                    buildPut(Entity.entity(json, MediaType.APPLICATION_JSON_TYPE))))
            {
                if (response.getStatus() == Response.Status.OK.getStatusCode() || response.getStatus() == Response.Status.CREATED.getStatusCode())
                {
                    JsonObject result = response.readEntity(JsonObject.class);
                    JsonObject commit = result.getJsonObject("commit");
                    // the committer date, which is what getCommitDate() reads and a Memento's Memento-Datetime is
                    Instant datetime = commit.containsKey("committer") && commit.getJsonObject("committer").containsKey("date") ?
                        Instant.parse(commit.getJsonObject("committer").getString("date")) : null;
                    return new Commit(commit.getString("sha"), result.getJsonObject("content").getString("sha"), datetime);
                }

                // 422: the SHA sent is not the file's, or none was sent for a file that exists - the host's reading of
                // a file lags behind a commit made a moment before, so a probe right after a create can miss it
                if ((response.getStatus() == Response.Status.CONFLICT.getStatusCode() || response.getStatus() == UNPROCESSABLE_CONTENT) &&
                        attempt < MAX_CONFLICT_RETRIES)
                {
                    backOff(attempt, path);
                    continue;
                }

                String reason = response.hasEntity() ? response.readEntity(String.class) : "";
                throw new RuntimeException("GitHub commit of '" + path + "' to " + owner + "/" + repo + " failed with status " + response.getStatus() +
                    (reason.isBlank() ? "" : ": " + reason));
            }
        }
    }

    /**
     * Deletes a file from the branch. A no-op if the file does not exist.
     * A conflicting write is retried with a re-read SHA, up to {@link #MAX_CONFLICT_RETRIES} times.
     *
     * @param path file path within the repository
     * @param message commit message
     * @param authorName commit author name (the agent's WebID)
     */
    public void deleteFile(String path, String message, String authorName)
    {
        for (int attempt = 0; ; attempt++)
        {
            Optional<String> sha = getFileSha(path); // re-probed on every attempt: a conflict means this SHA has moved
            if (sha.isEmpty())
            {
                if (log.isDebugEnabled()) log.debug("File '{}' not found in {}/{}, nothing to delete", path, owner, repo);
                return;
            }

            JsonObject json = Json.createObjectBuilder().
                add("message", message).
                add("sha", sha.get()).
                add("branch", branch).
                add("author", author(authorName)).
                build();

            try (Response response = invoke(() -> contents(path).
                    request(GITHUB_JSON).
                    property(ClientProperties.SUPPRESS_HTTP_COMPLIANCE_VALIDATION, true). // the Contents API requires a body on DELETE
                    header(HttpHeaders.AUTHORIZATION, authorization).
                    build("DELETE", Entity.entity(json, MediaType.APPLICATION_JSON_TYPE))))
            {
                if (response.getStatus() == Response.Status.OK.getStatusCode()) return;

                if (response.getStatus() == Response.Status.CONFLICT.getStatusCode() && attempt < MAX_CONFLICT_RETRIES)
                {
                    backOff(attempt, path);
                    continue;
                }

                throw new RuntimeException("GitHub deletion of '" + path + "' from " + owner + "/" + repo + " failed with status " + response.getStatus());
            }
        }
    }

    /**
     * Retrieves raw file content at a given commit.
     *
     * @param path file path within the repository
     * @param ref commit SHA (or any git ref)
     * @return file content, or empty if not found at that ref
     */
    public Optional<byte[]> getFileAtCommit(String path, String ref)
    {
        try (Response response = invoke(() -> contents(path).queryParam("ref", ref).
                request(GITHUB_RAW).
                header(HttpHeaders.AUTHORIZATION, authorization).
                buildGet()))
        {
            if (response.getStatus() == Response.Status.OK.getStatusCode()) return Optional.of(response.readEntity(byte[].class));
            if (response.getStatus() == Response.Status.NOT_FOUND.getStatusCode()) return Optional.empty();

            throw new RuntimeException("GitHub retrieval of '" + path + "' at '" + ref + "' from " + owner + "/" + repo + " failed with status " + response.getStatus());
        }
    }

    /** A commit in a file's history: SHA, datetime, author name */
    public record CommitInfo(String sha, Instant datetime, String authorName) { }

    /**
     * Lists commits that touched a file on the branch, most recent first.
     * Pages through the history so the result is the file's complete history, up to
     * {@link #MAX_COMMIT_PAGES} pages.
     *
     * @param path file path within the repository
     * @return commit list, empty if the file has no history
     */
    public List<CommitInfo> listCommits(String path)
    {
        List<CommitInfo> commits = new ArrayList<>();

        for (int page = 1; page <= MAX_COMMIT_PAGES; page++)
        {
            final int currentPage = page;
            try (Response response = invoke(() -> endpoint.path("repos/{owner}/{repo}/commits").
                    queryParam("path", path).
                    queryParam("sha", branch).
                    queryParam("per_page", COMMITS_PER_PAGE).
                    queryParam("page", currentPage).
                    resolveTemplate("owner", owner).resolveTemplate("repo", repo).
                    request(GITHUB_JSON).
                    header(HttpHeaders.AUTHORIZATION, authorization).
                    buildGet()))
            {
                if (response.getStatus() != Response.Status.OK.getStatusCode()) return commits;

                JsonArray array = response.readEntity(JsonArray.class);
                for (JsonValue value : array)
                {
                    JsonObject commit = value.asJsonObject();
                    JsonObject author = commit.getJsonObject("commit").getJsonObject("author");
                    commits.add(new CommitInfo(commit.getString("sha"), Instant.parse(author.getString("date")), author.getString("name")));
                }

                if (array.size() < COMMITS_PER_PAGE) return commits; // last page
            }
        }

        // the history is longer than we retrieve, so the oldest commit returned is not the file's first
        if (log.isWarnEnabled()) log.warn("History of '{}' in {}/{} exceeds {} commits, TimeMap is truncated to the most recent ones",
            path, owner, repo, MAX_COMMIT_PAGES * COMMITS_PER_PAGE);

        return commits;
    }

    /**
     * Returns the most recent commit that touched a file on the branch, with one request rather than the file's whole
     * history. Unlike {@link #listCommits(String)}, a failed request is not taken for a file without commits.
     *
     * @param path file path within the repository
     * @return the most recent commit, or empty if the file has no history
     * @throws RuntimeException if the request fails
     */
    public Optional<CommitInfo> getLatestCommit(String path)
    {
        try (Response response = invoke(() -> endpoint.path("repos/{owner}/{repo}/commits").
                queryParam("path", path).
                queryParam("sha", branch).
                queryParam("per_page", 1).
                resolveTemplate("owner", owner).resolveTemplate("repo", repo).
                request(GITHUB_JSON).
                header(HttpHeaders.AUTHORIZATION, authorization).
                buildGet()))
        {
            if (response.getStatus() != Response.Status.OK.getStatusCode())
                throw new RuntimeException("GitHub listing of the commits of '" + path + "' in " + owner + "/" + repo + " failed with status " + response.getStatus());

            JsonArray array = response.readEntity(JsonArray.class);
            if (array.isEmpty()) return Optional.empty();

            JsonObject commit = array.get(0).asJsonObject();
            JsonObject author = commit.getJsonObject("commit").getJsonObject("author");
            return Optional.of(new CommitInfo(commit.getString("sha"), Instant.parse(author.getString("date")), author.getString("name")));
        }
    }

    /**
     * Returns the committer datetime of a commit.
     *
     * @param sha commit SHA
     * @return commit datetime, or empty if the commit is not found
     */
    public Optional<Instant> getCommitDate(String sha)
    {
        try (Response response = invoke(() -> endpoint.path("repos/{owner}/{repo}/commits/{sha}").
                resolveTemplate("owner", owner).resolveTemplate("repo", repo).resolveTemplate("sha", sha).
                request(GITHUB_JSON).
                header(HttpHeaders.AUTHORIZATION, authorization).
                buildGet()))
        {
            if (response.getStatus() != Response.Status.OK.getStatusCode()) return Optional.empty();

            JsonObject result = response.readEntity(JsonObject.class);
            String date = result.getJsonObject("commit").getJsonObject("committer").getString("date");
            return Optional.of(Instant.parse(date));
        }
    }

    /**
     * Returns the current blob SHA of a file on the branch.
     *
     * @param path file path within the repository
     * @return blob SHA, or empty if the file does not exist
     */
    public Optional<String> getFileSha(String path)
    {
        try (Response response = invoke(() -> contents(path).queryParam("ref", branch).
                request(GITHUB_JSON).
                header(HttpHeaders.AUTHORIZATION, authorization).
                buildGet()))
        {
            if (response.getStatus() == Response.Status.OK.getStatusCode()) return Optional.of(response.readEntity(JsonObject.class).getString("sha"));

            return Optional.empty();
        }
    }

    /**
     * Returns the repository owner.
     *
     * @return owner name
     */
    public String getOwner()
    {
        return owner;
    }

    /**
     * Returns the repository name.
     *
     * @return repository name
     */
    public String getRepo()
    {
        return repo;
    }

    /**
     * Returns the branch that commits are made on.
     *
     * @return branch name
     */
    public String getBranch()
    {
        return branch;
    }

    private WebTarget contents(String path)
    {
        return endpoint.path("repos/{owner}/{repo}/contents/{path}").
            resolveTemplate("owner", owner).
            resolveTemplate("repo", repo).
            resolveTemplate("path", path, false); // do not encode slashes in the path
    }

    private JsonObject author(String name)
    {
        return Json.createObjectBuilder().add("name", name).add("email", AUTHOR_EMAIL).build();
    }

    /**
     * Invokes a request, retrying a bounded number of times when GitHub rate-limits it (429, or 403 with <code>Retry-After</code>),
     * unless the quota is spent until a reset too far off to wait for (see {@link #retryAfter(Response)}), and when GitHub fails to serve it (a <code>5xx</code> response, which is the server's fault and usually passes).
     * A write that GitHub applied before failing to answer is sent again with the SHA it has replaced, which GitHub
     * answers with a conflict: the caller's conflict handling then re-reads the SHA.
     */
    private Response invoke(Supplier<Invocation> invocation)
    {
        Response response = invocation.get().invoke();

        for (int rateLimited = 0, serverErrors = 0; ; )
        {
            long delayMillis;
            if (isRateLimited(response) && rateLimited < MAX_RETRIES)
            {
                Optional<Long> retryAfter = retryAfter(response);
                if (retryAfter.isEmpty())
                {
                    if (log.isWarnEnabled()) log.warn("GitHub rate limit of {}/{} spent until {}, not retrying", owner, repo, response.getHeaderString("x-ratelimit-reset"));
                    return response;
                }
                delayMillis = retryAfter.get() * 1000;
                rateLimited++;
                if (log.isWarnEnabled()) log.warn("GitHub rate limit hit on {}/{}, retrying after {}s", owner, repo, delayMillis / 1000);
            }
            else if (isServerError(response) && serverErrors < MAX_SERVER_ERROR_RETRIES)
            {
                delayMillis = serverErrorRetryDelayMillis * ++serverErrors;
                if (log.isWarnEnabled()) log.warn("GitHub answered {} on {}/{}, retrying after {}ms", response.getStatus(), owner, repo, delayMillis);
            }
            else return response;

            response.close();
            try
            {
                Thread.sleep(delayMillis);
            }
            catch (InterruptedException ex)
            {
                Thread.currentThread().interrupt();
                throw new RuntimeException(ex);
            }

            response = invocation.get().invoke();
        }
    }

    private boolean isServerError(Response response)
    {
        return response.getStatusInfo().getFamily() == Response.Status.Family.SERVER_ERROR;
    }

    /** Delay before the first retry of a request GitHub failed to serve; a test shortens it */
    long serverErrorRetryDelayMillis = SERVER_ERROR_RETRY_DELAY_MILLIS;

    private boolean isRateLimited(Response response)
    {
        if (response.getStatus() == 429) return true;

        return response.getStatus() == Response.Status.FORBIDDEN.getStatusCode() &&
            (response.getHeaderString("Retry-After") != null || "0".equals(response.getHeaderString("x-ratelimit-remaining")));
    }

    /**
     * Sleeps before retrying a write that conflicted, backing off linearly to give the competing writer time to finish.
     */
    private void backOff(int attempt, String path)
    {
        if (log.isWarnEnabled()) log.warn("Conflicting write of '{}' to {}/{} on branch '{}', retrying", path, owner, repo, branch);

        try
        {
            Thread.sleep(CONFLICT_RETRY_DELAY_MILLIS * (attempt + 1));
        }
        catch (InterruptedException ex)
        {
            Thread.currentThread().interrupt();
            throw new RuntimeException(ex);
        }
    }

    /**
     * Returns how long to wait before retrying a rate-limited request: the <code>Retry-After</code> GitHub sent (a
     * secondary rate limit), or, when the quota is spent (<code>x-ratelimit-remaining: 0</code>), the time until
     * <code>x-ratelimit-reset</code>, as GitHub asks not to retry before then. A reset further off than
     * {@link #MAX_RATE_LIMIT_RESET_WAIT_SECONDS} is not waited for: the primary quota resets hourly, so a retry
     * seconds later is refused again, and the wait would hold up the request it serves - a document's GET waits for
     * its Memento link, and a WebID document read for authentication would time out.
     *
     * @param response rate-limited response
     * @return seconds to wait, or empty if the request is not to be retried
     */
    private Optional<Long> retryAfter(Response response)
    {
        String retryAfter = response.getHeaderString("Retry-After");
        if (retryAfter != null)
            try
            {
                return Optional.of(Math.min(Long.parseLong(retryAfter), 60));
            }
            catch (NumberFormatException ex) { }

        String reset = response.getHeaderString("x-ratelimit-reset");
        if ("0".equals(response.getHeaderString("x-ratelimit-remaining")) && reset != null)
            try
            {
                long seconds = Math.max(Long.parseLong(reset) - Instant.now().getEpochSecond(), 0) + 1; // the reset second itself may still be refused
                if (seconds > MAX_RATE_LIMIT_RESET_WAIT_SECONDS) return Optional.empty();
                return Optional.of(seconds);
            }
            catch (NumberFormatException ex) { }

        return Optional.of(5L);
    }

}
