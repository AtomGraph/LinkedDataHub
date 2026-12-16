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

import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.ForbiddenException;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.container.PreMatching;
import java.io.IOException;
import java.net.URI;
import java.net.URISyntaxException;
import java.util.Optional;
import java.util.Set;
import org.apache.jena.rdf.model.Resource;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Rejects state-changing requests that a browser sends from another origin.
 * The browser presents the agent's client certificate at the TLS level, and <code>SameSite</code> does not govern it,
 * so a page on any site could otherwise submit a form (<code>multipart/form-data</code>,
 * <code>application/x-www-form-urlencoded</code>) that writes as the agent.
 * A request from another dataspace of this deployment, its admin app included, is let through: the client sends its
 * requests for another dataspace there directly with the browser's credentials (<code>js/fetch.js</code>), as nginx
 * allows for the same origins, and they are what the Linked Data proxy delegated the agent to before. A request that
 * carries a Solid-OIDC token is let through from any origin: the browser does not add a token, the page does. Any other
 * request from another origin is refused.
 * Requests without an <code>Origin</code> header (the CLI, Web-Algebra, server-side clients) are not browser requests and pass.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@PreMatching
@Priority(750) // after ApplicationFilter (700), which resolves the dataspace whose origin this compares against
public class OriginFilter implements ContainerRequestFilter
{

    private static final Logger log = LoggerFactory.getLogger(OriginFilter.class);

    /** Request header that names the origin of a browser request (RFC 6454 §7) */
    public static final String ORIGIN = "Origin";

    /** Methods that do not change state (RFC 9110 §9.2.1) */
    /** The media type of a SPARQL query sent in a request body */
    public static final jakarta.ws.rs.core.MediaType SPARQL_QUERY_TYPE = jakarta.ws.rs.core.MediaType.valueOf("application/sparql-query");
    public static final Set<String> SAFE_METHODS = Set.of(HttpMethod.GET, HttpMethod.HEAD, HttpMethod.OPTIONS, "TRACE");

    @Inject com.atomgraph.linkeddatahub.Application system;

    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        if (SAFE_METHODS.contains(request.getMethod())) return;
        // a SPARQL query reads, however it is sent: a page of another origin asks one too long for a GET this way. Its media
        // type is not CORS-safelisted, so the browser sends it only after a preflight, which allows credentials to this
        // deployment's origins alone: another origin's page can ask it anonymously, and nothing ambient is ridden
        if (HttpMethod.POST.equals(request.getMethod()) && request.getMediaType() != null &&
            request.getMediaType().isCompatible(SPARQL_QUERY_TYPE)) return;

        String origin = request.getHeaderString(ORIGIN);
        if (origin == null) return;
        // a Solid-OIDC token is not sent by the browser on its own, as a cookie or a certificate is: the page sent it, and
        // the request is authenticated by it or refused (DPoPFilter). Nothing ambient is ridden, whichever origin it is from
        if (com.atomgraph.linkeddatahub.server.filter.request.auth.DPoPFilter.getAccessToken(request) != null) return;

        Optional<Dataspace> dataspace = (Optional<Dataspace>)request.getProperty(LDS.Dataspace.getURI());
        if (dataspace == null || dataspace.isEmpty()) return; // ApplicationFilter has already answered 404

        if (!isSameOrigin(origin, dataspace.get().getOriginURI()) && !isDeploymentOrigin(origin))
        {
            if (log.isDebugEnabled()) log.debug("{} request from origin '{}' rejected by dataspace origin <{}>", request.getMethod(), origin, dataspace.get().getOriginURI());
            throw new ForbiddenException("Origin '" + origin + "' cannot make " + request.getMethod() + " requests to this dataspace");
        }
    }

    /**
     * Returns true if the <code>Origin</code> header value is the origin of one of this deployment's dataspaces.
     * Only an origin is one: a value with a path, a query or no host is not.
     *
     * @param origin <code>Origin</code> header value
     * @return true if a dataspace of this deployment has that origin
     */
    public boolean isDeploymentOrigin(String origin)
    {
        return isDeploymentOrigin(getSystem(), origin);
    }

    /**
     * Returns true if the <code>Origin</code> header value is the origin of one of the system's dataspaces. Only an origin
     * is one: a value with a path, a query or no host is not. {@link CORSFilter} allows credentials to the same origins.
     *
     * @param system the system application
     * @param origin <code>Origin</code> header value
     * @return true if a dataspace of the deployment has that origin
     */
    public static boolean isDeploymentOrigin(com.atomgraph.linkeddatahub.Application system, String origin)
    {
        if (origin == null) return false;

        try
        {
            URI uri = new URI(origin);
            if (uri.getScheme() == null || uri.getHost() == null || !(uri.getRawPath() == null || uri.getRawPath().isEmpty()) ||
                    uri.getRawQuery() != null || uri.getRawFragment() != null || uri.getRawUserInfo() != null)
                return false;

            Resource app = system.matchApp(uri.resolve("/"));
            return app != null && app.canAs(Dataspace.class) && isSameOrigin(origin, app.as(Dataspace.class).getOriginURI());
        }
        catch (URISyntaxException | IllegalArgumentException ex)
        {
            return false;
        }
    }

    /**
     * Returns true if the <code>Origin</code> header value names the given dataspace origin.
     * An opaque origin (<code>null</code>) and an unparseable value name no origin.
     *
     * @param origin <code>Origin</code> header value
     * @param dataspaceOrigin origin URI of the dataspace
     * @return true if same origin
     */
    public static boolean isSameOrigin(String origin, URI dataspaceOrigin)
    {
        try
        {
            return new URI(origin).equals(dataspaceOrigin); // scheme and host compare case-insensitively
        }
        catch (URISyntaxException ex)
        {
            return false;
        }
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
