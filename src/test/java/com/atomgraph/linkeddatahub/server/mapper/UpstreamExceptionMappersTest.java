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
 */
package com.atomgraph.linkeddatahub.server.mapper;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.core.exception.UpstreamResponseException;
import com.atomgraph.server.mapper.ExceptionMapperBase;
import jakarta.ws.rs.InternalServerErrorException;
import jakarta.ws.rs.ServerErrorException;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import java.net.URI;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.vocabulary.DCTerms;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * Tests the statuses the platform answers with when its own SPARQL service fails.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class UpstreamExceptionMappersTest
{

    private static final URI ENDPOINT = URI.create("http://fuseki:3030/ds/");

    protected static Request request()
    {
        Request request = mock(Request.class);
        when(request.getMethod()).thenReturn("GET");
        when(request.selectVariant(any())).thenReturn(null);
        return request;
    }

    protected static UriInfo uriInfo()
    {
        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getBaseUri()).thenReturn(URI.create("https://localhost:4443/"));
        return uriInfo;
    }

    protected UpstreamResponseExceptionMapper upstreamMapper()
    {
        Request request = request();
        UriInfo uriInfo = uriInfo();
        return new UpstreamResponseExceptionMapper(new MediaTypes())
        {
            @Override public Request getRequest() { return request; }
            @Override public UriInfo getUriInfo() { return uriInfo; }
        };
    }

    protected GatewayTimeoutExceptionMapper timeoutMapper()
    {
        Request request = request();
        UriInfo uriInfo = uriInfo();
        return new GatewayTimeoutExceptionMapper(new MediaTypes())
        {
            @Override public Request getRequest() { return request; }
            @Override public UriInfo getUriInfo() { return uriInfo; }
        };
    }

    @Test
    public void testStoreUnavailableIsBadGateway()
    {
        Response response = upstreamMapper().toResponse(new UpstreamResponseException(ENDPOINT, Response.Status.SERVICE_UNAVAILABLE, MediaType.TEXT_HTML_TYPE));

        assertEquals(Response.Status.BAD_GATEWAY.getStatusCode(), response.getStatus());
    }

    @Test
    public void testStoreEndpointIsNotDisclosed()
    {
        // the message names the store's internal endpoint, which anonymous callers must not learn
        Response response = upstreamMapper().toResponse(new UpstreamResponseException(ENDPOINT, Response.Status.SERVICE_UNAVAILABLE, MediaType.TEXT_HTML_TYPE));
        Model model = (Model)response.getEntity();

        assertFalse(model.listObjects().toList().stream().anyMatch(o -> o.toString().contains(ENDPOINT.getHost())));
        assertEquals(UpstreamResponseExceptionMapper.TITLE, model.listObjectsOfProperty(DCTerms.title).next().asLiteral().getString());
    }

        @Test
    public void testStoreClientErrorIsBadGateway()
    {
        // the platform sent the query, so a 400 from the store is the platform's failure, not the caller's
        Response response = upstreamMapper().toResponse(new UpstreamResponseException(ENDPOINT, Response.Status.BAD_REQUEST, MediaType.TEXT_HTML_TYPE));

        assertEquals(Response.Status.BAD_GATEWAY.getStatusCode(), response.getStatus());
    }

    @Test
    public void testGatewayTimeoutIsRendered()
    {
        Response response = timeoutMapper().toResponse(new ServerErrorException(Response.Status.GATEWAY_TIMEOUT));

        assertEquals(Response.Status.GATEWAY_TIMEOUT.getStatusCode(), response.getStatus());
        assertEquals(true, response.hasEntity());
    }

    @Test
    public void testOtherServerErrorKeepsItsResponse()
    {
        InternalServerErrorException ex = new InternalServerErrorException("unrelated");
        Response response = timeoutMapper().toResponse(ex);

        assertSame(ex.getResponse(), response);
    }

}
