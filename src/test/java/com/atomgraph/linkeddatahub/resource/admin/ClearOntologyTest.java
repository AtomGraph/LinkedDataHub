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
package com.atomgraph.linkeddatahub.resource.admin;

import com.atomgraph.client.util.jena.PrefixGraphRepository;
import com.atomgraph.linkeddatahub.server.filter.request.OntologyFilter;
import java.net.URI;
import java.util.List;
import java.util.Set;
import org.apache.jena.graph.Graph;
import org.apache.jena.graph.NodeFactory;
import org.apache.jena.graph.Triple;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.vocabulary.OWL;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * Tests which ontology documents a clear purges from the frontend cache: those of the imports closure that the
 * dataspace itself serves.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ClearOntologyTest
{

    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final String NS = "https://localhost:4443/ns#";
    private static final String SALES = "https://localhost:4443/ns/sales/#";
    private static final String FOAF = "http://xmlns.com/foaf/0.1/";
    private static final String OTHER_DATASPACE = "https://other.localhost:4443/ns#";

    private static Graph ontology(String name, String... imports)
    {
        Graph graph = ModelFactory.createDefaultModel().getGraph();
        graph.add(Triple.create(NodeFactory.createURI(name), RDF.type.asNode(), OWL.Ontology.asNode()));
        for (String imported : imports) graph.add(Triple.create(NodeFactory.createURI(name), OWL.imports.asNode(), NodeFactory.createURI(imported)));
        return graph;
    }

    /**
     * The namespace's document and the second-level documents of the ontologies it imports are the dataspace's own;
     * an imported vocabulary and another dataspace's namespace are served elsewhere and are not purged here.
     */
    @Test
    public void testOntologyDocumentsOfDataspace()
    {
        PrefixGraphRepository repository = new PrefixGraphRepository(null);
        repository.put(NS, ontology(NS, SALES, FOAF, OTHER_DATASPACE));
        repository.put(SALES, ontology(SALES));
        repository.put(FOAF, ontology(FOAF));
        repository.put(OTHER_DATASPACE, ontology(OTHER_DATASPACE));

        Set<URI> documents = ClearOntology.getOntologyDocuments(OntologyFilter.loadOntology(repository, NS), BASE);

        assertEquals(List.of(BASE.resolve("ns"), BASE.resolve("ns/sales/")), List.copyOf(documents));
    }

}
