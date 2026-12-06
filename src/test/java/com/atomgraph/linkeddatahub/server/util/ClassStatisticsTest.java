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
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import org.apache.jena.query.Dataset;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.QueryExecution;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.update.UpdateAction;
import org.apache.jena.update.UpdateFactory;
import org.apache.jena.vocabulary.RDF;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assumptions.assumeTrue;
import org.junit.jupiter.api.Test;

/**
 * The class counts the platform keeps per write against the ones the full recount makes: whatever sequence of writes
 * a store sees, applying each write's delta has to leave the statistics graph where <code>class-stats.ru</code> would.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ClassStatisticsTest
{

    private static final Resource PERSON = ResourceFactory.createResource("http://schema.org/Person");
    private static final Resource PLACE = ResourceFactory.createResource("http://schema.org/Place");
    private static final Resource ITEM = ResourceFactory.createResource("https://w3id.org/atomgraph/linkeddatahub/default#Item");

    /** A document graph typing its own resource and the given instances of a class */
    private static Model document(String uri, Resource cls, int instances)
    {
        Model model = ModelFactory.createDefaultModel();
        model.add(model.createResource(uri), RDF.type, ITEM);
        for (int i = 0; i < instances; i++) model.add(model.createResource(uri + "#" + i), RDF.type, cls);
        return model;
    }

    /** Writes a graph the way the platform does: replaces it, then applies the difference to the statistics */
    private static void write(Dataset dataset, String graph, Model after)
    {
        Model before = dataset.containsNamedModel(graph) ? ModelFactory.createDefaultModel().add(dataset.getNamedModel(graph)) : ModelFactory.createDefaultModel();
        if (after.isEmpty()) dataset.removeNamedModel(graph);
        else dataset.replaceNamedModel(graph, after);

        Map<Resource, Long> delta = ClassStatistics.delta(ClassStatistics.count(before), ClassStatistics.count(after));
        if (!delta.isEmpty()) UpdateAction.execute(ClassStatistics.update(delta), dataset);
    }

    /** The counts the statistics graph holds, per class */
    private static Map<Resource, Long> stored(Dataset dataset)
    {
        Map<Resource, Long> counts = new HashMap<>();
        Model statistics = dataset.getNamedModel(ClassStatistics.GRAPH_URI);
        statistics.listStatements(null, VoID._class, (Resource)null).forEach(stmt ->
            counts.put(stmt.getObject().asResource(), stmt.getSubject().getRequiredProperty(VoID.entities).getLong()));
        return counts;
    }

    /** The full recount, which lives outside the webapp tree: the image build compiles src/ alone, and skips these checks */
    private static final Path RECOUNT = Path.of("platform/class-stats.ru");

    /** The counts as the full recount leaves them, run on a copy */
    private static Map<Resource, Long> recounted(Dataset dataset) throws Exception
    {
        assumeTrue(Files.exists(RECOUNT), "platform/class-stats.ru is not in this build's tree");
        Dataset copy = DatasetFactory.create();
        dataset.listNames().forEachRemaining(name -> copy.addNamedModel(name, ModelFactory.createDefaultModel().add(dataset.getNamedModel(name))));
        UpdateAction.execute(UpdateFactory.read(RECOUNT.toString()), copy);
        return stored(copy);
    }

    @Test
    public void testCountSkipsBlankClasses()
    {
        Model model = document("https://localhost/doc/", PERSON, 2);
        model.add(model.createResource("https://localhost/doc/#x"), RDF.type, model.createResource());

        assertEquals(Map.of(ITEM, 1L, PERSON, 2L), ClassStatistics.count(model));
    }

    @Test
    public void testDeltaKeepsOnlyChanges()
    {
        assertEquals(Map.of(PERSON, -1L, PLACE, 3L), ClassStatistics.delta(Map.of(ITEM, 1L, PERSON, 2L), Map.of(ITEM, 1L, PERSON, 1L, PLACE, 3L)));
        assertTrue(ClassStatistics.delta(Map.of(ITEM, 1L), Map.of(ITEM, 1L)).isEmpty());
    }

    @Test
    public void testCreateReplaceAppendDelete() throws Exception
    {
        Dataset dataset = DatasetFactory.create();

        write(dataset, "https://localhost/a/", document("https://localhost/a/", PERSON, 3)); // PUT, new
        write(dataset, "https://localhost/b/", document("https://localhost/b/", PERSON, 2)); // PUT, new
        assertEquals(Map.of(ITEM, 2L, PERSON, 5L), stored(dataset));

        write(dataset, "https://localhost/a/", document("https://localhost/a/", PLACE, 1)); // PUT, replacing the class
        assertEquals(Map.of(ITEM, 2L, PERSON, 2L, PLACE, 1L), stored(dataset));

        Model appended = document("https://localhost/b/", PERSON, 2).add(document("https://localhost/b/", PLACE, 4)); // POST
        write(dataset, "https://localhost/b/", appended);
        assertEquals(Map.of(ITEM, 2L, PERSON, 2L, PLACE, 5L), stored(dataset));
        assertEquals(recounted(dataset), stored(dataset));

        write(dataset, "https://localhost/b/", ModelFactory.createDefaultModel()); // DELETE: Person reaches zero
        assertEquals(Map.of(ITEM, 1L, PLACE, 1L), stored(dataset));
        assertEquals(recounted(dataset), stored(dataset));

        // a partition that reached zero is gone whole, not left with a count of 0
        try (QueryExecution qe = QueryExecution.dataset(dataset).query("ASK { GRAPH ?g { ?p <" + VoID._class.getURI() + "> <" + PERSON.getURI() + "> } }").build())
        {
            assertTrue(!qe.execAsk());
        }
    }

    @Test
    public void testDeltaContinuesFromRecount() throws Exception
    {
        Dataset dataset = DatasetFactory.create();
        assumeTrue(Files.exists(RECOUNT), "platform/class-stats.ru is not in this build's tree");
        dataset.addNamedModel("https://localhost/a/", document("https://localhost/a/", PERSON, 3)); // loaded past the platform
        UpdateAction.execute(UpdateFactory.read(RECOUNT.toString()), dataset);
        assertEquals(Map.of(ITEM, 1L, PERSON, 3L), stored(dataset));

        write(dataset, "https://localhost/a/", document("https://localhost/a/", PERSON, 1));
        assertEquals(Map.of(ITEM, 1L, PERSON, 1L), stored(dataset));
        assertEquals(recounted(dataset), stored(dataset));
    }

}
