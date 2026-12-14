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

import com.atomgraph.client.vocabulary.AC;
import com.atomgraph.client.MediaTypes;
import com.atomgraph.client.util.jena.PrefixGraphRepository;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.server.util.URLValidator;
import jakarta.ws.rs.ForbiddenException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.ClientBuilder;
import jakarta.ws.rs.client.ClientRequestContext;
import jakarta.ws.rs.client.ClientRequestFilter;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * A proxied query to the endpoint of a service the deployment declares for an extension: it carries the extension's
 * components, it reaches the endpoint on the address the deployment chose without the private-address check, and only
 * queries are forwarded.
 */
public class ProxyRequestFilterDeclaredServiceTest
{

    /** a cluster endpoint inside a VPC: a private address, which the URL validator would refuse */
    private static final URI ENDPOINT = URI.create("http://10.0.1.5:8182/sparql?query=ASK%20%7B%7D");

    private com.atomgraph.linkeddatahub.Application system;
    private URLValidator validator;
    private Dataspace dataspace;
    private ContainerRequestContext requestContext;
    private Client client;
    private ProxyRequestFilter filter;
    private final Recorder recorder = new Recorder();

    @BeforeEach
    public void setUp()
    {
        system = mock(com.atomgraph.linkeddatahub.Application.class);
        validator = mock(URLValidator.class);
        dataspace = mock(Dataspace.class);
        requestContext = mock(ContainerRequestContext.class);
        client = ClientBuilder.newClient();

        lenient().when(system.getDeclaredServiceComponents(ENDPOINT)).thenReturn(List.of(recorder));
        lenient().when(system.getURLValidator()).thenReturn(validator);
        lenient().when(system.getRepository()).thenReturn(mock(PrefixGraphRepository.class)); // the endpoint is no mapped document
        lenient().when(system.getExternalNoCertClient()).thenReturn(client);
        lenient().when(requestContext.getProperty(AC.uri.getURI())).thenReturn(ENDPOINT);
        jakarta.ws.rs.core.UriInfo uriInfo = mock(jakarta.ws.rs.core.UriInfo.class);
        lenient().when(uriInfo.getRequestUri()).thenReturn(URI.create("https://localhost:4443/?uri=" + java.net.URLEncoder.encode(ENDPOINT.toString(), java.nio.charset.StandardCharsets.UTF_8)));
        lenient().when(requestContext.getUriInfo()).thenReturn(uriInfo);
        lenient().when(requestContext.getAcceptableMediaTypes()).thenReturn(List.of(MediaType.valueOf("application/sparql-results+json")));

        filter = new ProxyRequestFilter();
        filter.system = system;
        filter.mediaTypes = new MediaTypes();
        filter.dataspace = () -> Optional.of(dataspace);
    }

    @AfterEach
    public void tearDown()
    {
        client.close();
    }

    /** A query on a public dataspace, with the general proxy off: forwarded with the components, not validated */
    @Test
    public void testQueryIsForwardedWithTheComponents() throws java.io.IOException
    {
        when(requestContext.getMethod()).thenReturn("GET");
        when(dataspace.isReadAllowed()).thenReturn(true);

        try
        {
            filter.filter(requestContext);
        }
        catch (jakarta.ws.rs.WebApplicationException ex)
        {
            // the recorder answers without a body, which the proxy then fails to serve as results: what is checked is the request
        }

        assertEquals(List.of(ENDPOINT), recorder.requests);
        verify(validator, never()).validate(any());
    }

    /** Only queries go to a declared service: a write is refused before anything is sent */
    @Test
    public void testWriteIsRefused()
    {
        when(requestContext.getMethod()).thenReturn("PUT");

        assertThrows(ForbiddenException.class, () -> filter.filter(requestContext));
        assertEquals(List.of(), recorder.requests);
    }

    /** Outside a dataspace there is no authorization to check the request against, so it is refused */
    @Test
    public void testNoDataspaceIsRefused()
    {
        filter.dataspace = Optional::empty;
        when(requestContext.getMethod()).thenReturn("GET");

        assertThrows(ForbiddenException.class, () -> filter.filter(requestContext));
        assertEquals(List.of(), recorder.requests);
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
