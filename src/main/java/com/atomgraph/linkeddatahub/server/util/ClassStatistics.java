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

import com.atomgraph.linkeddatahub.vocabulary.VoID;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.FileTime;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFDataMgr;
import org.apache.jena.vocabulary.RDF;

/**
 * The instances per class of a store, which the drawer's class list ranks by. Counting them live means reading every
 * <code>rdf:type</code> quad, past the query timeout on a large store, so the counts are kept: one file per store,
 * outside the store, as VoID class partitions in Turtle (<code>[] void:class C ; void:entities n</code>). The store
 * holds documents and nothing of the platform's own, so no query has to step around a graph of counts.
 * <p>
 * A file is named after its store, <code>{@link #key(String) key}.ttl</code> under the statistics root. It starts as the
 * count of the whole store (<code>platform/class-stats.rq</code>): made straight on the store's files before the
 * triplestore starts, which also repairs a write that went past the platform (<code>platform/class-stats.sh</code>), or
 * asked of the endpoint after seeding (<code>platform/entrypoint.sh</code>). A write through the graph store then
 * applies the difference it made to its one graph ({@link #delta(Map, Map)}, {@link #apply(String, Map)}).
 * <p>
 * A store without a file has no counts: a difference is not applied to nothing, which would make counts of the
 * documents written since and pass them for the store's. The description then has no class partitions.
 * <p>
 * The file is read again when it has changed on disk, which is how a recount reaches a running platform: the recount
 * replaces the file while the triplestore is down, when no write goes through.
 * <p>
 * The unit is a type quad: a resource typed in several graphs counts once per graph, as the recount counts it. Only IRI
 * classes are counted.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ClassStatistics
{

    /** The names a store's file can have: no path of its own */
    private static final Pattern KEY = Pattern.compile("[\\p{L}\\p{N}._-]+");

    private final Path root;
    private final Map<String, Counts> stores = new HashMap<>();

    /** A store's counts as last read or written, with the file's modification time then */
    private record Counts(Map<Resource, Long> perClass, FileTime modified) {}

    /**
     * Constructs the statistics kept under a folder.
     *
     * @param root the statistics root, or null if none is configured: no store has counts then
     */
    public ClassStatistics(Path root)
    {
        this.root = root;
    }

    /**
     * Returns the name a store's counts are kept under: the last segment of its SPARQL endpoint's path, which for a
     * Fuseki dataset is the dataset's name, the one the recount before the triplestore's start names the file by.
     *
     * @param endpointURI the store's SPARQL endpoint
     * @return the name, or null if the endpoint gives none that can name a file
     */
    public static String key(String endpointURI)
    {
        if (endpointURI == null) return null;

        String path = URI.create(endpointURI).getPath();
        if (path == null) return null;
        path = path.replaceAll("/+$", "");
        String key = path.substring(path.lastIndexOf('/') + 1);
        return KEY.matcher(key).matches() && !key.startsWith(".") ? key : null;
    }

    /**
     * Counts the type statements of a graph per class.
     *
     * @param model the graph
     * @return the number of resources typed with each IRI class
     */
    public static Map<Resource, Long> count(Model model)
    {
        if (model == null) return Map.of();

        return model.listStatements(null, RDF.type, (Resource)null).toList().stream().
            filter(stmt -> stmt.getObject().isURIResource()).
            collect(Collectors.groupingBy(stmt -> stmt.getObject().asResource(), HashMap::new, Collectors.counting()));
    }

    /**
     * Returns what a write changed in the counts of its graph.
     *
     * @param before counts of the graph before the write
     * @param after counts of the graph after it
     * @return the classes whose count changed, with the change
     */
    public static Map<Resource, Long> delta(Map<Resource, Long> before, Map<Resource, Long> after)
    {
        if (before == null) throw new IllegalArgumentException("Counts before cannot be null");
        if (after == null) throw new IllegalArgumentException("Counts after cannot be null");

        Set<Resource> classes = new HashSet<>(before.keySet());
        classes.addAll(after.keySet());

        Map<Resource, Long> delta = new LinkedHashMap<>();
        for (Resource cls : classes)
        {
            long change = after.getOrDefault(cls, 0L) - before.getOrDefault(cls, 0L);
            if (change != 0) delta.put(cls, change);
        }
        return delta;
    }

    /**
     * Reads counts from class partitions.
     *
     * @param model class partitions
     * @return the count per class
     */
    public static Map<Resource, Long> read(Model model)
    {
        Map<Resource, Long> counts = new HashMap<>();
        model.listStatements(null, VoID._class, (Resource)null).forEach(stmt ->
        {
            if (stmt.getObject().isURIResource() && stmt.getSubject().hasProperty(VoID.entities))
                counts.put(stmt.getObject().asResource(), stmt.getSubject().getProperty(VoID.entities).getLong());
        });
        return counts;
    }

    /**
     * Writes counts as class partitions.
     *
     * @param counts the count per class
     * @return class partitions
     */
    public static Model write(Map<Resource, Long> counts)
    {
        Model model = ModelFactory.createDefaultModel();
        counts.forEach((cls, count) -> model.createResource().
            addProperty(VoID._class, cls).
            addLiteral(VoID.entities, model.createTypedLiteral(java.math.BigInteger.valueOf(count))));
        return model;
    }

    /**
     * Returns a store's counts.
     *
     * @param key the store's name ({@link #key(String)})
     * @return the count per class, or null if the store has no counts
     * @throws IOException if the file cannot be read
     */
    public synchronized Map<Resource, Long> get(String key) throws IOException
    {
        Counts counts = load(key);
        return counts == null ? null : Map.copyOf(counts.perClass());
    }

    /**
     * Applies a difference to a store's counts: each class's count changes by its delta, and a class that reaches zero
     * is gone. A store without counts is left without.
     *
     * @param key the store's name ({@link #key(String)})
     * @param delta the change per class
     * @return true if the counts changed
     * @throws IOException if the file cannot be read or written
     */
    public synchronized boolean apply(String key, Map<Resource, Long> delta) throws IOException
    {
        if (delta == null) throw new IllegalArgumentException("Delta cannot be null");
        if (delta.isEmpty()) return false;

        Counts counts = load(key);
        if (counts == null) return false;

        Map<Resource, Long> perClass = new HashMap<>(counts.perClass());
        delta.forEach((cls, change) -> perClass.merge(cls, change, Long::sum));
        perClass.values().removeIf(count -> count <= 0);

        // written beside the file and moved over it, so that a reader never finds half of it
        Path file = file(key), temp = Files.createTempFile(file.getParent(), key, ".tmp");
        try
        {
            try (OutputStream out = Files.newOutputStream(temp))
            {
                RDFDataMgr.write(out, write(perClass), Lang.TURTLE);
            }
            // a temporary file is its owner's alone, and the counts are for whoever reads the folder
            if (Files.getFileStore(temp).supportsFileAttributeView("posix"))
                Files.setPosixFilePermissions(temp, java.nio.file.attribute.PosixFilePermissions.fromString("rw-r--r--"));
            Files.move(temp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        }
        finally
        {
            Files.deleteIfExists(temp);
        }

        stores.put(key, new Counts(perClass, Files.getLastModifiedTime(file)));
        return true;
    }

    /**
     * Returns a store's class partitions as the public description of a dataset states them.
     *
     * @param key the store's name ({@link #key(String)})
     * @param dataset the dataset the description is of
     * @return the partitions, none for a store without counts
     * @throws IOException if the file cannot be read
     */
    public Model describe(String key, Resource dataset) throws IOException
    {
        if (dataset == null) throw new IllegalArgumentException("Dataset cannot be null");

        Model description = ModelFactory.createDefaultModel();
        Map<Resource, Long> counts = get(key);
        if (counts != null)
        {
            Model partitions = write(counts);
            partitions.listSubjectsWithProperty(VoID._class).forEach(partition -> description.add(dataset, VoID.classPartition, partition));
            description.add(partitions);
        }
        return description;
    }

    /**
     * Returns a store's counts as its file has them now: from memory while the file is as this object left or last
     * found it, read again otherwise.
     *
     * @param key the store's name
     * @return the counts, or null if the store has none
     * @throws IOException if the file cannot be read
     */
    private Counts load(String key) throws IOException
    {
        Path file = file(key);
        if (file == null || !Files.isRegularFile(file))
        {
            stores.remove(key);
            return null;
        }

        FileTime modified = Files.getLastModifiedTime(file);
        Counts counts = stores.get(key);
        if (counts == null || !counts.modified().equals(modified))
        {
            Model model = ModelFactory.createDefaultModel();
            try (InputStream in = Files.newInputStream(file))
            {
                RDFDataMgr.read(model, in, Lang.TURTLE);
            }
            counts = new Counts(read(model), modified);
            stores.put(key, counts);
        }
        return counts;
    }

    /**
     * Returns the file a store's counts are kept in.
     *
     * @param key the store's name
     * @return the file, or null without a statistics root or a name
     */
    private Path file(String key)
    {
        if (getRoot() == null || key == null || !KEY.matcher(key).matches() || key.startsWith(".")) return null;

        return getRoot().resolve(key + ".ttl");
    }

    /**
     * Returns the folder the counts are kept under.
     *
     * @return the statistics root, or null
     */
    public Path getRoot()
    {
        return root;
    }

}
