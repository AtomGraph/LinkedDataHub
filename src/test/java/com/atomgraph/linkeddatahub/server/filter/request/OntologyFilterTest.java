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
package com.atomgraph.linkeddatahub.server.filter.request;

import com.atomgraph.client.util.jena.PrefixGraphRepository;
import java.net.URI;
import java.util.List;
import java.util.Map;
import org.apache.jena.graph.Graph;
import org.apache.jena.graph.Node;
import org.apache.jena.graph.NodeFactory;
import org.apache.jena.graph.Triple;
import org.apache.jena.ontapi.UnionGraph;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.vocabulary.OWL;
import org.apache.jena.vocabulary.RDF;
import org.apache.jena.vocabulary.RDFS;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

/**
 * Characterization tests for {@link OntologyFilter#addDocumentModel}, which caches an imported graph
 * under a SECONDARY key: the fragment-stripped document URI. Pins the dual-key caching behavior
 * retained from the legacy implementation.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class OntologyFilterTest
{

    /** An import URI with a fragment is also cached under its fragment-stripped document URI. */
    @Test
    public void testAddDocumentModelCachesUnderStrippedDocumentURI()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        String importURI = "http://example.org/onto#";
        String docURI = "http://example.org/onto";

        Graph imported = ModelFactory.createDefaultModel().getGraph();
        repository.put(importURI, imported);

        OntologyFilter.addDocumentModel(repository, importURI);

        assertTrue(repository.isCached(docURI), "import graph should be cached under the document URI");
        assertSame(imported, repository.get(docURI));
    }

    /** If the document URI is mapped to a different location, the secondary cache write is skipped. */
    @Test
    public void testAddDocumentModelSkipsWhenDocumentURIMapped()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        String importURI = "http://example.org/mapped#";
        String docURI = "http://example.org/mapped";

        repository.addLocationMapping(docURI, "file:elsewhere.ttl"); // resolve(docURI) != docURI -> skip
        repository.put(importURI, ModelFactory.createDefaultModel().getGraph());

        OntologyFilter.addDocumentModel(repository, importURI);

        assertFalse(repository.isCached(docURI), "mapped document URI should not be cached as a secondary key");
    }

    /**
     * A package descriptor may name the ontology's document (ns/) while the ontology inside is ns/#. The
     * two URIs resolve to two graphs with the same ontology name; importing the declared name keeps the
     * second one out of the closure.
     */
    @Test
    public void testPackageImportUsesDeclaredOntologyIRI()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        repository.put(APP, ontology(APP));
        repository.put("http://example.org/pkg/ns/", ontology("http://example.org/pkg/ns/#", LABELLED));
        repository.put("http://example.org/pkg/ns/#", ontology("http://example.org/pkg/ns/#", LABELLED)); // a separate load of the same document

        UnionGraph union = OntologyFilter.loadOntology(repository, APP, List.of(URI.create("http://example.org/pkg/ns/")));

        assertTrue(union.contains(LABELLED), "package ontology should be in the closure");
    }

    /** A package ontology that breaks the closure is left out of it, and the application ontology still loads. */
    @Test
    public void testCollidingPackageFallsBackToApplicationOntology()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        Graph app = ontology(APP);
        repository.put(APP, app);
        Graph pkg = ontology("http://example.org/pkg#", LABELLED);
        pkg.add(Triple.create(uri("http://example.org/pkg#"), OWL.imports.asNode(), uri("http://example.org/alias")));
        repository.put("http://example.org/pkg#", pkg);
        repository.put("http://example.org/alias", ontology("http://example.org/pkg#")); // another graph with the package's name

        UnionGraph union = OntologyFilter.loadOntology(repository, APP, List.of(URI.create("http://example.org/pkg#")));

        assertTrue(union.contains(uri(APP), RDF.type.asNode(), OWL.Ontology.asNode()), "application ontology should load");
        assertFalse(union.contains(LABELLED), "the colliding package should be left out");
        assertFalse(app.contains(uri(APP), OWL.imports.asNode(), uri("http://example.org/pkg#")), "the package import should be retracted");
    }

    /**
     * A document imported by its location may declare an ontology of another name. ontapi reconciles the
     * importer by adding an import of the declared name, and that write must stay with the closure: in the
     * shared graph, the next closure would resolve the declared name into a second graph of that name
     * (here, the placeholder for an unresolvable one) and fail to load.
     */
    @Test
    public void testClosureLeavesSharedGraphsUnchanged()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        String upload = "http://example.org/uploads/abc";
        Graph app = ontology(APP);
        app.add(Triple.create(uri(APP), OWL.imports.asNode(), uri(upload)));
        repository.put(APP, app);
        repository.put(upload, ontology("http://example.org/test#", LABELLED)); // the name does not dereference to the document

        OntologyFilter.loadOntology(repository, APP);

        assertEquals(List.of(uri(upload)), app.find(uri(APP), OWL.imports.asNode(), Node.ANY).mapWith(Triple::getObject).toList(), "the shared graph should keep only its own import");

        UnionGraph union = OntologyFilter.loadOntology(repository, APP); // a rebuild over the same cache

        assertTrue(union.contains(LABELLED), "the imported document should be in the rebuilt closure");
    }

    /**
     * The closure says which ontology each document describes: an imported ontology is found by the URI of its
     * document, which is where a client asks for the terms it defines. A member without a header names no document.
     */
    @Test
    public void testOntologyDocumentsOfClosure()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        String sales = "http://example.org/ns/sales/#";
        Graph app = ontology(APP);
        app.add(Triple.create(uri(APP), OWL.imports.asNode(), uri(sales)));
        repository.put(APP, app);
        // rdfs:Class makes the closure carry a member of promotions, which has no header
        repository.put(sales, ontology(sales, Triple.create(uri("http://example.org/ns/sales/#Order"), RDF.type.asNode(), RDFS.Class.asNode())));

        Map<URI, String> documents = OntologyFilter.getOntologyDocuments(OntologyFilter.loadOntology(repository, APP));

        assertEquals(Map.of(URI.create("http://example.org/app"), APP, URI.create("http://example.org/ns/sales/"), sales), documents);
        assertNull(documents.get(URI.create("http://example.org/ns/unknown/")), "a document of no ontology in the closure should not be found");
    }

    /** An ontology imported by another import is in the closure too, and a graph that is no union is its own closure. */
    @Test
    public void testOntologyDocumentsOfTransitiveImportAndSingleGraph()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        String sales = "http://example.org/ns/sales/#";
        String orders = "http://example.org/ns/orders/#";
        Graph app = ontology(APP);
        app.add(Triple.create(uri(APP), OWL.imports.asNode(), uri(sales)));
        repository.put(APP, app);
        repository.put(sales, ontology(sales, Triple.create(uri(sales), OWL.imports.asNode(), uri(orders))));
        repository.put(orders, ontology(orders));

        assertEquals(orders, OntologyFilter.getOntologyDocuments(OntologyFilter.loadOntology(repository, APP)).get(URI.create("http://example.org/ns/orders/")));
        assertEquals(Map.of(URI.create("http://example.org/ns/orders/"), orders), OntologyFilter.getOntologyDocuments(ontology(orders)));
        assertTrue(OntologyFilter.getOntologyDocuments(ModelFactory.createDefaultModel().getGraph()).isEmpty());
    }

    private static final String APP = "http://example.org/app#";

    private static final Triple LABELLED = Triple.create(uri("http://example.org/pkg/ns/#Thing"), RDFS.label.asNode(), NodeFactory.createLiteralString("Thing"));

    private static Graph ontology(String name, Triple... triples)
    {
        Graph graph = ModelFactory.createDefaultModel().getGraph();
        graph.add(Triple.create(uri(name), RDF.type.asNode(), OWL.Ontology.asNode()));
        for (Triple triple : triples) graph.add(triple);
        return graph;
    }

    private static Node uri(String uri)
    {
        return NodeFactory.createURI(uri);
    }

}
