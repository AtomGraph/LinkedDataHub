/**
 *  Copyright 2021 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.server.filter.response;

import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import java.io.IOException;
import java.net.URI;
import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerResponseContext;
import jakarta.ws.rs.container.ContainerResponseFilter;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.Response;
import java.util.Optional;
import java.util.Set;
import org.glassfish.jersey.uri.UriComponent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Attempts to make backend (triplestore) proxy cache layer transparent by invalidating cache entries that potentially become stale after a write/update request.
 * The backend (triplestore) proxies are invalidated with a crude URL pattern-based heuristic. The frontend proxy is invalidated by
 * surrogate key (<code>XKEY-PURGE</code>), using the tags {@link XkeyTaggingFilter} puts on its responses: the document written, its
 * parent container, and - on a write to the admin dataspace - the access-control scope of the whole dataspace pair.
 * This filter works correctly if HTTP tests pass with both enabled and disabled proxy cache.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Priority(Priorities.USER + 400)
public class CacheInvalidationFilter implements ContainerResponseFilter
{

    private static final Logger log = LoggerFactory.getLogger(CacheInvalidationFilter.class);

    /**
     * Name of the HTTP request header that is used to pass values of URLs for invalidation.
     */
    public static final String HEADER_NAME = "X-Escaped-Request-URI";

    /**
     * HTTP method of a surrogate-key purge (Varnish <code>vmod_xkey</code>).
     */
    public static final String XKEY_PURGE_METHOD = "XKEY-PURGE";

    /**
     * Name of the HTTP request header that carries the surrogate key to purge.
     */
    public static final String XKEY_PURGE_HEADER_NAME = "xkey-purge";

    @Inject com.atomgraph.linkeddatahub.Application system;
    @Inject jakarta.inject.Provider<Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace>> app;

    @Override
    public void filter(ContainerRequestContext req, ContainerResponseContext resp) throws IOException
    {
        // If no application was matched (e.g., non-existent dataspace or request scope unavailable), skip cache invalidation
        Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace> application = getDataspace();
        if (application == null || !application.isPresent()) return;

        if (req.getMethod().equals(HttpMethod.POST) && resp.getHeaderString(HttpHeaders.LOCATION) != null)
        {
            URI location = URI.create(resp.getHeaderString(HttpHeaders.LOCATION));
            URI parentURI = location.resolve("..").normalize();
            URI relativeParentURI = getDataspace().get().getBaseURI().relativize(parentURI);

            xkeyPurgeIfNotNull(getSystem().getFrontendProxy(), location.toString());
            banIfNotNull(getSystem().getServiceContext(getDataspace().get().getService()).getBackendProxy(), location.toString());
            // ban URI from authorization query results
            banIfNotNull(getSystem().getServiceContext(getAdminDataspace().getService()).getBackendProxy(), location.toString());

            // ban parent resource URI in order to avoid stale children data in containers
            xkeyPurgeIfNotNull(getSystem().getFrontendProxy(), parentURI.toString());
            banIfNotNull(getSystem().getServiceContext(getDataspace().get().getService()).getBackendProxy(), parentURI.toString());

            if (!relativeParentURI.toString().isEmpty()) // URIs can be relative in queries
                banIfNotNull(getSystem().getServiceContext(getDataspace().get().getService()).getBackendProxy(), relativeParentURI.toString());
        }

        if (Set.of(HttpMethod.POST, HttpMethod.PUT, HttpMethod.DELETE, HttpMethod.PATCH).contains(req.getMethod()))
        {
            // ban all admin. entries when the admin dataset is changed - not perfect, but works
            if (!getAdminDataspace().getBaseURI().relativize(req.getUriInfo().getAbsolutePath()).isAbsolute()) // URL is relative to the admin app's base URI
            {
                banIfNotNull(getSystem().getServiceContext(getAdminDataspace().getService()).getBackendProxy(), getAdminDataspace().getBaseURI().toString());
                banIfNotNull(getSystem().getServiceContext(getAdminDataspace().getService()).getBackendProxy(), "foaf:Agent"); // queries use prefixed names instead of absolute URIs
                banIfNotNull(getSystem().getServiceContext(getAdminDataspace().getService()).getBackendProxy(), "acl:AuthenticatedAgent");

                // authorizations, agents and groups decide who may read any document of the dataspace pair, and the frontend
                // stores what anonymous readers were given: evict every response of the pair. A query sent by POST changes
                // nothing, and a failed write neither
                if (resp.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL) &&
                        req.getUriInfo().getMatchedResources().stream().noneMatch(com.atomgraph.core.model.SPARQLEndpoint.class::isInstance))
                    xkeyPurgeIfNotNull(getSystem().getFrontendProxy(), XkeyTaggingFilter.getAccessControlScope(getAdminDataspace()));
            }

            if (req.getUriInfo().getAbsolutePath().toString().endsWith("/"))
            {
                xkeyPurgeIfNotNull(getSystem().getFrontendProxy(), req.getUriInfo().getAbsolutePath().toString());
                banIfNotNull(getSystem().getServiceContext(getDataspace().get().getService()).getBackendProxy(), req.getUriInfo().getAbsolutePath().toString());
                // ban URI from authorization query results
                banIfNotNull(getSystem().getServiceContext(getAdminDataspace().getService()).getBackendProxy(), req.getUriInfo().getAbsolutePath().toString());

                // ban parent document URIs (those that have a trailing slash) in order to avoid stale children data in containers
                if (!req.getUriInfo().getAbsolutePath().equals(getDataspace().get().getBaseURI()))
                {
                    URI parentURI = req.getUriInfo().getAbsolutePath().resolve("..").normalize();
                    URI relativeParentURI = getDataspace().get().getBaseURI().relativize(parentURI);

                    // ban parent resource URI in order to avoid stale children data in containers
                    xkeyPurgeIfNotNull(getSystem().getFrontendProxy(), parentURI.toString());
                    banIfNotNull(getSystem().getServiceContext(getDataspace().get().getService()).getBackendProxy(), parentURI.toString());

                    if (!relativeParentURI.toString().isEmpty()) // URIs can be relative in queries
                        banIfNotNull(getSystem().getServiceContext(getDataspace().get().getService()).getBackendProxy(), relativeParentURI.toString());
                }
            }
        }
    }
    
    /**
     * Bans URL from proxy cache if proxy is not null.
     * Null-safe wrapper that handles the common pattern of banning and closing the response.
     *
     * @param proxyURI proxy URI (can be null)
     * @param url URL to be banned
     */
    public void banIfNotNull(URI proxyURI, String url)
    {
        if (proxyURI != null)
        {
            try (Response response = ban(proxyURI, url))
            {
                // Response is automatically closed by try-with-resources, ensuring connection is released
            }
            catch (Exception ex)
            {
                // Log and swallow exception to prevent cache invalidation errors from failing user requests
                if (log.isErrorEnabled()) log.error("Cache invalidation failed for URL: " + url, ex);
            }
        }
    }

    /**
     * Bans URL from proxy cache.
     *
     * @param proxyURI proxy URI
     * @param url URL to be banned
     * @return response from proxy
     */
    public Response ban(URI proxyURI, String url)
    {
        if (proxyURI == null) throw new IllegalArgumentException("Proxy URI cannot be null");
        if (url == null) throw new IllegalArgumentException("URL cannot be null");

        return getClient().target(proxyURI).request().
            header(HEADER_NAME, UriComponent.encode(url, UriComponent.Type.UNRESERVED)). // the value has to be URL-encoded in order to match request URLs in Varnish
            method("BAN", Response.class);
    }

    /**
     * Purges responses tagged with a surrogate key from a proxy cache, if the proxy is not null.
     * Failures are logged and swallowed, so that cache invalidation never fails the request.
     *
     * @param proxyURI proxy URI (can be null)
     * @param tag xkey tag (can be null)
     */
    public void xkeyPurgeIfNotNull(URI proxyURI, String tag)
    {
        if (proxyURI != null && tag != null)
        {
            try (Response response = xkeyPurge(proxyURI, tag))
            {
                if (log.isDebugEnabled()) log.debug("XKEY-PURGE on {} for tag '{}' returned status {}", proxyURI, tag, response.getStatus());
            }
            catch (Exception ex)
            {
                if (log.isErrorEnabled()) log.error("XKEY-PURGE failed for tag: " + tag, ex);
            }
        }
    }

    /**
     * Purges responses tagged with a surrogate key from a proxy cache. The tags are set by {@link XkeyTaggingFilter}.
     *
     * @param proxyURI proxy URI
     * @param tag xkey tag
     * @return response from proxy
     */
    public Response xkeyPurge(URI proxyURI, String tag)
    {
        return xkeyPurge(getClient(), proxyURI, tag);
    }

    /**
     * Purges responses tagged with a surrogate key from a proxy cache, with a given client: usable outside a request.
     *
     * @param client HTTP client
     * @param proxyURI proxy URI
     * @param tag xkey tag
     * @return response from proxy
     */
    public static Response xkeyPurge(Client client, URI proxyURI, String tag)
    {
        if (proxyURI == null) throw new IllegalArgumentException("Proxy URI cannot be null");
        if (tag == null) throw new IllegalArgumentException("Tag cannot be null");

        return client.target(proxyURI).request().
            header(XKEY_PURGE_HEADER_NAME, tag).
            method(XKEY_PURGE_METHOD, Response.class);
    }

    /**
     * Returns admin application of the current dataspace.
     *
     * @return admin application resource
     */
    public AdminDataspace getAdminDataspace()
    {
        com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application = getDataspace().get();
        if (application.canAs(EndUserDataspace.class))
            return application.as(EndUserDataspace.class).getAdminDataspace();
        else
            return application.as(AdminDataspace.class);
    }
    
    /**
     * Returns the current application.
     *
     * @return optional application resource
     */
    public Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace> getDataspace()
    {
        return app.get();
    }
    
    /**
     * Returns system application.
     * 
     * @return JAX-RS application
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }
 
    /**
     * Returns HTTP client instance.
     * 
     * @return HTTP client
     */
    public Client getClient()
    {
        return getSystem().getClient();
    }
    
}
