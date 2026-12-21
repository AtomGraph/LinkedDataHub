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
package com.atomgraph.linkeddatahub.server.model.impl;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.core.client.GraphStoreClient;
import com.atomgraph.core.exception.UpstreamResponseException;
import com.atomgraph.core.io.ModelProvider;
import com.atomgraph.linkeddatahub.Application;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.model.ServiceContext;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.WebApplicationException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.SecurityContext;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.Providers;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.annotation.Annotation;
import java.lang.reflect.Type;
import java.net.ConnectException;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.net.UnknownHostException;
import java.nio.charset.StandardCharsets;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.http.conn.ConnectTimeoutException;
import org.apache.jena.ontapi.OntModelFactory;
import org.apache.jena.ontapi.OntSpecification;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.shared.JenaException;
import org.apache.jena.vocabulary.DCTerms;
import org.glassfish.jersey.apache.connector.ApacheConnectorProvider;
import org.glassfish.jersey.client.ClientConfig;
import org.glassfish.jersey.client.ClientProperties;
import org.glassfish.jersey.client.RequestEntityProcessing;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * What a failed graph write shows about whether the store has stored the graph, with the failures an HTTP client set
 * up as the platform's runs into on a real socket.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class DocumentHierarchyGraphStoreImplWriteOutcomeTest
{

    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final URI DOC = URI.create("https://localhost:4443/doc/");

    /** What the store does with a connection once it has read the request. */
    private interface Answer
    {
        void to(Socket socket) throws Exception;
    }

    private final AtomicInteger requests = new AtomicInteger();
    private final Runnable writeFailed = mock(Runnable.class), outcomeUnknown = mock(Runnable.class);
    private ServerSocket server;
    private Client client;
    private volatile Answer answer;

    @BeforeEach
    public void start() throws IOException
    {
        server = new ServerSocket(0, 0, InetAddress.getLoopbackAddress());
        Thread.ofVirtual().start(() ->
        {
            while (!server.isClosed())
                try (Socket socket = server.accept())
                {
                    readRequest(socket.getInputStream());
                    requests.incrementAndGet();
                    answer.to(socket);
                }
                catch (Exception ex)
                {
                    // the client has gone, or the server is closed
                }
        });

        client = client(new ModelProvider());
    }

    @AfterEach
    public void stop() throws IOException
    {
        client.close();
        server.close();
    }

    private static Client client(ModelProvider provider)
    {
        ClientConfig config = new ClientConfig();
        config.connectorProvider(new ApacheConnectorProvider());
        config.property(ClientProperties.REQUEST_ENTITY_PROCESSING, RequestEntityProcessing.BUFFERED);
        config.property(ClientProperties.READ_TIMEOUT, 300);
        config.register(provider);
        return ClientBuilder.newClient(config);
    }

    /** Reads the request's headers and the body they announce the length of. */
    private static void readRequest(InputStream is) throws IOException
    {
        StringBuilder head = new StringBuilder();
        while (head.indexOf("\r\n\r\n") < 0)
        {
            int b = is.read();
            if (b < 0) throw new IOException("No request");
            head.append((char)b);
        }
        String length = head.toString().toLowerCase().replaceAll("(?s).*content-length: *(\\d+).*", "$1");
        is.readNBytes(Integer.parseInt(length));
    }

    private RuntimeException write(URI endpoint)
    {
        ServiceContext serviceContext = mock(ServiceContext.class);
        when(serviceContext.getGraphStoreClient()).thenReturn(GraphStoreClient.create(client, new MediaTypes(), endpoint));
        Service service = mock(Service.class);
        Application system = mock(Application.class);
        when(system.getServiceContext(service)).thenReturn(serviceContext);
        when(system.getSecretaryWebIDURI()).thenReturn(BASE.resolve("acl/agents/secretary/#this"));
        Dataspace dataspace = mock(Dataspace.class);
        when(dataspace.getMaker()).thenReturn(ResourceFactory.createResource(BASE.resolve("acl/agents/owner/#this").toString()));
        when(dataspace.getBaseURI()).thenReturn(BASE);

        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getAbsolutePath()).thenReturn(DOC);
        when(uriInfo.getBaseUri()).thenReturn(BASE);
        when(uriInfo.getBaseUriBuilder()).thenAnswer(inv -> UriBuilder.fromUri(BASE));
        when(uriInfo.getQueryParameters()).thenReturn(new MultivaluedHashMap<>());

        DocumentHierarchyGraphStoreImpl gs = new DocumentHierarchyGraphStoreImpl(mock(Request.class), uriInfo, new MediaTypes(), dataspace,
            Optional.of(OntModelFactory.createModel(OntSpecification.OWL2_FULL_MEM)), Optional.of(service),
            mock(SecurityContext.class), Optional.empty(), mock(Providers.class), system, mock(HttpHeaders.class));

        Model model = ModelFactory.createDefaultModel();
        model.createResource(DOC.toString()).addProperty(DCTerms.title, "Doc");
        return assertThrows(RuntimeException.class, () -> gs.writeGraph(model, () -> {}, writeFailed, outcomeUnknown));
    }

    private RuntimeException write()
    {
        return write(URI.create("http://127.0.0.1:" + server.getLocalPort() + "/ds/"));
    }

    private void assertNotStored()
    {
        verify(writeFailed).run();
        verify(outcomeUnknown, never()).run();
    }

    private void assertUnknown()
    {
        verify(outcomeUnknown).run();
        verify(writeFailed, never()).run();
    }

    private int writeAnswered(int status)
    {
        answer = socket -> socket.getOutputStream().write(("HTTP/1.1 " + status + " Status\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
        return ((UpstreamResponseException)write()).getStatus().getStatusCode();
    }

    @ParameterizedTest
    @ValueSource(ints = { 307, 400, 401, 403, 404, 408, 413, 429, 500 })
    public void refusedWriteIsNotStored(int status)
    {
        assertEquals(status, writeAnswered(status));
        assertNotStored();
    }

    /** A proxy between the platform and the store answers these when the store has not answered it in time. */
    @ParameterizedTest
    @ValueSource(ints = { 502, 503, 504, 524 })
    public void writeAProxyMayHaveAnsweredIsUnknown(int status)
    {
        assertEquals(status, writeAnswered(status));
        assertUnknown();
    }

    @Test
    public void writeNotAnsweredInTimeIsUnknown()
    {
        answer = socket -> socket.getInputStream().read(); // until the client gives up

        assertTrue(write().getCause() instanceof SocketTimeoutException);
        assertEquals(1, requests.get(), "the store has the request, once");
        assertUnknown();
    }

    @Test
    public void writeWhoseConnectionIsResetIsUnknown()
    {
        answer = socket -> socket.setSoLinger(true, 0); // closing it sends a reset

        assertTrue(write() instanceof ProcessingException);
        assertEquals(1, requests.get(), "the store has the request, once");
        assertUnknown();
    }

    @Test
    public void writeWhoseConnectionIsRefusedIsNotStored() throws IOException
    {
        int port;
        try (ServerSocket closed = new ServerSocket(0, 0, InetAddress.getLoopbackAddress()))
        {
            port = closed.getLocalPort();
        }

        assertTrue(write(URI.create("http://127.0.0.1:" + port + "/ds/")).getCause() instanceof ConnectException);
        assertNotStored();
    }

    @Test
    public void writeToAnUnknownHostIsNotStored()
    {
        assertTrue(write(URI.create("http://store.invalid/ds/")).getCause() instanceof UnknownHostException);
        assertNotStored();
    }

    @Test
    public void connectionNotMadeInTimeIsNotStored()
    {
        assertTrue(DocumentHierarchyGraphStoreImpl.isNotStored(new ProcessingException(new ConnectTimeoutException("Connect timed out"))));
    }

    @Test
    public void graphThatCannotBeSerializedIsNotStored()
    {
        client.close();
        client = client(new ModelProvider()
        {
            @Override
            public void writeTo(Model model, Class<?> type, Type genericType, Annotation[] annotations, MediaType mediaType, MultivaluedMap<String, Object> httpHeaders, OutputStream entityStream) throws IOException, WebApplicationException
            {
                entityStream.write("<s> ".getBytes(StandardCharsets.UTF_8));
                throw new JenaException("Cannot be serialized");
            }
        });
        answer = socket -> {};

        write();
        assertEquals(0, requests.get(), "nothing is sent");
        assertNotStored();
    }

}
