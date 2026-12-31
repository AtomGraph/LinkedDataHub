/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package com.atomgraph.linkeddatahub.server.filter.request;

import com.atomgraph.linkeddatahub.resource.oauth2.oidc.Provider;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import java.net.URI;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * Unit tests for the login addresses of the OpenID Connect providers configured by their issuers, which the authorization
 * filter opens to every agent: an agent that is not logged in has to reach them, and a provider added after a dataspace
 * was set up needs no authorization of its own.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class AuthorizationFilterLoginAddressTest
{

    private static final URI BASE = URI.create("https://localhost:4443/");

    private final com.atomgraph.linkeddatahub.Application application = mock(com.atomgraph.linkeddatahub.Application.class);
    private AuthorizationFilter filter;

    @BeforeEach
    public void setUp()
    {
        when(application.getOIDCProviders()).thenReturn(Map.of("microsoft",
            new Provider("microsoft", URI.create("https://login.example.com/tenant-1/v2.0"), null, "id", "secret", Optional.empty(), false)));
        filter = new AuthorizationFilter()
        {
            @Override
            public com.atomgraph.linkeddatahub.Application getSystem()
            {
                return application; // not "system": the filter's own injected field of that name would shadow it
            }
        };
    }

    private static ContainerRequestContext request(String method, String path)
    {
        UriInfo uriInfo = mock(UriInfo.class);
        lenient().when(uriInfo.getAbsolutePath()).thenReturn(BASE.resolve(path));
        lenient().when(uriInfo.getBaseUriBuilder()).thenAnswer(invocation -> UriBuilder.fromUri(BASE));
        ContainerRequestContext request = mock(ContainerRequestContext.class);
        lenient().when(request.getMethod()).thenReturn(method);
        lenient().when(request.getUriInfo()).thenReturn(uriInfo);
        return request;
    }

    @Test
    public void testConfiguredProviderAddressesOpen()
    {
        assertTrue(filter.isLoginAddress(request(HttpMethod.GET, "oauth2/authorize/microsoft")));
        assertTrue(filter.isLoginAddress(request(HttpMethod.GET, "oauth2/login/microsoft")));
        assertTrue(filter.isLoginAddress(request(HttpMethod.HEAD, "oauth2/login/microsoft")));
    }

    /** Only reads: a write to a login address is decided like any other */
    @Test
    public void testWritesNotOpen()
    {
        assertFalse(filter.isLoginAddress(request(HttpMethod.POST, "oauth2/login/microsoft")));
        assertFalse(filter.isLoginAddress(request(HttpMethod.PUT, "oauth2/authorize/microsoft")));
    }

    /** Only the configured providers' addresses, and nothing beneath them */
    @Test
    public void testOtherAddressesNotOpen()
    {
        assertFalse(filter.isLoginAddress(request(HttpMethod.GET, "oauth2/login/okta")));
        assertFalse(filter.isLoginAddress(request(HttpMethod.GET, "oauth2/login/microsoft/x")));
        assertFalse(filter.isLoginAddress(request(HttpMethod.GET, "oauth2/login/")));
        assertFalse(filter.isLoginAddress(request(HttpMethod.GET, "documents/")));
    }

}
