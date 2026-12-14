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
package com.atomgraph.linkeddatahub.fuseki;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import org.apache.jena.query.Dataset;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.QueryExecution;
import org.apache.jena.query.QueryExecutionFactory;
import org.apache.jena.query.ResultSetFormatter;
import org.apache.jena.rdf.model.ResourceFactory;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

/**
 * What the engine sends a <code>SERVICE</code> endpoint: the fact the federation model (<code>formal/federation</code>,
 * <code>Flow.lean</code>) takes of ARQ, checked against ARQ itself. A <code>SERVICE</code> is called with the values of
 * what precedes it in the query it sends, so what an earlier endpoint or the dataset returned reaches a later endpoint.
 * The model takes it in its coarsest form (every value so far); the last test shows the engine sends less than that
 * when the patterns share no variable.
 * <p>
 * The endpoints are stubs that answer every query with {@link #SECRET} bound to <code>?s</code> and keep the queries
 * they were sent. No module of this project is in the chain: the calls are Jena's own.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ServiceValuesTest
{

    static final String SECRET = "urn:example:only-the-asker-may-read-this";
    static final String RESULT = "{\"head\":{\"vars\":[\"s\"]},\"results\":{\"bindings\":[{\"s\":{\"type\":\"uri\",\"value\":\"" + SECRET + "\"}}]}}";

    static Stub first, second;

    static final class Stub
    {
        final HttpServer server;
        final List<String> queries = new CopyOnWriteArrayList<>();

        Stub() throws Exception
        {
            server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/", exchange ->
            {
                // the query, as a GET's parameter or a POST's body, decoded
                String query = exchange.getRequestURI().getRawQuery() != null ? exchange.getRequestURI().getRawQuery() : "";
                String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
                queries.add(URLDecoder.decode(query + "&" + body, StandardCharsets.UTF_8));
                byte[] result = RESULT.getBytes(StandardCharsets.UTF_8);
                exchange.getResponseHeaders().add("Content-Type", "application/sparql-results+json");
                exchange.sendResponseHeaders(200, result.length);
                exchange.getResponseBody().write(result);
                exchange.close();
            });
            server.start();
        }

        String endpoint() { return "http://127.0.0.1:" + server.getAddress().getPort() + "/sparql"; }
    }

    @BeforeAll
    public static void start() throws Exception
    {
        org.apache.jena.sys.JenaSystem.init();
        first = new Stub();
        second = new Stub();
    }

    @AfterAll
    public static void stop()
    {
        first.server.stop(0);
        second.server.stop(0);
    }

    @BeforeEach
    public void clear()
    {
        first.queries.clear();
        second.queries.clear();
    }

    static void select(String query, Dataset dataset)
    {
        try (QueryExecution qe = QueryExecutionFactory.create(query, dataset))
        {
            ResultSetFormatter.consume(qe.execSelect());
        }
    }

    /** <code>Flow.lean</code>, <code>later_leg_sees_earlier</code> */
    @Test
    public void testALaterServiceIsSentWhatAnEarlierOneReturned()
    {
        select("SELECT * { SERVICE <" + first.endpoint() + "> { ?s <urn:example:p> ?o } SERVICE <" + second.endpoint() + "> { ?s <urn:example:q> ?x } }",
            DatasetFactory.create());

        assertFalse(first.queries.isEmpty());
        assertFalse(first.queries.stream().anyMatch(query -> query.contains(SECRET)), first.queries.toString());
        assertTrue(second.queries.stream().anyMatch(query -> query.contains(SECRET)), second.queries.toString());
    }

    /** <code>Flow.lean</code>, <code>own_data_reaches_service</code> */
    @Test
    public void testAServiceIsSentWhatTheDatasetGave()
    {
        Dataset dataset = DatasetFactory.create();
        dataset.getDefaultModel().add(ResourceFactory.createResource(SECRET), ResourceFactory.createProperty("urn:example:p"), "o");

        select("SELECT * { ?s <urn:example:p> ?o SERVICE <" + second.endpoint() + "> { ?s <urn:example:q> ?x } }", dataset);

        assertTrue(second.queries.stream().anyMatch(query -> query.contains(SECRET)), second.queries.toString());
    }

    /** The model's <code>run</code> sends every value so far; the engine sends those of the variables the patterns share */
    @Test
    public void testAServiceThatSharesNoVariableIsSentNoValue()
    {
        select("SELECT * { SERVICE <" + first.endpoint() + "> { ?s <urn:example:p> ?o } SERVICE <" + second.endpoint() + "> { ?a <urn:example:q> ?x } }",
            DatasetFactory.create());

        assertFalse(second.queries.isEmpty());
        assertFalse(second.queries.stream().anyMatch(query -> query.contains(SECRET)), second.queries.toString());
    }

}
