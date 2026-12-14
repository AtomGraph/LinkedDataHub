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
package com.atomgraph.linkeddatahub.server.filter.request.auth;

import com.atomgraph.linkeddatahub.server.util.Sessions;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.core.Cookie;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import java.io.IOException;
import java.net.URI;
import java.time.Clock;
import java.time.Duration;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit tests for {@link SessionFilter}: the origin a browser returns to after an OAuth login redeems the login's code for
 * a cookie scripts cannot read, and a <code>POST</code> to the logout path ends the session of the cookie's token.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class SessionFilterTest
{

    private static final URI BASE = URI.create("https://northwind.localhost:4443/");

    private Sessions sessions;
    private SessionFilter filter;

    @BeforeEach
    public void setUp() throws IOException
    {
        sessions = new Sessions(null, Duration.ofDays(7), Clock.systemUTC());
        com.atomgraph.linkeddatahub.Application system = mock(com.atomgraph.linkeddatahub.Application.class);
        when(system.getSessions()).thenReturn(sessions);
        filter = new SessionFilter();
        filter.system = system;
    }

    private static ContainerRequestContext request(String method, String pathAndQuery, Map<String, Cookie> cookies)
    {
        URI uri = BASE.resolve(pathAndQuery);
        MultivaluedHashMap<String, String> params = new MultivaluedHashMap<>();
        if (uri.getQuery() != null)
            for (String pair : uri.getQuery().split("&"))
                params.add(pair.substring(0, pair.indexOf('=')), pair.substring(pair.indexOf('=') + 1));

        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getQueryParameters()).thenReturn(params);
        when(uriInfo.getRequestUri()).thenReturn(uri);
        when(uriInfo.getBaseUri()).thenReturn(BASE);
        when(uriInfo.getPath()).thenReturn(uri.getPath().substring(1));
        ContainerRequestContext request = mock(ContainerRequestContext.class);
        when(request.getUriInfo()).thenReturn(uriInfo);
        when(request.getMethod()).thenReturn(method);
        when(request.getCookies()).thenReturn(cookies);
        return request;
    }

    private static Response answer(ContainerRequestContext request)
    {
        ArgumentCaptor<Response> response = ArgumentCaptor.forClass(Response.class);
        verify(request).abortWith(response.capture());
        return response.getValue();
    }

    @Test
    public void testACodeIsRedeemedForACookieScriptsCannotRead() throws IOException
    {
        ContainerRequestContext request = request("GET", "customers/?mode=edit&" + SessionFilter.SESSION_PARAM + "=" + sessions.issueCode("the.id.token"), Map.of());
        filter.filter(request);

        Response response = answer(request);
        assertEquals(Response.Status.SEE_OTHER.getStatusCode(), response.getStatus());
        // back to the same URL, without the code
        assertEquals(BASE.resolve("customers/?mode=edit"), response.getLocation());
        NewCookie cookie = response.getCookies().get(IDTokenFilterBase.COOKIE_NAME);
        assertEquals("the.id.token", cookie.getValue());
        assertTrue(cookie.isHttpOnly());
        assertTrue(cookie.isSecure());
        assertEquals(NewCookie.SameSite.LAX, cookie.getSameSite());
        assertEquals("/", cookie.getPath());
        assertNull(cookie.getDomain()); // this origin's alone
        assertTrue(response.getHeaderString("Cache-Control").contains("no-store"));
    }

    @Test
    public void testACodeIsRedeemedOnce() throws IOException
    {
        String code = sessions.issueCode("the.id.token");
        filter.filter(request("GET", "?" + SessionFilter.SESSION_PARAM + "=" + code, Map.of()));

        ContainerRequestContext replay = request("GET", "?" + SessionFilter.SESSION_PARAM + "=" + code, Map.of());
        filter.filter(replay);

        Response response = answer(replay);
        assertEquals(BASE, response.getLocation());
        assertTrue(response.getCookies().isEmpty());
    }

    @Test
    public void testAnUnknownCodeSetsNothing() throws IOException
    {
        ContainerRequestContext request = request("GET", "?" + SessionFilter.SESSION_PARAM + "=guess", Map.of());
        filter.filter(request);

        Response response = answer(request);
        assertEquals(Response.Status.SEE_OTHER.getStatusCode(), response.getStatus());
        assertTrue(response.getCookies().isEmpty());
    }

    @Test
    public void testARequestWithoutACodeIsLeftAlone() throws IOException
    {
        ContainerRequestContext request = request("GET", "customers/?mode=edit", Map.of());
        filter.filter(request);

        verify(request, never()).abortWith(any());
    }

    @Test
    public void testLoggingOutEndsTheSessionAndRemovesTheCookie() throws IOException
    {
        sessions.start("the.id.token");
        ContainerRequestContext request = request("POST", SessionFilter.LOGOUT_PATH, Map.of(IDTokenFilterBase.COOKIE_NAME, new Cookie.Builder(IDTokenFilterBase.COOKIE_NAME).value("the.id.token").build()));
        filter.filter(request);

        Response response = answer(request);
        assertEquals(Response.Status.SEE_OTHER.getStatusCode(), response.getStatus());
        assertEquals(BASE, response.getLocation());
        assertFalse(sessions.isLive("the.id.token"));
        NewCookie removed = response.getCookies().get(IDTokenFilterBase.COOKIE_NAME);
        assertEquals(0, removed.getMaxAge());
        assertEquals("", removed.getValue());
        assertTrue(removed.isHttpOnly());
    }

    /** The cookie is SameSite=Lax: another site's form reaches the path without it, and logs nobody out */
    @Test
    public void testLoggingOutWithoutTheCookieEndsAndRemovesNothing() throws IOException
    {
        sessions.start("the.id.token");
        ContainerRequestContext request = request("POST", SessionFilter.LOGOUT_PATH, Map.of());
        filter.filter(request);

        Response response = answer(request);
        assertEquals(Response.Status.SEE_OTHER.getStatusCode(), response.getStatus());
        assertTrue(response.getCookies().isEmpty());
        assertTrue(sessions.isLive("the.id.token"));
    }

    @Test
    public void testAReadOfTheLogoutPathIsLeftAlone() throws IOException
    {
        ContainerRequestContext request = request("GET", SessionFilter.LOGOUT_PATH, Map.of(IDTokenFilterBase.COOKIE_NAME, new Cookie.Builder(IDTokenFilterBase.COOKIE_NAME).value("the.id.token").build()));
        filter.filter(request);

        verify(request, never()).abortWith(any());
    }

}
