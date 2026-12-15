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

import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.container.ContainerResponseContext;
import jakarta.ws.rs.container.ContainerResponseFilter;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import java.io.IOException;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Cross-origin resource sharing: which origins a browser lets read a response, and with what credentials.
 * <p>
 * A response to one of this deployment's dataspaces ({@link OriginFilter#isDeploymentOrigin}) names that origin and
 * allows credentials, so the client of one dataspace can read another's with the browser's certificate or the other
 * origin's cookie: it sends its requests for another dataspace there directly (<code>js/fetch.js</code>). A response to
 * any other origin is <code>*</code>, which a browser never sends credentials to, so another site reads only what anyone
 * can. Since the answer depends on the <code>Origin</code>, every response varies on it.
 * <p>
 * A preflight is answered here, before authentication and authorization: it carries no credentials, and says only which
 * request may follow. The request that follows is authorized as any other, and a write from another origin is still
 * {@link OriginFilter}'s to refuse.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@PreMatching
@Priority(760) // after OriginFilter (750), which lets a preflight through as a safe method, and before authentication
public class CORSFilter implements ContainerRequestFilter, ContainerResponseFilter
{

    /** The methods a cross-origin request may use */
    public static final String ALLOW_METHODS = "GET, POST, PUT, DELETE, PATCH, HEAD, OPTIONS";
    /** The request headers the client sends: content negotiation, the body's type, a Solid-OIDC token and its DPoP proof,
     * cache control and the preconditions */
    public static final String ALLOW_HEADERS = "Accept, Accept-Language, Content-Type, Authorization, DPoP, Cache-Control, If-Match, If-None-Match, If-Modified-Since, If-Unmodified-Since";
    /** The response headers the client reads: the hypermedia links, where a write put its document, the validators an
     * edit sends back as <code>If-Match</code>, Memento's datetime, what a resource allows and accepts, and why a token
     * was refused */
    public static final String EXPOSE_HEADERS = "Link, Location, Content-Location, ETag, Last-Modified, Memento-Datetime, Allow, Accept-Post, Retry-After, WWW-Authenticate, DPoP-Nonce";
    /** How long a browser may keep a preflight's answer, in seconds */
    public static final String MAX_AGE = "1728000";

    @Inject com.atomgraph.linkeddatahub.Application system;

    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        if (!isPreflight(request)) return;

        Response.ResponseBuilder rb = Response.noContent().
            header("Access-Control-Allow-Methods", ALLOW_METHODS).
            header("Access-Control-Allow-Headers", ALLOW_HEADERS).
            header("Access-Control-Max-Age", MAX_AGE);
        request.abortWith(rb.build()); // the response filter adds the origin, the credentials and Vary
    }

    @Override
    public void filter(ContainerRequestContext request, ContainerResponseContext response) throws IOException
    {
        MultivaluedMap<String, Object> headers = response.getHeaders();
        String origin = request.getHeaderString(OriginFilter.ORIGIN);

        if (OriginFilter.isDeploymentOrigin(getSystem(), origin))
        {
            headers.putSingle("Access-Control-Allow-Origin", origin);
            headers.putSingle("Access-Control-Allow-Credentials", "true");
        }
        else
        {
            headers.putSingle("Access-Control-Allow-Origin", "*");
            headers.remove("Access-Control-Allow-Credentials");
        }
        headers.putSingle("Access-Control-Allow-Methods", ALLOW_METHODS);
        headers.putSingle("Access-Control-Allow-Headers", ALLOW_HEADERS);
        headers.putSingle("Access-Control-Expose-Headers", EXPOSE_HEADERS);
        headers.putSingle(HttpHeaders.VARY, addOrigin(response.getHeaderString(HttpHeaders.VARY)));
    }

    /**
     * Returns true if the request is a CORS preflight: <code>OPTIONS</code> with an <code>Origin</code> and an
     * <code>Access-Control-Request-Method</code>.
     *
     * @param request the request
     * @return true if a preflight
     */
    public static boolean isPreflight(ContainerRequestContext request)
    {
        return HttpMethod.OPTIONS.equalsIgnoreCase(request.getMethod()) &&
            request.getHeaderString(OriginFilter.ORIGIN) != null &&
            request.getHeaderString("Access-Control-Request-Method") != null;
    }

    /**
     * Returns a <code>Vary</code> value with <code>Origin</code> among its fields.
     *
     * @param vary the response's <code>Vary</code>, or null
     * @return the fields with <code>Origin</code>, or <code>*</code> if the response varies on everything
     */
    public static String addOrigin(String vary)
    {
        Set<String> fields = new LinkedHashSet<>();
        if (vary != null)
            for (String field : vary.split(","))
            {
                String trimmed = field.trim();
                if (trimmed.equals("*")) return "*";
                if (!trimmed.isEmpty()) fields.add(trimmed);
            }
        if (fields.stream().noneMatch(f -> f.equalsIgnoreCase(OriginFilter.ORIGIN))) fields.add(OriginFilter.ORIGIN);
        return fields.stream().collect(Collectors.joining(", "));
    }

    /**
     * Returns the system application.
     *
     * @return system application
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }

}
