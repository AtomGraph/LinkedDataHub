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

import com.atomgraph.core.MediaTypes;
import com.atomgraph.core.exception.UpstreamResponseException;
import com.atomgraph.core.io.ModelProvider;
import com.sun.net.httpserver.HttpServer;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.vocabulary.DCTerms;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/**
 * The writes of {@link GraphStoreClient} fail unless the store answers with success: a store, or a proxy in front of
 * it, that answers a write with an error has not stored it.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GraphStoreClientWriteStatusTest
{

    private static final String GRAPH = "https://localhost:4443/doc/";

    private HttpServer server;
    private Client client;
    private GraphStoreClient store;
    private final AtomicInteger status = new AtomicInteger();
    private final List<String> requests = new CopyOnWriteArrayList<>();

    @BeforeEach
    public void start() throws IOException
    {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", exchange ->
        {
            requests.add(exchange.getRequestMethod());
            exchange.getRequestBody().readAllBytes();
            exchange.sendResponseHeaders(status.get(), -1);
            exchange.close();
        });
        server.start();

        client = ClientBuilder.newClient().register(new ModelProvider());
        // no retries, so that each write is one request
        store = GraphStoreClient.create(client, new MediaTypes(), URI.create("http://127.0.0.1:" + server.getAddress().getPort() + "/ds/"), 0, 0);
    }

    @AfterEach
    public void stop()
    {
        client.close();
        server.stop(0);
    }

    private static Model model()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(GRAPH).addProperty(DCTerms.title, "Doc");
        return model;
    }

    @Test
    public void putAnsweredWithServiceUnavailableFails()
    {
        status.set(503);

        UpstreamResponseException ex = assertThrows(UpstreamResponseException.class, () -> store.putModel(GRAPH, model()));
        assertEquals(503, ex.getStatus().getStatusCode());
        assertEquals(List.of("PUT"), requests);
    }

    @Test
    public void putAnsweredWithServerErrorFails()
    {
        status.set(500);

        assertThrows(UpstreamResponseException.class, () -> store.putModel(GRAPH, model()));
        assertThrows(UpstreamResponseException.class, () -> store.putModel(model()));
    }

    @Test
    public void addAndDeleteAnsweredWithErrorFail()
    {
        status.set(502);

        assertThrows(UpstreamResponseException.class, () -> store.add(GRAPH, model()));
        assertThrows(UpstreamResponseException.class, () -> store.add(model()));
        assertThrows(UpstreamResponseException.class, () -> store.deleteModel(GRAPH));
        assertThrows(UpstreamResponseException.class, () -> store.deleteDefault());
    }

    @Test
    public void addAndDeleteOfMissingGraphAreNotFound()
    {
        status.set(404);

        assertThrows(NotFoundException.class, () -> store.add(GRAPH, model()));
        assertThrows(NotFoundException.class, () -> store.deleteModel(GRAPH));
    }

    @Test
    public void successfulWritesPass()
    {
        for (int code : List.of(200, 201, 204))
        {
            status.set(code);

            store.putModel(GRAPH, model());
            store.add(GRAPH, model());
            store.deleteModel(GRAPH);
        }
    }

}
