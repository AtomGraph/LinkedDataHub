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

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import jakarta.json.Json;
import jakarta.json.JsonArrayBuilder;
import jakarta.json.JsonException;
import jakarta.json.JsonObject;
import jakarta.json.JsonObjectBuilder;
import jakarta.json.JsonValue;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.eclipse.jgit.api.Git;
import org.eclipse.jgit.api.LogCommand;
import org.eclipse.jgit.api.errors.GitAPIException;
import org.eclipse.jgit.dircache.DirCache;
import org.eclipse.jgit.dircache.DirCacheBuilder;
import org.eclipse.jgit.dircache.DirCacheEditor;
import org.eclipse.jgit.dircache.DirCacheEntry;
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

/**
 * The part of GitHub's REST API that LinkedDataHub's graph versioning calls, served over real git repositories.
 * <p>
 * Test tooling: it lets the HTTP suites version their writes without a token and without GitHub's rate limit. It
 * answers the requests <code>GitHubClient</code> sends, and the reads the suites make to check them, with GitHub's
 * paths, parameters, statuses and response fields:
 * <ul>
 *   <li><code>GET /repos/{owner}/{repo}/contents/{path}?ref=</code>, as JSON or, under
 *   <code>application/vnd.github.raw</code>, the file's bytes
 *   (<a href="https://docs.github.com/en/rest/repos/contents#get-repository-content">Get repository content</a>)</li>
 *   <li><code>PUT /repos/{owner}/{repo}/contents/{path}</code>
 *   (<a href="https://docs.github.com/en/rest/repos/contents#create-or-update-file-contents">Create or update file contents</a>)</li>
 *   <li><code>DELETE /repos/{owner}/{repo}/contents/{path}</code>
 *   (<a href="https://docs.github.com/en/rest/repos/contents#delete-a-file">Delete a file</a>)</li>
 *   <li><code>GET /repos/{owner}/{repo}/commits?sha=&amp;path=&amp;per_page=&amp;page=</code>
 *   (<a href="https://docs.github.com/en/rest/commits/commits#list-commits">List commits</a>)</li>
 *   <li><code>GET /repos/{owner}/{repo}/commits/{ref}</code>
 *   (<a href="https://docs.github.com/en/rest/commits/commits#get-a-commit">Get a commit</a>)</li>
 * </ul>
 * A write is a commit on the branch's head, taken with an optimistic lock on that head as GitHub takes it: the file's
 * blob SHA must be the one supplied (<code>409</code> when it is not, <code>422</code> when an existing file is
 * written without one), and a write that lost the race for the head to another answers <code>409</code> too, so the
 * client's conflict handling is exercised by concurrent writers the way GitHub exercises it.
 * <p>
 * Where it is not GitHub: a repository is made on first use, with an empty first commit on the default branch (as
 * GitHub makes a repository initialized with a README); no request is authenticated, and the
 * <code>Authorization</code> header is ignored; there is no rate limit; only the response fields above are served,
 * without the API's URL fields and user objects.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GitHubApiServer
{

    /** Media type of a file's bytes; GitHub also takes it with the <code>+json</code> suffix */
    public static final String RAW = "application/vnd.github.raw";
    /** Committer of the commits the API makes, as GitHub commits as the token's user */
    public static final PersonIdent COMMITTER_TEMPLATE = new PersonIdent("GitHub", "noreply@github.com");
    /** Default and maximum <code>per_page</code> of a commit listing */
    public static final int DEFAULT_PER_PAGE = 30, MAX_PER_PAGE = 100;

    private static final Pattern ROUTE = Pattern.compile("^/repos/([^/]+)/([^/]+)/(?:contents/(.+)|(commits)(?:/([^/]+))?)$");

    private final File dataDir;
    private final String defaultBranch;
    private final Map<String, Repository> repositories = new ConcurrentHashMap<>();
    private HttpServer server;

    /**
     * Constructs a server over a directory of bare repositories.
     *
     * @param dataDir directory that holds a bare repository per <code>owner/repo</code>
     * @param defaultBranch branch a repository is made with, and that a request naming none is on
     */
    public GitHubApiServer(File dataDir, String defaultBranch)
    {
        this.dataDir = dataDir;
        this.defaultBranch = defaultBranch;
    }

    /**
     * Starts the server with <code>PORT</code> (8080), <code>DATA_DIR</code> (a temporary directory) and
     * <code>DEFAULT_BRANCH</code> (<code>main</code>) from the environment.
     *
     * @param args unused
     * @throws IOException if the server cannot start
     */
    public static void main(String[] args) throws IOException
    {
        int port = Integer.parseInt(System.getenv().getOrDefault("PORT", "8080"));
        String dir = System.getenv("DATA_DIR");
        File dataDir = dir != null ? new File(dir) : java.nio.file.Files.createTempDirectory("github-api").toFile();
        GitHubApiServer api = new GitHubApiServer(dataDir, System.getenv().getOrDefault("DEFAULT_BRANCH", "main"));
        api.start(new InetSocketAddress(port));
        System.out.println("GitHub API test server on port " + api.getPort() + ", repositories in " + dataDir);
    }

    /**
     * Starts serving. Requests are served concurrently, as GitHub serves them.
     *
     * @param address address to listen on
     * @throws IOException if the server cannot bind
     */
    public void start(InetSocketAddress address) throws IOException
    {
        server = HttpServer.create(address, 0);
        server.createContext("/", this::handle);
        server.setExecutor(Executors.newFixedThreadPool(16));
        server.start();
    }

    /** Stops serving and closes the repositories. */
    public void stop()
    {
        server.stop(0);
        ((java.util.concurrent.ExecutorService)server.getExecutor()).shutdownNow();
        repositories.values().forEach(Repository::close);
    }

    /**
     * Returns the port the server listens on.
     *
     * @return port
     */
    public int getPort()
    {
        return server.getAddress().getPort();
    }

    private void handle(HttpExchange exchange) throws IOException
    {
        try (exchange)
        {
            Matcher route = ROUTE.matcher(exchange.getRequestURI().getPath()); // decoded: a path's slashes are its own
            if (!route.matches())
            {
                notFound(exchange);
                return;
            }

            Repository repo = repository(route.group(1), route.group(2));
            Map<String, String> query = query(exchange.getRequestURI().getRawQuery());
            String method = exchange.getRequestMethod();

            if (route.group(3) != null)
                switch (method)
                {
                    case "GET" -> getContent(exchange, repo, route.group(3), query);
                    case "PUT" -> putContent(exchange, repo, route.group(3), body(exchange));
                    case "DELETE" -> deleteContent(exchange, repo, route.group(3), body(exchange));
                    default -> respond(exchange, 405, message("Method Not Allowed"));
                }
            else if (!method.equals("GET")) respond(exchange, 405, message("Method Not Allowed"));
            else if (route.group(5) != null) getCommit(exchange, repo, route.group(5));
            else listCommits(exchange, repo, query);
        }
        catch (RuntimeException | IOException | GitAPIException ex)
        {
            ex.printStackTrace();
            respond(exchange, 500, message("Server Error"));
        }
    }

    /** The repository at <code>owner/repo</code>, made with an empty first commit on the default branch if it is new. */
    private Repository repository(String owner, String name) throws IOException
    {
        String key = owner + "/" + name;
        Repository existing = repositories.get(key);
        if (existing != null) return existing;

        synchronized (repositories)
        {
            existing = repositories.get(key);
            if (existing != null) return existing;

            File dir = new File(new File(dataDir, owner), name + ".git");
            Repository repo = new FileRepositoryBuilder().setGitDir(dir).setBare().build();
            if (!dir.exists())
            {
                repo.create(true);
                RefUpdate head = repo.updateRef(Constants.HEAD);
                head.link(Constants.R_HEADS + defaultBranch);
                try (ObjectInserter inserter = repo.newObjectInserter())
                {
                    ObjectId tree = inserter.insert(Constants.OBJ_TREE, new byte[0]);
                    PersonIdent committer = committer();
                    CommitBuilder commit = new CommitBuilder();
                    commit.setTreeId(tree);
                    commit.setAuthor(committer);
                    commit.setCommitter(committer);
                    commit.setMessage("Initial commit");
                    ObjectId id = inserter.insert(commit);
                    inserter.flush();
                    RefUpdate branch = repo.updateRef(Constants.R_HEADS + defaultBranch);
                    branch.setExpectedOldObjectId(ObjectId.zeroId());
                    branch.setNewObjectId(id);
                    branch.update();
                }
            }
            repositories.put(key, repo);
            return repo;
        }
    }

    /** The commit a ref (a branch, a tag or a commit SHA) names, or null if it names none. */
    private static ObjectId commit(Repository repo, String ref) throws IOException
    {
        try
        {
            return repo.resolve(ref + "^{commit}");
        }
        catch (org.eclipse.jgit.errors.RevisionSyntaxException | org.eclipse.jgit.errors.MissingObjectException | org.eclipse.jgit.errors.IncorrectObjectTypeException ex)
        {
            return null;
        }
    }

    // contents

    private void getContent(HttpExchange exchange, Repository repo, String path, Map<String, String> query) throws IOException
    {
        String ref = query.getOrDefault("ref", defaultBranch);
        ObjectId commitId = commit(repo, ref);
        if (commitId == null)
        {
            respond(exchange, 404, message("No commit found for the ref " + ref));
            return;
        }

        try (RevWalk walk = new RevWalk(repo))
        {
            RevCommit commit = walk.parseCommit(commitId);
            try (TreeWalk tree = TreeWalk.forPath(repo, path, commit.getTree()))
            {
                if (tree == null)
                {
                    notFound(exchange);
                    return;
                }

                ObjectId id = tree.getObjectId(0);
                if (tree.getFileMode(0) == FileMode.TREE)
                {
                    JsonArrayBuilder entries = Json.createArrayBuilder();
                    tree.enterSubtree();
                    while (tree.next())
                        entries.add(Json.createObjectBuilder().
                            add("type", tree.getFileMode(0) == FileMode.TREE ? "dir" : "file").
                            add("name", tree.getNameString()).
                            add("path", tree.getPathString()).
                            add("sha", tree.getObjectId(0).name()));
                    respond(exchange, 200, entries.build());
                    return;
                }

                byte[] bytes = repo.open(id, Constants.OBJ_BLOB).getBytes();
                String accept = exchange.getRequestHeaders().getFirst("Accept");
                if (accept != null && accept.contains(RAW))
                {
                    exchange.getResponseHeaders().set("Content-Type", RAW + "; charset=utf-8");
                    exchange.sendResponseHeaders(200, bytes.length == 0 ? -1 : bytes.length);
                    try (OutputStream out = exchange.getResponseBody())
                    {
                        out.write(bytes);
                    }
                    return;
                }

                respond(exchange, 200, Json.createObjectBuilder().
                    add("type", "file").
                    add("encoding", "base64").
                    add("size", bytes.length).
                    add("name", path.substring(path.lastIndexOf('/') + 1)).
                    add("path", path).
                    add("content", Base64.getMimeEncoder(60, "\n".getBytes(StandardCharsets.US_ASCII)).encodeToString(bytes) + "\n").
                    add("sha", id.name()).
                    build());
            }
        }
    }

    private void putContent(HttpExchange exchange, Repository repo, String path, JsonObject body) throws IOException
    {
        if (body == null || !body.containsKey("message") || !body.containsKey("content"))
        {
            respond(exchange, 422, message("Invalid request.\n\n\"message\" and \"content\" are required."));
            return;
        }

        byte[] content;
        try
        {
            content = Base64.getMimeDecoder().decode(body.getString("content"));
        }
        catch (IllegalArgumentException ex)
        {
            respond(exchange, 422, message("content is not valid Base64"));
            return;
        }

        write(exchange, repo, path, body, content);
    }

    private void deleteContent(HttpExchange exchange, Repository repo, String path, JsonObject body) throws IOException
    {
        if (body == null || !body.containsKey("message") || !body.containsKey("sha"))
        {
            respond(exchange, 422, message("Invalid request.\n\n\"message\" and \"sha\" are required."));
            return;
        }

        write(exchange, repo, path, body, null);
    }

    /**
     * Commits a file's new content, or its deletion when the content is null, on the branch's head: the file must be
     * at the SHA the request supplies, and the head must still be where it was read when the commit is recorded.
     */
    private void write(HttpExchange exchange, Repository repo, String path, JsonObject body, byte[] content) throws IOException
    {
        String branch = body.getString("branch", defaultBranch);
        Ref ref = repo.exactRef(Constants.R_HEADS + branch);
        if (ref == null)
        {
            respond(exchange, 404, message("Branch " + branch + " not found"));
            return;
        }

        ObjectId head = ref.getObjectId();
        try (RevWalk walk = new RevWalk(repo); ObjectInserter inserter = repo.newObjectInserter())
        {
            RevCommit parent = walk.parseCommit(head);
            ObjectId existing;
            try (TreeWalk tree = TreeWalk.forPath(repo, path, parent.getTree()))
            {
                existing = tree != null ? tree.getObjectId(0) : null;
            }
            String sha = body.containsKey("sha") && body.get("sha").getValueType() == JsonValue.ValueType.STRING ? body.getString("sha") : null;

            if (content == null && existing == null)
            {
                notFound(exchange);
                return;
            }
            if (existing != null && sha == null)
            {
                respond(exchange, 422, message("Invalid request.\n\n\"sha\" wasn't supplied."));
                return;
            }
            if (sha != null && (existing == null || !existing.name().equals(sha)))
            {
                respond(exchange, 409, message(path + " does not match " + sha));
                return;
            }

            // the head's tree, with the one path changed
            DirCache index = DirCache.newInCore();
            DirCacheBuilder builder = index.builder();
            try (ObjectReader reader = repo.newObjectReader())
            {
                builder.addTree(new byte[0], DirCacheEntry.STAGE_0, reader, parent.getTree());
            }
            builder.finish();
            DirCacheEditor editor = index.editor();
            ObjectId blob = null;
            if (content != null)
            {
                ObjectId id = inserter.insert(Constants.OBJ_BLOB, content);
                blob = id;
                editor.add(new DirCacheEditor.PathEdit(path)
                {
                    @Override
                    public void apply(DirCacheEntry entry)
                    {
                        entry.setFileMode(FileMode.REGULAR_FILE);
                        entry.setObjectId(id);
                    }
                });
            }
            else editor.add(new DirCacheEditor.DeletePath(path));
            editor.finish();

            PersonIdent committer = committer();
            JsonObject author = body.containsKey("author") ? body.getJsonObject("author") : null;
            CommitBuilder commit = new CommitBuilder();
            commit.setTreeId(index.writeTree(inserter));
            commit.setParentId(head);
            commit.setAuthor(author != null ?
                new PersonIdent(author.getString("name"), author.getString("email"), committer.getWhenAsInstant(), ZoneOffset.UTC) :
                committer);
            commit.setCommitter(committer);
            commit.setMessage(body.getString("message"));
            ObjectId commitId = inserter.insert(commit);
            inserter.flush();

            // the optimistic lock on the branch head: a write that committed on it since this one read it wins
            RefUpdate update = repo.updateRef(Constants.R_HEADS + branch);
            update.setExpectedOldObjectId(head);
            update.setNewObjectId(commitId);
            RefUpdate.Result result = update.update(walk);
            if (result != RefUpdate.Result.FAST_FORWARD && result != RefUpdate.Result.FORCED && result != RefUpdate.Result.NEW)
            {
                ObjectId now = repo.resolve(Constants.R_HEADS + branch);
                respond(exchange, 409, message("refs/heads/" + branch + " is at " + (now != null ? now.name() : "") + " but expected " + head.name()));
                return;
            }

            JsonObjectBuilder response = Json.createObjectBuilder();
            if (blob != null)
                response.add("content", Json.createObjectBuilder().
                    add("type", "file").
                    add("name", path.substring(path.lastIndexOf('/') + 1)).
                    add("path", path).
                    add("size", content.length).
                    add("sha", blob.name()));
            else response.add("content", JsonValue.NULL);
            response.add("commit", commitObject(walk.parseCommit(commitId), true));

            respond(exchange, content != null && existing == null ? 201 : 200, response.build());
        }
    }

    // commits

    private void listCommits(HttpExchange exchange, Repository repo, Map<String, String> query) throws IOException, GitAPIException
    {
        String start = query.getOrDefault("sha", defaultBranch);
        ObjectId id = commit(repo, start);
        if (id == null)
        {
            respond(exchange, 404, message("No commit found for SHA: " + start));
            return;
        }

        int perPage = Math.min(Math.max(Integer.parseInt(query.getOrDefault("per_page", String.valueOf(DEFAULT_PER_PAGE))), 1), MAX_PER_PAGE);
        int page = Math.max(Integer.parseInt(query.getOrDefault("page", "1")), 1);

        LogCommand log = Git.wrap(repo).log().add(id).setSkip((page - 1) * perPage).setMaxCount(perPage);
        if (query.containsKey("path")) log.addPath(query.get("path")); // the commits that changed the path, its deletion included

        JsonArrayBuilder commits = Json.createArrayBuilder();
        for (RevCommit commit : log.call()) commits.add(commitResource(commit));
        respond(exchange, 200, commits.build());
    }

    private void getCommit(HttpExchange exchange, Repository repo, String ref) throws IOException
    {
        ObjectId id = commit(repo, ref);
        if (id == null)
        {
            respond(exchange, 422, message("No commit found for SHA: " + ref));
            return;
        }

        try (RevWalk walk = new RevWalk(repo))
        {
            respond(exchange, 200, commitResource(walk.parseCommit(id)));
        }
    }

    /** A commit as the commits endpoints serve it: the SHA, the git commit and the parents. */
    private JsonObject commitResource(RevCommit commit)
    {
        return Json.createObjectBuilder().
            add("sha", commit.name()).
            add("commit", commitObject(commit, false)).
            add("parents", parents(commit)).
            build();
    }

    /** The git commit as GitHub describes it: author, committer, message and tree, and with the SHA and parents where the contents endpoints serve it. */
    private JsonObject commitObject(RevCommit commit, boolean withShaAndParents)
    {
        JsonObjectBuilder builder = Json.createObjectBuilder();
        if (withShaAndParents) builder.add("sha", commit.name());
        builder.add("author", person(commit.getAuthorIdent())).
            add("committer", person(commit.getCommitterIdent())).
            add("message", commit.getFullMessage()).
            add("tree", Json.createObjectBuilder().add("sha", commit.getTree().name()));
        if (withShaAndParents) builder.add("parents", parents(commit));
        return builder.build();
    }

    private JsonArrayBuilder parents(RevCommit commit)
    {
        JsonArrayBuilder parents = Json.createArrayBuilder();
        for (RevCommit parent : commit.getParents()) parents.add(Json.createObjectBuilder().add("sha", parent.name()));
        return parents;
    }

    /** A person with the ISO 8601 UTC datetime to the second, as GitHub dates commits. */
    private JsonObject person(PersonIdent person)
    {
        return Json.createObjectBuilder().
            add("name", person.getName()).
            add("email", person.getEmailAddress()).
            add("date", person.getWhenAsInstant().truncatedTo(ChronoUnit.SECONDS).toString()).
            build();
    }

    private PersonIdent committer()
    {
        return new PersonIdent(COMMITTER_TEMPLATE.getName(), COMMITTER_TEMPLATE.getEmailAddress(), Instant.now().truncatedTo(ChronoUnit.SECONDS), ZoneOffset.UTC);
    }

    // HTTP

    private static JsonObject body(HttpExchange exchange) throws IOException
    {
        try (InputStream in = exchange.getRequestBody())
        {
            byte[] bytes = in.readAllBytes();
            if (bytes.length == 0) return null;
            return Json.createReader(new ByteArrayInputStream(bytes)).readObject();
        }
        catch (JsonException | IllegalStateException ex)
        {
            return null;
        }
    }

    private static Map<String, String> query(String raw)
    {
        Map<String, String> params = new HashMap<>();
        if (raw == null) return params;

        for (String pair : raw.split("&"))
        {
            int eq = pair.indexOf('=');
            if (eq < 0) params.put(URLDecoder.decode(pair, StandardCharsets.UTF_8), "");
            else params.put(URLDecoder.decode(pair.substring(0, eq), StandardCharsets.UTF_8), URLDecoder.decode(pair.substring(eq + 1), StandardCharsets.UTF_8));
        }
        return params;
    }

    private static JsonObject message(String message)
    {
        return Json.createObjectBuilder().add("message", message).build();
    }

    private static void notFound(HttpExchange exchange) throws IOException
    {
        respond(exchange, 404, message("Not Found"));
    }

    private static void respond(HttpExchange exchange, int status, JsonValue json) throws IOException
    {
        byte[] bytes = json.toString().getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream out = exchange.getResponseBody())
        {
            out.write(bytes);
        }
    }

}
