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
package com.atomgraph.linkeddatahub.model;

import com.atomgraph.core.MediaTypes;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import jakarta.ws.rs.client.ClientRequestContext;
import jakarta.ws.rs.client.ClientRequestFilter;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ResourceFactory;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;

/**
 * The components a {@link ServiceExtension} contributes for a service are on every client of that service, and on no
 * client of a service the extension does not serve.
 */
public class ServiceContextComponentsTest
{

    private static final String SPARQL_ENDPOINT = "http://signed.invalid/ds/sparql";
    private static final String GRAPH_STORE = "http://signed.invalid/ds/data";
    private static final String QUAD_STORE = "http://signed.invalid/ds/";

    private Client client;

    @BeforeEach
    public void setUp()
    {
        client = ClientBuilder.newClient();
    }

    @AfterEach
    public void tearDown()
    {
        client.close();
    }

    private static Service service(String sparqlEndpoint, String graphStore, String quadStore)
    {
        Service service = mock(Service.class);
        lenient().when(service.getSPARQLEndpoint()).thenReturn(ResourceFactory.createResource(sparqlEndpoint));
        lenient().when(service.getGraphStore()).thenReturn(ResourceFactory.createResource(graphStore));
        lenient().when(service.getQuadStore()).thenReturn(ResourceFactory.createResource(quadStore));
        return service;
    }

    @Test
    public void testEveryClientOfTheServiceCarriesTheComponents()
    {
        Service service = service(SPARQL_ENDPOINT, GRAPH_STORE, QUAD_STORE);
        Recorder recorder = new Recorder();
        ServiceContext context = new ServiceContext(service, client, new MediaTypes(), null, null,
            List.of(extension(asked -> asked == service ? List.of(recorder) : List.of())));

        try (Response cr = context.getSPARQLClient().query(QueryFactory.create("ASK {}"), Model.class)) {}
        context.getGraphStoreClient().containsModel("http://example.org/doc");
        context.getQuadStoreClient().delete();

        assertEquals(3, recorder.requests.size(), recorder.requests.toString());
        assertTrue(recorder.requests.get(0).toString().startsWith(SPARQL_ENDPOINT), recorder.requests.toString());
        assertTrue(recorder.requests.get(1).toString().startsWith(GRAPH_STORE), recorder.requests.toString());
        assertEquals(URI.create(QUAD_STORE), recorder.requests.get(2));
    }

    /** The extension is asked once for the service, not once per client or per request */
    @Test
    public void testTheExtensionIsAskedOnce()
    {
        Service service = service(SPARQL_ENDPOINT, GRAPH_STORE, QUAD_STORE);
        Recorder recorder = new Recorder();
        List<Service> asked = new ArrayList<>();
        ServiceContext context = new ServiceContext(service, client, new MediaTypes(), null, null,
            List.of(extension(s -> { asked.add(s); return List.of(recorder); })));

        context.getGraphStoreClient().containsModel("http://example.org/a");
        context.getGraphStoreClient().containsModel("http://example.org/b");

        assertEquals(List.of(service), asked);
        assertEquals(List.of(recorder), context.getComponents());
        assertEquals(2, recorder.requests.size());
    }

    @Test
    public void testSeveralExtensionsContributeInOrder()
    {
        Recorder first = new Recorder(), second = new Recorder();
        ServiceContext context = new ServiceContext(service(SPARQL_ENDPOINT, GRAPH_STORE, QUAD_STORE), client, new MediaTypes(), null, null,
            List.of(extension(s -> List.of(first)), extension(s -> List.of(second))));

        assertEquals(2, context.getComponents().size());
        assertSame(first, context.getComponents().get(0));
        assertSame(second, context.getComponents().get(1));
    }

    @Test
    public void testNoExtensionMeansNoComponents()
    {
        Service service = service(SPARQL_ENDPOINT, GRAPH_STORE, QUAD_STORE);

        assertTrue(new ServiceContext(service, client, new MediaTypes(), null).getComponents().isEmpty());
        assertTrue(new ServiceContext(service, client, new MediaTypes(), null, null).getComponents().isEmpty());
    }

    /** An extension that cannot set its components up stops the context from being made, so no request goes out without them */
    @Test
    public void testAFailingExtensionFailsTheContext()
    {
        assertThrows(IllegalStateException.class, () -> new ServiceContext(service(SPARQL_ENDPOINT, GRAPH_STORE, QUAD_STORE), client, new MediaTypes(), null, null,
            List.of(extension(s -> { throw new IllegalStateException("No credentials"); }))));
    }

    private static ServiceExtension extension(java.util.function.Function<Service, List<Object>> components)
    {
        return new ServiceExtension()
        {

            @Override
            public List<Object> getClientComponents(Service service)
            {
                return components.apply(service);
            }

        };
    }

    /** Records the request and answers it, so that nothing reaches the network */
    static class Recorder implements ClientRequestFilter
    {

        final List<URI> requests = new ArrayList<>();

        @Override
        public void filter(ClientRequestContext request)
        {
            requests.add(request.getUri());
            request.abortWith(Response.noContent().build());
        }

    }

}
