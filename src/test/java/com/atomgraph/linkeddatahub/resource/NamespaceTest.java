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
package com.atomgraph.linkeddatahub.resource;

import com.atomgraph.client.util.jena.PrefixGraphRepository;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.server.filter.request.OntologyFilter;
import com.atomgraph.linkeddatahub.server.util.OntologyRepository;
import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import java.net.URI;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import org.apache.jena.graph.Graph;
import org.apache.jena.graph.Node;
import org.apache.jena.graph.NodeFactory;
import org.apache.jena.graph.Triple;
import org.apache.jena.ontapi.OntModelFactory;
import org.apache.jena.ontapi.OntSpecification;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.vocabulary.OWL;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.CALLS_REAL_METHODS;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * Tests that the namespace endpoint's 405 names the methods it allows, that it has no versions, and which ontology
 * each of its documents answers with.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class NamespaceTest
{

    @Test
    public void testUpdateNotAllowedCarriesAllow()
    {
        NotAllowedException ex = mock(Namespace.class, CALLS_REAL_METHODS).updateNotAllowed();

        assertEquals(405, ex.getResponse().getStatus());
        assertEquals(Set.of("GET", "HEAD", "OPTIONS", "POST"), ex.getResponse().getAllowedMethods());
    }

    private static UriInfo uriInfo(String param, String value)
    {
        MultivaluedHashMap<String, String> params = new MultivaluedHashMap<>();
        if (param != null) params.putSingle(param, value);
        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getQueryParameters()).thenReturn(params);
        return uriInfo;
    }

    /**
     * The endpoint is not a document and has no versions: a Memento, TimeMap or TimeGate request is not found rather
     * than answered with the current ontology.
     *
     * @param param the Memento parameter
     */
    @ParameterizedTest
    @ValueSource(strings = { "version", "timemap", "timegate" })
    public void testMementoRequestIsNotFound(String param)
    {
        NotFoundException ex = assertThrows(NotFoundException.class, () -> Namespace.checkNotVersioned(uriInfo(param, "abc123")));

        assertEquals(404, ex.getResponse().getStatus());
    }

    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final String NS = "https://localhost:4443/ns#";
    private static final String SALES = "https://localhost:4443/ns/sales#";
    private static final Triple NS_CLASS = Triple.create(NodeFactory.createURI(NS + "Thing"), RDF.type.asNode(), OWL.Class.asNode());
    private static final Triple SALES_CLASS = Triple.create(NodeFactory.createURI(SALES + "Order"), RDF.type.asNode(), OWL.Class.asNode());

    private static Graph ontology(String name, Triple... triples)
    {
        Graph graph = ModelFactory.createDefaultModel().getGraph();
        graph.add(Triple.create(NodeFactory.createURI(name), RDF.type.asNode(), OWL.Ontology.asNode()));
        for (Triple triple : triples) graph.add(triple);
        return graph;
    }

    /**
     * The endpoint as a request for the given path sees it: an end-user dataspace whose namespace ontology imports
     * the ontology <code>ns/sales#</code>, with the raw graphs in the repository and their closure injected.
     */
    private static Namespace namespace(String path)
    {
        OntologyRepository repository = mock(OntologyRepository.class);
        PrefixGraphRepository graphs = new PrefixGraphRepository(null);
        Graph ns = ontology(NS, NS_CLASS);
        ns.add(Triple.create(NodeFactory.createURI(NS), OWL.imports.asNode(), NodeFactory.createURI(SALES)));
        graphs.put(NS, ns);
        graphs.put(SALES, ontology(SALES, SALES_CLASS));
        when(repository.get(anyString())).thenAnswer(invocation -> graphs.get(invocation.getArgument(0, String.class)));

        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getQueryParameters()).thenReturn(new MultivaluedHashMap<>());
        when(uriInfo.getBaseUriBuilder()).thenAnswer(invocation -> UriBuilder.fromUri(BASE));

        EndUserDataspace endUser = mock(EndUserDataspace.class);
        Dataspace dataspace = mock(Dataspace.class);
        when(dataspace.canAs(EndUserDataspace.class)).thenReturn(true);
        when(dataspace.as(EndUserDataspace.class)).thenReturn(endUser);
        when(dataspace.getOntology()).thenReturn(ResourceFactory.createResource(NS));

        com.atomgraph.linkeddatahub.Application system = mock(com.atomgraph.linkeddatahub.Application.class);
        when(system.getRepository(endUser)).thenReturn(repository);

        Namespace namespace = mock(Namespace.class, CALLS_REAL_METHODS);
        doReturn(BASE.resolve(path)).when(namespace).getURI();
        doReturn(uriInfo).when(namespace).getUriInfo();
        doReturn(dataspace).when(namespace).getDataspace();
        doReturn(system).when(namespace).getSystem();
        doReturn(OntModelFactory.createModel(OntologyFilter.loadOntology(graphs, NS), OntSpecification.OWL2_FULL_MEM)).when(namespace).getOntology();
        doAnswer(invocation -> Response.ok(invocation.getArgument(0, Model.class))).when(namespace).getResponseBuilder(any(Model.class));
        return namespace;
    }

    private static Graph body(Namespace namespace)
    {
        return ((Model)namespace.get(null, List.of(), List.of()).getEntity()).getGraph();
    }

    /** The endpoint itself answers with the namespace ontology alone, as it did: not its imports. */
    @Test
    public void testNamespaceReturnsNamespaceOntology()
    {
        Namespace namespace = namespace("ns");

        assertEquals(Optional.of(NS), namespace.getOntologyURI());
        Graph body = body(namespace);
        assertTrue(body.contains(NS_CLASS));
        assertFalse(body.contains(SALES_CLASS), "the namespace's document should not carry its imports");
    }

    /** A second-level document answers with the ontology it describes, not with the namespace ontology. */
    @Test
    public void testSubOntologyDocumentReturnsItsOntology()
    {
        Namespace namespace = namespace("ns/sales");

        assertEquals(Optional.of(SALES), namespace.getOntologyURI());
        Graph body = body(namespace);
        assertTrue(body.contains(SALES_CLASS));
        assertTrue(body.contains(NodeFactory.createURI(SALES), RDF.type.asNode(), OWL.Ontology.asNode()));
        assertFalse(body.contains(NS_CLASS), "a sub-ontology's document should not carry the namespace ontology");
        assertFalse(body.contains(NodeFactory.createURI(NS), Node.ANY, Node.ANY), "a sub-ontology's document should not carry the namespace ontology");
    }

    /** A second-level address that is the document of no ontology in the closure is not found. */
    @ParameterizedTest
    @ValueSource(strings = { "ns/unknown", "ns/sales/" })
    public void testUnknownSubOntologyDocumentIsNotFound(String path)
    {
        Namespace namespace = namespace(path);

        assertEquals(Optional.empty(), namespace.getOntologyURI());
        NotFoundException ex = assertThrows(NotFoundException.class, () -> namespace.get(null, List.of(), List.of()));
        assertEquals(404, ex.getResponse().getStatus());
        // a query is not answered there either: the address is no endpoint of the namespace
        org.apache.jena.query.Query query = org.apache.jena.query.QueryFactory.create("ASK {}");
        assertThrows(NotFoundException.class, () -> namespace.get(query, List.of(), List.of()));
        assertThrows(NotFoundException.class, () -> namespace.post("ASK {}", null, List.of(), List.of(), List.of(), List.of()));
    }

    @Test
    public void testQueryIsNotRefused()
    {
        assertDoesNotThrow(() -> Namespace.checkNotVersioned(uriInfo("query", "ASK {}")));
        assertDoesNotThrow(() -> Namespace.checkNotVersioned(uriInfo(null, null)));
    }

}
