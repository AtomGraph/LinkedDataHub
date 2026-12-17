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
import java.io.OutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.util.Map;
import org.apache.jena.query.Dataset;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.QueryExecution;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFDataMgr;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

/**
 * The counts kept in a store's statistics file follow its writes: whatever sequence of creates, replaces, appends and
 * deletes a store sees, applying each write's delta has to leave the file where <code>class-stats.rq</code> would. And
 * the store itself is left with its documents only.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ClassStatisticsTest
{

    private static final Resource PERSON = ResourceFactory.createResource("http://schema.org/Person");
    private static final Resource PLACE = ResourceFactory.createResource("http://schema.org/Place");
    private static final Resource ITEM = ResourceFactory.createResource("https://w3id.org/atomgraph/linkeddatahub/default#Item");
    private static final String KEY = "end-user";

    /** The full recount, which lives outside the webapp tree: the image build compiles src/ alone, and skips these checks */
    private static final Path RECOUNT = Path.of("platform/class-stats.rq");

    @TempDir
    Path root;

    private ClassStatistics statistics;
    private Dataset dataset;

    @BeforeEach
    public void init()
    {
        statistics = new ClassStatistics(root);
        dataset = DatasetFactory.create();
    }

    /** A document graph typing its own resource and the given instances of a class */
    private static Model document(String uri, Resource cls, int instances)
    {
        Model model = ModelFactory.createDefaultModel();
        model.add(model.createResource(uri), RDF.type, ITEM);
        for (int i = 0; i < instances; i++) model.add(model.createResource(uri + "#" + i), RDF.type, cls);
        return model;
    }

    /** Writes a graph the way the platform does: replaces it, then applies the difference to the statistics */
    private void write(String graph, Model after) throws Exception
    {
        Model before = dataset.containsNamedModel(graph) ? ModelFactory.createDefaultModel().add(dataset.getNamedModel(graph)) : ModelFactory.createDefaultModel();
        if (after.isEmpty()) dataset.removeNamedModel(graph);
        else dataset.replaceNamedModel(graph, after);

        statistics.apply(KEY, ClassStatistics.delta(ClassStatistics.count(before), ClassStatistics.count(after)));
    }

    /** The counts as the full recount states them */
    private Map<Resource, Long> recounted() throws Exception
    {
        assumeTrue(Files.exists(RECOUNT), "platform/class-stats.rq is not in this build's tree");
        try (QueryExecution qe = QueryExecution.dataset(dataset).query(QueryFactory.read(RECOUNT.toString())).build())
        {
            return ClassStatistics.read(qe.execConstruct());
        }
    }

    /** Leaves the recount's result as the store's statistics file, as the count before the triplestore's start does */
    private void recount() throws Exception
    {
        assumeTrue(Files.exists(RECOUNT), "platform/class-stats.rq is not in this build's tree");
        Path file = root.resolve(KEY + ".ttl");
        FileTime previous = Files.exists(file) ? Files.getLastModifiedTime(file) : null;
        try (QueryExecution qe = QueryExecution.dataset(dataset).query(QueryFactory.read(RECOUNT.toString())).build();
            OutputStream out = Files.newOutputStream(file))
        {
            RDFDataMgr.write(out, qe.execConstruct(), Lang.TURTLE);
        }
        // a recount is never in the same instant of the file system's clock as the write before it
        if (previous != null && !Files.getLastModifiedTime(file).toInstant().isAfter(previous.toInstant()))
            Files.setLastModifiedTime(file, FileTime.from(previous.toInstant().plusSeconds(1)));
    }

    @Test
    public void testCountSkipsBlankClasses()
    {
        Model model = document("https://localhost/a/", PERSON, 2);
        model.add(model.createResource("https://localhost/a/#x"), RDF.type, model.createResource());
        assertEquals(Map.of(ITEM, 1L, PERSON, 2L), ClassStatistics.count(model));
    }

    @Test
    public void testDelta()
    {
        assertEquals(Map.of(PERSON, -1L, PLACE, 3L), ClassStatistics.delta(Map.of(ITEM, 1L, PERSON, 2L), Map.of(ITEM, 1L, PERSON, 1L, PLACE, 3L)));
        assertTrue(ClassStatistics.delta(Map.of(ITEM, 1L), Map.of(ITEM, 1L)).isEmpty());
    }

    @Test
    public void testKeyIsTheLastSegmentOfTheEndpointPath()
    {
        assertEquals("end-user", ClassStatistics.key("http://fuseki:3030/end-user/"));
        assertEquals("end-user", ClassStatistics.key("http://fuseki:3030/end-user"));
        assertEquals("northwind-traders.demo.end-user", ClassStatistics.key("http://fuseki:3030/northwind-traders.demo.end-user/"));
        assertEquals("sparql", ClassStatistics.key("https://example.org/sparql?default-graph-uri="));
        assertNull(ClassStatistics.key("http://fuseki:3030/"));
        assertNull(ClassStatistics.key("http://fuseki:3030/..")); // no file outside the root
        assertNull(ClassStatistics.key(null));
    }

    @Test
    public void testCreateReplaceAppendDelete() throws Exception
    {
        recount(); // an empty store, counted

        write("https://localhost/a/", document("https://localhost/a/", PERSON, 3)); // PUT, new
        write("https://localhost/b/", document("https://localhost/b/", PERSON, 2)); // PUT, new
        assertEquals(Map.of(ITEM, 2L, PERSON, 5L), statistics.get(KEY));

        write("https://localhost/a/", document("https://localhost/a/", PLACE, 1)); // PUT, replacing the class
        assertEquals(Map.of(ITEM, 2L, PERSON, 2L, PLACE, 1L), statistics.get(KEY));

        Model appended = document("https://localhost/b/", PERSON, 2).add(document("https://localhost/b/", PLACE, 4)); // POST
        write("https://localhost/b/", appended);
        assertEquals(Map.of(ITEM, 2L, PERSON, 2L, PLACE, 5L), statistics.get(KEY));
        assertEquals(recounted(), statistics.get(KEY));

        write("https://localhost/b/", ModelFactory.createDefaultModel()); // DELETE: Person reaches zero
        assertEquals(Map.of(ITEM, 1L, PLACE, 1L), statistics.get(KEY)); // and is gone, not left with a count of 0
        assertEquals(recounted(), statistics.get(KEY));

        // the counts are as they were written for a platform that starts later
        assertEquals(Map.of(ITEM, 1L, PLACE, 1L), new ClassStatistics(root).get(KEY));
    }

    @Test
    public void testTheStoreHoldsDocumentsOnly() throws Exception
    {
        recount();
        write("https://localhost/a/", document("https://localhost/a/", PERSON, 3));

        java.util.List<String> graphs = new java.util.ArrayList<>();
        dataset.listNames().forEachRemaining(graphs::add);
        assertEquals(java.util.List.of("https://localhost/a/"), graphs);
        assertTrue(dataset.getDefaultModel().isEmpty());
    }

    @Test
    public void testDeltaContinuesFromRecount() throws Exception
    {
        dataset.addNamedModel("https://localhost/a/", document("https://localhost/a/", PERSON, 3)); // loaded past the platform
        recount();
        assertEquals(Map.of(ITEM, 1L, PERSON, 3L), statistics.get(KEY));

        write("https://localhost/a/", document("https://localhost/a/", PERSON, 1));
        assertEquals(Map.of(ITEM, 1L, PERSON, 1L), statistics.get(KEY));
        assertEquals(recounted(), statistics.get(KEY));
    }

    @Test
    public void testRecountReplacesTheCountsOfARunningPlatform() throws Exception
    {
        recount();
        write("https://localhost/a/", document("https://localhost/a/", PERSON, 3));
        assertEquals(Map.of(ITEM, 1L, PERSON, 3L), statistics.get(KEY));

        // a bulk load past the platform, then the recount while the triplestore is down
        dataset.addNamedModel("https://localhost/b/", document("https://localhost/b/", PLACE, 7));
        recount();
        assertEquals(Map.of(ITEM, 2L, PERSON, 3L, PLACE, 7L), statistics.get(KEY));

        write("https://localhost/b/", ModelFactory.createDefaultModel());
        assertEquals(Map.of(ITEM, 1L, PERSON, 3L), statistics.get(KEY));
    }

    @Test
    public void testAStoreWithoutACountHasNone() throws Exception
    {
        // a difference is not applied to nothing: the counts would be those of the documents written since
        assertFalse(statistics.apply(KEY, Map.of(PERSON, 3L)));
        assertNull(statistics.get(KEY));
        assertFalse(Files.exists(root.resolve(KEY + ".ttl")));

        Resource described = ResourceFactory.createResource("https://localhost/.well-known/void#dataset");
        assertTrue(statistics.describe(KEY, described).isEmpty());

        // nor without a statistics root, or for a store whose endpoint names no file
        assertFalse(new ClassStatistics(null).apply(KEY, Map.of(PERSON, 3L)));
        assertFalse(statistics.apply(null, Map.of(PERSON, 3L)));
    }

    @Test
    public void testDescriptionStatesThePartitionsOfTheDataset() throws Exception
    {
        dataset.addNamedModel("https://localhost/a/", document("https://localhost/a/", PERSON, 3));
        recount();

        Resource described = ResourceFactory.createResource("https://localhost/.well-known/void#dataset");
        Model description = statistics.describe(KEY, described);
        assertEquals(2, description.listObjectsOfProperty(described, VoID.classPartition).toList().size());
        try (QueryExecution qe = QueryExecution.model(description).query("PREFIX void: <http://rdfs.org/ns/void#> SELECT ?count { <" + described + "> void:classPartition [ void:class <" + PERSON + "> ; void:entities ?count ] }").build())
        {
            assertEquals(3, qe.execSelect().next().getLiteral("count").getInt());
        }
    }

}
