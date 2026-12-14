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
package com.atomgraph.linkeddatahub.aws;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.core.io.DatasetProvider;
import com.atomgraph.core.io.ModelProvider;
import com.atomgraph.core.io.QueryProvider;
import com.atomgraph.core.io.ResultSetProvider;
import com.atomgraph.core.io.UpdateRequestProvider;
import com.atomgraph.linkeddatahub.aws.client.SigV4Verifier;
import com.atomgraph.linkeddatahub.aws.model.impl.NeptuneServiceImplementation;
import com.atomgraph.linkeddatahub.aws.vocabulary.AWS;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.model.ServiceContext;
import com.atomgraph.linkeddatahub.model.impl.ServiceImplementation;
import com.atomgraph.core.vocabulary.SD;
import com.sun.net.httpserver.HttpServer;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import java.net.InetSocketAddress;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.CopyOnWriteArrayList;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.query.ResultSet;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.update.UpdateFactory;
import org.apache.jena.vocabulary.RDF;
import org.apache.jena.vocabulary.RDFS;
import org.glassfish.jersey.apache.connector.ApacheConnectorProvider;
import org.glassfish.jersey.client.ClientConfig;
import org.glassfish.jersey.client.ClientProperties;
import org.glassfish.jersey.client.RequestEntityProcessing;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.core.exception.SdkClientException;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * The platform's clients of a Neptune service, made as the platform makes them, against a server that checks every
 * request's signature as AWS does: what reaches the wire is what was signed, for each kind of request the platform
 * sends to its store.
 */
public class NeptuneServiceContextTest
{

    private static final String ACCESS_KEY_ID = "AKIDEXAMPLE", SECRET_ACCESS_KEY = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY", REGION = "eu-west-1";

    private HttpServer server;
    private Client client;
    private final List<String> requests = new CopyOnWriteArrayList<>();
    private final List<String> failures = new CopyOnWriteArrayList<>();

    @BeforeAll
    public static void registerService()
    {
        org.apache.jena.sys.JenaSystem.init(); // before BuiltinPersonalities, whose class initialization otherwise starts Jena halfway
        // as the platform registers it with the extension enabled
        BuiltinPersonalities.model.add(Service.class, new ServiceImplementation(java.util.List.of(new NeptuneServiceImplementation())));
    }

    @org.junit.jupiter.api.AfterAll
    public static void restore()
    {
        BuiltinPersonalities.model.add(Service.class, new ServiceImplementation());
    }

    @BeforeEach
    public void setUp() throws Exception
    {
        SigV4Verifier verifier = new SigV4Verifier(ACCESS_KEY_ID, SECRET_ACCESS_KEY);
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", exchange ->
        {
            byte[] body = exchange.getRequestBody().readAllBytes();
            Map<String, String> headers = new TreeMap<>();
            exchange.getRequestHeaders().forEach((name, values) -> headers.put(name.toLowerCase(), values.get(0)));
            String request = exchange.getRequestMethod() + " " + exchange.getRequestURI();
            requests.add(request);
            try
            {
                String failure = verifier.verify(exchange.getRequestMethod(), exchange.getRequestURI().getRawPath(), exchange.getRequestURI().getRawQuery(), headers, body, "neptune-db", REGION);
                if (failure != null) failures.add(request + ": " + failure);
                // what Neptune answers to a request it cannot authenticate
                if (failure != null) { exchange.sendResponseHeaders(403, -1); return; }

                if (exchange.getRequestURI().getPath().equals("/sparql") && exchange.getRequestMethod().equals("GET"))
                {
                    byte[] results = "{\"head\":{\"vars\":[]},\"results\":{\"bindings\":[]}}".getBytes();
                    exchange.getResponseHeaders().add("Content-Type", "application/sparql-results+json");
                    exchange.sendResponseHeaders(200, results.length);
                    exchange.getResponseBody().write(results);
                }
                else exchange.sendResponseHeaders(204, -1);
            }
            catch (Exception ex)
            {
                failures.add(request + ": " + ex);
                exchange.sendResponseHeaders(500, -1);
            }
            finally
            {
                exchange.close();
            }
        });
        server.start();

        // as the platform configures the client of its services
        ClientConfig config = new ClientConfig();
        config.connectorProvider(new ApacheConnectorProvider());
        config.register(new ModelProvider());
        config.register(new DatasetProvider());
        config.register(new ResultSetProvider());
        config.register(new QueryProvider());
        config.register(new UpdateRequestProvider());
        config.property(ClientProperties.REQUEST_ENTITY_PROCESSING, RequestEntityProcessing.BUFFERED);
        client = ClientBuilder.newClient(config);
    }

    @AfterEach
    public void tearDown()
    {
        client.close();
        server.stop(0);
    }

    private Service neptune()
    {
        String base = "http://127.0.0.1:" + server.getAddress().getPort();
        Model model = ModelFactory.createDefaultModel();
        Resource service = model.createResource("urn:test:neptune").
            addProperty(RDF.type, AWS.NeptuneService). // alone, as the UI's form types it
            addProperty(AWS.region, REGION).
            addProperty(SD.endpoint, model.createResource(base + "/sparql")).
            addProperty(com.atomgraph.core.vocabulary.A.graphStore, model.createResource(base + "/sparql/gsp")).
            addProperty(com.atomgraph.core.vocabulary.A.quadStore, model.createResource(base + "/sparql/gsp"));
        return service.as(Service.class);
    }

    private ServiceContext context(NeptuneServiceExtension extension)
    {
        return new ServiceContext(neptune(), client, new MediaTypes(), null, null, List.of(extension));
    }

    private static NeptuneServiceExtension provider()
    {
        return new NeptuneServiceExtension(StaticCredentialsProvider.create(AwsBasicCredentials.create(ACCESS_KEY_ID, SECRET_ACCESS_KEY)), () -> { throw new AssertionError("the service names its region"); });
    }

    @Test
    public void testQueryIsSigned()
    {
        try (ResultSetCloser closer = new ResultSetCloser(context(provider()).getSPARQLClient().select(QueryFactory.create("SELECT * { ?s ?p \"ö & ü\" } LIMIT 1")))) {}

        assertEquals(1, requests.size(), requests.toString());
        assertTrue(failures.isEmpty(), failures.toString());
    }

    @Test
    public void testUpdateIsSigned()
    {
        context(provider()).getSPARQLClient().update(UpdateFactory.create("INSERT DATA { <urn:a> <urn:b> \"c d\" }"), null);

        assertEquals(1, requests.size(), requests.toString());
        assertTrue(failures.isEmpty(), failures.toString());
    }

    @Test
    public void testGraphStoreRequestsAreSigned()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource("urn:a").addProperty(RDFS.label, "ö");
        ServiceContext context = context(provider());

        context.getGraphStoreClient().putModel("http://example.org/dök?x=1&y=%202", model);
        context.getGraphStoreClient().add("http://example.org/doc", model);
        context.getGraphStoreClient().containsModel("http://example.org/doc");
        context.getGraphStoreClient().deleteModel("http://example.org/doc");

        assertEquals(4, requests.size(), requests.toString());
        assertTrue(failures.isEmpty(), failures.toString());
    }

    @Test
    public void testQuadStoreRequestsAreSigned()
    {
        context(provider()).getQuadStoreClient().delete();

        assertEquals(1, requests.size(), requests.toString());
        assertTrue(failures.isEmpty(), failures.toString());
    }

    /** No credentials, no request: it does not go out unsigned */
    @Test
    public void testNoCredentialsNoRequest()
    {
        NeptuneServiceExtension provider = new NeptuneServiceExtension(() -> { throw SdkClientException.create("Unable to load credentials"); }, () -> REGION);
        ServiceContext context = context(provider);

        assertThrows(ProcessingException.class, () -> context.getGraphStoreClient().containsModel("http://example.org/doc"));
        assertThrows(ProcessingException.class, () -> context.getSPARQLClient().update(UpdateFactory.create("INSERT DATA { <urn:a> <urn:b> <urn:c> }"), null));
        assertEquals(List.of(), requests);
    }

    /** The control: the same server refuses the same request unsigned, so the tests above prove the signing */
    @Test
    public void testUnsignedIsRefused()
    {
        ServiceContext context = new ServiceContext(neptune(), client, new MediaTypes(), null);

        assertTrue(!context.getGraphStoreClient().containsModel("http://example.org/doc"));
        assertEquals(1, failures.size(), failures.toString());
        assertTrue(failures.get(0).contains("no Authorization"), failures.toString());
    }

    private record ResultSetCloser(ResultSet results) implements AutoCloseable
    {
        @Override public void close() {}
    }

}
