/**
 *  Copyright 2022 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.client;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.core.exception.UpstreamResponseException;
import com.atomgraph.core.io.ModelProvider;
import com.atomgraph.linkeddatahub.client.filter.auth.IDTokenDelegationFilter;
import com.atomgraph.linkeddatahub.client.filter.auth.WebIDDelegationFilter;
import com.atomgraph.linkeddatahub.client.util.RetryAfterHelper;
import com.atomgraph.linkeddatahub.server.security.AgentContext;
import com.atomgraph.linkeddatahub.server.security.IDTokenSecurityContext;
import com.atomgraph.linkeddatahub.server.security.WebIDSecurityContext;
import static jakarta.ws.rs.HttpMethod.PATCH;
import java.net.URI;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.client.Invocation;
import jakarta.ws.rs.client.WebTarget;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import java.util.List;
import java.util.Map;
import java.util.function.Predicate;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.update.UpdateRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Graph Store client that supports WebID and OIDC delegation.
 * Sends <code>User-Agent</code> header to impersonate a web browser.
 * Respects <code>Retry-After</code> response headers.
 * 
 * @author {@literal Martynas Jusevičius <martynas@atomgraph.com>}
 */
public class GraphStoreClient extends com.atomgraph.core.client.GraphStoreClient
{

    private static final Logger log = LoggerFactory.getLogger(GraphStoreClient.class);

    /**
     * <samp>User-Agent</samp> request header value used by this HTTP client.
     */
    public final static String USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:107.0) Gecko/20100101 Firefox/107.0"; // impersonate Firefox

    private URI baseURI;
    private AgentContext agentContext;
    private Predicate<URI> isDataspace;
    private long defaultDelayMillis;
    private final int maxRetryCount;

    /**
     * Constructs Graph Store Protocol client.
     * 
     * @param client HTTP client
     * @param mediaTypes registry of supported readable/writable media types
     */
    protected GraphStoreClient(Client client, MediaTypes mediaTypes)
    {
        this(client, mediaTypes, null);
    }
    
    /**
     * Constructs Graph Store Protocol client.
     * 
     * @param client HTTP client
     * @param mediaTypes registry of supported readable/writable media types
     * @param endpoint endpoint URL (optional)
     */
    protected GraphStoreClient(Client client, MediaTypes mediaTypes, URI endpoint)
    {
        this(client, mediaTypes, endpoint, 5000L, 3);
    }
    
    /**
     * Constructs Graph Store Protocol client.
     * 
     * @param client HTTP client
     * @param mediaTypes registry of supported readable/writable media types
     * @param endpoint endpoint URL (optional)
     * @param defaultDelayMillis default period the client waits before retrying the request
     * @param maxRetryCount maximum number of request retries
     */
    protected GraphStoreClient(Client client, MediaTypes mediaTypes, URI endpoint, long defaultDelayMillis, int maxRetryCount)
    {
        super(client, mediaTypes, endpoint);
        this.defaultDelayMillis = defaultDelayMillis;
        this.maxRetryCount = maxRetryCount;
    }
    
    /**
     * Factory method that accepts HTTP client, media types, and max retry count.
     * 
     * @param client HTTP client
     * @param mediaTypes registry of supported readable/writable media types
     * @param endpoint endpoint URL (optional)
     * @param defaultDelayMillis default period the client waits before retrying the request
     * @param maxRetryCount max request retry count
     * @return Graph Store client instance
     */
    public static GraphStoreClient create(Client client, MediaTypes mediaTypes, URI endpoint, long defaultDelayMillis, int maxRetryCount)
    {
        return new GraphStoreClient(client, mediaTypes, endpoint, defaultDelayMillis, maxRetryCount);
    }
   
    /**
     * Factory method that accepts HTTP client and media types.
     * 
     * @param client HTTP client
     * @param mediaTypes registry of supported readable/writable media types
     * @param endpoint endpoint URL (optional)
     * @return Graph Store client instance
     */
    public static GraphStoreClient create(Client client, MediaTypes mediaTypes, URI endpoint)
    {
        return new GraphStoreClient(client, mediaTypes, endpoint);
    }
    
    /**
     * Factory method that accepts HTTP client and media types.
     * 
     * @param client HTTP client
     * @param mediaTypes registry of supported readable/writable media types
     * @return Graph Store client instance
     */
    public static GraphStoreClient create(Client client, MediaTypes mediaTypes)
    {
        return new GraphStoreClient(client, mediaTypes);
    }
    
    /**
     * Builder method that delegates the authenticated agent.
     * It uses client request filters.
     * 
     * @param baseURI application's base URI
     * @param agentContext agent's auth context
     * @param isDataspace tells whether a URI is on the origin of one of this instance's dataspaces
     * @return client instance
     */
    public GraphStoreClient delegation(URI baseURI, AgentContext agentContext, Predicate<URI> isDataspace)
    {
        this.baseURI = baseURI;
        this.agentContext = agentContext;
        this.isDataspace = isDataspace;
        return this;
    }

    /**
     * Creates web target for URI. The agent is delegated when the request goes to a dataspace origin.
     *
     * @param uri target URI
     * @return web target
     */
    @Override
    protected WebTarget getWebTarget(URI uri)
    {
        WebTarget webTarget = super.getWebTarget(uri);

        if (getAgentContext() != null && isDataspace != null)
            delegate(webTarget, getAgentContext(), isDataspace.test(webTarget.getUri()), getBaseURI().getPath());

        return webTarget;
    }

    /**
     * Registers the delegation of the agent on a request to one of this instance's dataspaces: the
     * <code>On-Behalf-Of</code> header, and for an ID token agent also the token cookie.
     * Requests to other origins carry neither.
     *
     * @param target outbound web target
     * @param agentContext agent's auth context, or null if anonymous
     * @param isDataspace true if the target is on the origin of one of this instance's dataspaces
     * @param cookiePath path of the delegated ID token cookie
     * @return the web target
     */
    public static WebTarget delegate(WebTarget target, AgentContext agentContext, boolean isDataspace, String cookiePath)
    {
        if (agentContext == null || !isDataspace) return target;

        if (agentContext instanceof IDTokenSecurityContext idTokenContext)
            target.register(new IDTokenDelegationFilter(idTokenContext.getAgent(), idTokenContext.getJWTToken(), cookiePath, null));
        else if (agentContext instanceof WebIDSecurityContext webIDContext)
            target.register(new WebIDDelegationFilter(webIDContext.getAgent()));

        return target;
    }
    
    @Override
    protected Invocation.Builder applyHeaders(Invocation.Builder builder, MultivaluedMap<String, Object> headers)
    {
        if (headers != null)
            for (Map.Entry<String, List<Object>> entry : headers.entrySet())
                for (Object value : entry.getValue())
                    builder = builder.header(entry.getKey(), value);
        
        return builder.header(HttpHeaders.USER_AGENT, getUserAgentHeaderValue());
    }
    
    @Override
    public Response get(URI uri, jakarta.ws.rs.core.MediaType[] acceptedTypes, MultivaluedMap<String, Object> headers)
    {
        return new RetryAfterHelper(getDefaultDelayMillis(), getMaxRetryCount()).invokeWithRetry(() ->
            applyHeaders(getWebTarget(uri).request(acceptedTypes), headers).get());
    }
   
    /**
     * Sends a GET request to the given URI, following redirects with the given client.
     * Each hop is retried on <code>Retry-After</code> like {@link #get(URI, jakarta.ws.rs.core.MediaType[], MultivaluedMap)}.
     *
     * @param redirectingClient follows and validates redirects
     * @param uri the first URI, validated by the caller
     * @param acceptedTypes accepted media types
     * @return the final response and its URI; the caller closes it
     * @throws IllegalStateException if this client addresses graphs through an endpoint
     */
    public RedirectingClient.Result get(RedirectingClient redirectingClient, URI uri, jakarta.ws.rs.core.MediaType[] acceptedTypes)
    {
        if (getEndpoint() != null) throw new IllegalStateException("Redirects are only followed by a client without an endpoint");

        return redirectingClient.get(this::getWebTarget, uri, target ->
            new RetryAfterHelper(getDefaultDelayMillis(), getMaxRetryCount()).invokeWithRetry(() ->
                applyHeaders(target.request(acceptedTypes), null).get()));
    }

    /**
     * Reads the RDF document at the given URI, following redirects with the given client.
     * Relative URIs resolve against the requested URI, as without redirects.
     *
     * @param redirectingClient follows and validates redirects
     * @param uri the first URI, validated by the caller
     * @return the document's model
     * @throws NotFoundException if the document is not found
     */
    public Model getModel(RedirectingClient redirectingClient, String uri)
    {
        try (RedirectingClient.Result result = get(redirectingClient, URI.create(uri), getReadableMediaTypes(Model.class)))
        {
            if (result.response().getStatus() == Response.Status.NOT_FOUND.getStatusCode()) throw new NotFoundException();

            result.response().getHeaders().putSingle(ModelProvider.REQUEST_URI_HEADER, uri);
            return result.response().readEntity(Model.class);
        }
    }

    @Override
    public Response post(URI uri, Entity entity, jakarta.ws.rs.core.MediaType[] acceptedTypes, MultivaluedMap<String, Object> headers)
    {
        return new RetryAfterHelper(getDefaultDelayMillis(), getMaxRetryCount()).invokeWithRetry(() ->
            applyHeaders(getWebTarget(uri).request(acceptedTypes), headers).post(entity));
    }
    
    @Override
    public Response put(URI uri, Entity entity, jakarta.ws.rs.core.MediaType[] acceptedTypes, MultivaluedMap<String, Object> headers)
    {
        return new RetryAfterHelper(getDefaultDelayMillis(), getMaxRetryCount()).invokeWithRetry(() ->
            applyHeaders(getWebTarget(uri).request(acceptedTypes), headers).put(entity));
    }
    
    @Override
    public Response delete(URI uri, jakarta.ws.rs.core.MediaType[] acceptedTypes, MultivaluedMap<String, String> params, MultivaluedMap<String, Object> headers)
    {
        return new RetryAfterHelper(getDefaultDelayMillis(), getMaxRetryCount()).invokeWithRetry(() ->
            applyHeaders(getWebTarget(uri).request(acceptedTypes), headers).delete());
    }

    /**
     * Replaces the default graph. Fails unless the store answers with success.
     *
     * @param model the graph's new content
     * @throws UpstreamResponseException if the store answers with anything but success
     */
    @Override
    public void putModel(Model model)
    {
        try (Response response = put(null, Entity.entity(model, getDefaultMediaType()), new jakarta.ws.rs.core.MediaType[]{}))
        {
            written(null, response);
        }
    }

    /**
     * Replaces a named graph. Fails unless the store answers with success: a write the store did not store must
     * not be reported as done.
     *
     * @param uri graph URI
     * @param model the graph's new content
     * @throws UpstreamResponseException if the store answers with anything but success
     */
    @Override
    public void putModel(String uri, Model model)
    {
        try (Response response = put(URI.create(uri), Entity.entity(model, getDefaultMediaType())))
        {
            written(URI.create(uri), response);
        }
    }

    /**
     * Adds triples to the default graph. Fails unless the store answers with success.
     *
     * @param model triples to add
     * @throws UpstreamResponseException if the store answers with anything but success
     */
    @Override
    public void add(Model model)
    {
        try (Response response = post(null, Entity.entity(model, getDefaultMediaType()), new jakarta.ws.rs.core.MediaType[]{}))
        {
            written(null, response);
        }
    }

    /**
     * Adds triples to a named graph. Fails unless the store answers with success.
     *
     * @param uri graph URI
     * @param model triples to add
     * @throws NotFoundException if the store answers <code>404 Not Found</code>
     * @throws UpstreamResponseException if the store answers with anything else but success
     */
    @Override
    public void add(String uri, Model model)
    {
        try (Response response = post(URI.create(uri), Entity.entity(model, getDefaultMediaType())))
        {
            // some endpoints might include response body which will not cause NotFoundException in Jersey
            if (response.getStatus() == Response.Status.NOT_FOUND.getStatusCode()) throw new NotFoundException();
            written(URI.create(uri), response);
        }
    }

    /**
     * Deletes the default graph. Fails unless the store answers with success.
     *
     * @throws UpstreamResponseException if the store answers with anything but success
     */
    @Override
    public void deleteDefault()
    {
        try (Response response = delete(null))
        {
            written(null, response);
        }
    }

    /**
     * Deletes a named graph. Fails unless the store answers with success.
     *
     * @param uri graph URI
     * @throws NotFoundException if the store answers <code>404 Not Found</code>
     * @throws UpstreamResponseException if the store answers with anything else but success
     */
    @Override
    public void deleteModel(String uri)
    {
        try (Response response = delete(URI.create(uri)))
        {
            // some endpoints might include response body which will not cause NotFoundException in Jersey
            if (response.getStatus() == Response.Status.NOT_FOUND.getStatusCode()) throw new NotFoundException();
            written(URI.create(uri), response);
        }
    }

    /**
     * Checks the store's answer to a write. Anything but success means the write may not have been stored: a
     * <code>5xx</code> from the store, or from a proxy in front of it that could not pass the request on. The caller
     * closes the response.
     *
     * @param graph graph URI, or <code>null</code> for the default graph
     * @param response the store's response
     * @throws UpstreamResponseException if the response is not successful; the request it fails answers
     * <code>502 Bad Gateway</code>
     */
    protected void written(URI graph, Response response)
    {
        if (response.getStatusInfo().getFamily() == Response.Status.Family.SUCCESSFUL) return;

        URI uri = getEndpoint() != null ? getEndpoint() : graph;
        if (log.isErrorEnabled()) log.error("Graph Store write of graph <{}> failed with status {}", graph, response.getStatus());
        throw new UpstreamResponseException(uri, response.getStatusInfo(), response.getMediaType());
    }

    /**
     * Sends a PATCH request with SPARQL UPDATE to the specified graph URI.
     *
     * @param uri the target graph URI
     * @param updateRequest the SPARQL UPDATE request
     * @return the HTTP response
     */
    public Response patch(URI uri, UpdateRequest updateRequest)
    {
        if (updateRequest == null) throw new IllegalArgumentException("UpdateRequest cannot be null");

        WebTarget webTarget = getWebTarget(uri);
        String updateString = updateRequest.toString();

        return new RetryAfterHelper(getDefaultDelayMillis(), getMaxRetryCount()).invokeWithRetry(() ->
            webTarget.request().method(PATCH, Entity.entity(updateString, com.atomgraph.linkeddatahub.MediaType.APPLICATION_SPARQL_UPDATE_TYPE)));
    }

    /**
     * Returns the application's base URI.
     *
     * @return base URI
     */
    public URI getBaseURI()
    {
        return baseURI;
    }
    
    /**
     * Returns the authenticated agent's context.
     * 
     * @return agent context
     */
    public AgentContext getAgentContext()
    {
        return agentContext;
    }
    
    /**
     * Returns the value of the <code>User-Agent</code> request header.
     * 
     * @return header value
     */
    public String getUserAgentHeaderValue()
    {
        return USER_AGENT;
    }
    
    /**
     * Returns default period the client waits before retrying the request
     * 
     * @return millisecond amount
     */
    public long getDefaultDelayMillis()
    {
        return defaultDelayMillis;
    }
    
    /**
     * Returns the maximum amount of request retries
     * 
     * @return max request retry count
     */
    public int getMaxRetryCount()
    {
        return maxRetryCount;
    }
    
}
