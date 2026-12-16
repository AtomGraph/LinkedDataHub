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

import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerResponseContext;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import java.io.IOException;
import java.net.URI;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

/**
 * Unit tests for {@link CORSFilter}. A dataspace origin's credentialed answer needs a context with dataspace descriptions,
 * which the HTTP tests have (misc/cors-dataspace-origin.sh); these cover the rest.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@ExtendWith(MockitoExtension.class)
public class CORSFilterTest
{

    @Mock private ContainerRequestContext request;
    @Mock private ContainerResponseContext response;
    @Mock private com.atomgraph.linkeddatahub.Application system;

    private CORSFilter filter;
    private MultivaluedMap<String, Object> headers;

    @BeforeEach
    public void setUp()
    {
        filter = new CORSFilter();
        filter.system = system;
        headers = new MultivaluedHashMap<>();
    }

    /** A preflight is answered before anything else, with what may follow */
    @Test
    public void testPreflightAnswered() throws IOException
    {
        when(request.getMethod()).thenReturn("OPTIONS");
        when(request.getHeaderString("Origin")).thenReturn("https://example.org");
        when(request.getHeaderString("Access-Control-Request-Method")).thenReturn("PUT");

        filter.filter(request);

        ArgumentCaptor<Response> answer = ArgumentCaptor.forClass(Response.class);
        verify(request).abortWith(answer.capture());
        assertEquals(204, answer.getValue().getStatus());
        assertEquals(CORSFilter.ALLOW_METHODS, answer.getValue().getHeaderString("Access-Control-Allow-Methods"));
        assertTrue(answer.getValue().getHeaderString("Access-Control-Allow-Headers").contains("If-Match"));
        assertEquals(CORSFilter.MAX_AGE, answer.getValue().getHeaderString("Access-Control-Max-Age"));
    }

    /** An OPTIONS request that is not a preflight is the resource's to answer */
    @Test
    public void testPlainOptionsNotAnswered() throws IOException
    {
        when(request.getMethod()).thenReturn("OPTIONS");
        when(request.getHeaderString("Origin")).thenReturn(null);

        filter.filter(request);

        verify(request, never()).abortWith(any());
    }

    /** Another site is answered "*", which a browser sends no credentials to */
    @Test
    public void testOtherOriginGetsWildcardWithoutCredentials() throws IOException
    {
        when(request.getHeaderString("Origin")).thenReturn("https://evil.example");
        when(system.matchApp(URI.create("https://evil.example/"))).thenReturn(null);
        when(response.getHeaders()).thenReturn(headers);
        headers.add("Access-Control-Allow-Credentials", "true"); // whatever set it, it does not stand

        filter.filter(request, response);

        assertEquals("*", headers.getFirst("Access-Control-Allow-Origin"));
        assertFalse(headers.containsKey("Access-Control-Allow-Credentials"));
        assertTrue(((String)headers.getFirst("Access-Control-Expose-Headers")).contains("ETag"));
    }

    /** A request with no Origin, which no browser sent cross-origin, is answered "*" and varies on Origin */
    @Test
    public void testNoOriginVariesOnOrigin() throws IOException
    {
        when(request.getHeaderString("Origin")).thenReturn(null);
        when(response.getHeaders()).thenReturn(headers);
        when(response.getHeaderString("Vary")).thenReturn("Accept, Accept-Language");

        filter.filter(request, response);

        assertEquals("*", headers.getFirst("Access-Control-Allow-Origin"));
        assertEquals("Accept, Accept-Language, Origin", headers.getFirst("Vary"));
        verifyNoInteractions(system);
    }

    /** Only an origin can be a dataspace's: a value with a path, a query, user info, no host, or the opaque origin is not,
     * and is not looked up */
    @Test
    public void testOnlyAnOriginIsLookedUp()
    {
        for (String value : new String[] { "null", "https://localhost:4443/", "https://localhost:4443/x", "https://localhost:4443?q",
                "https://user@localhost:4443", "localhost:4443", "", "https://[bad" })
            assertFalse(OriginFilter.isDeploymentOrigin(system, value), value);
        assertFalse(OriginFilter.isDeploymentOrigin(system, null));
        verifyNoInteractions(system);
    }

    @Test
    public void testAddOrigin()
    {
        assertEquals("Origin", CORSFilter.addOrigin(null));
        assertEquals("Accept, Origin", CORSFilter.addOrigin("Accept"));
        assertEquals("Accept, origin", CORSFilter.addOrigin("Accept, origin"));
        assertEquals("*", CORSFilter.addOrigin("Accept, *"));
    }

}
