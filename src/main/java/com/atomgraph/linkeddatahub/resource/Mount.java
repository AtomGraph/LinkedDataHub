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
package com.atomgraph.linkeddatahub.resource;

import com.atomgraph.core.exception.BadGatewayException;
import jakarta.inject.Inject;
import jakarta.ws.rs.DELETE;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.HEAD;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.PATCH;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.PUT;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.client.Invocation;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.StreamingOutput;
import jakarta.ws.rs.core.UriInfo;
import java.io.InputStream;
import java.net.URI;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * JAX-RS resource serving a mounted URI: the request is forwarded to the mount's target, and the target's answer is
 * returned with its body streamed, never parsed.
 * <p>
 * It is reached like any other resource, after {@link com.atomgraph.linkeddatahub.server.filter.request.AuthenticationFilter}
 * and {@link com.atomgraph.linkeddatahub.server.filter.request.AuthorizationFilter}, which authorize the request by its
 * method against its own URI, as any other: they have no mount case. Unlike the Linked Data proxy ({@code ?uri=}), which fetches what a reader names and
 * converts it, a mount forwards to a target the administrator declared:
 * <ul>
 *   <li>every method, with the request's content and conditional headers and its body; never its credentials;</li>
 *   <li>the target's status and end-to-end headers back, its entity tag among them, and its body copied as it arrives,
 *       with no length limit, as an upload is served ({@link com.atomgraph.linkeddatahub.resource.upload.Item});</li>
 *   <li>a reader who hangs up closes the target's stream; the client's socket timeout bounds the wait between chunks;</li>
 *   <li>the target is reached directly: it is not named by a reader, so it is not held to the proxy's URL checks.</li>
 * </ul>
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see com.atomgraph.linkeddatahub.dataspaces.model.Mount
 */
public class Mount
{

    private static final Logger log = LoggerFactory.getLogger(Mount.class);

    /**
     * Request headers forwarded to the target: what the body is and what is accepted back, and the preconditions, which
     * the target evaluates against its own validators. Not the credentials (<code>Authorization</code>,
     * <code>Cookie</code>, the client certificate), which are the platform's to check, nor hop-by-hop headers, nor
     * <code>Accept-Encoding</code>: the connector negotiates and decodes the encoding itself.
     */
    public static final Set<String> FORWARDED_REQUEST_HEADERS = Set.of(
        HttpHeaders.ACCEPT,
        HttpHeaders.ACCEPT_LANGUAGE,
        HttpHeaders.CONTENT_LANGUAGE,
        HttpHeaders.CONTENT_ENCODING,
        HttpHeaders.IF_MATCH,
        HttpHeaders.IF_NONE_MATCH,
        HttpHeaders.IF_MODIFIED_SINCE,
        HttpHeaders.IF_UNMODIFIED_SINCE,
        "If-Range",
        "Range");
    /**
     * End-to-end response headers returned from the target. Not hop-by-hop or framing headers, which the container sets
     * for the streamed body, nor cookies, nor the target's security policy, which is bound to its own origin.
     */
    public static final Set<String> FORWARDED_RESPONSE_HEADERS = Set.of(
        HttpHeaders.CONTENT_TYPE,
        HttpHeaders.CONTENT_LANGUAGE,
        HttpHeaders.CONTENT_DISPOSITION,
        HttpHeaders.CONTENT_LOCATION,
        HttpHeaders.ETAG,
        HttpHeaders.LAST_MODIFIED,
        HttpHeaders.CACHE_CONTROL,
        HttpHeaders.EXPIRES,
        HttpHeaders.VARY,
        HttpHeaders.LINK,
        HttpHeaders.LOCATION,
        HttpHeaders.RETRY_AFTER,
        HttpHeaders.ALLOW,
        "Accept-Ranges",
        "Content-Range",
        "Age");
    /**
     * The policy the target's bytes are served with, as an upload's are: they are the target's, served from this origin,
     * so they must run nothing and load nothing here.
     */
    public static final String SANDBOX_POLICY = "default-src 'none'; sandbox";

    private final com.atomgraph.linkeddatahub.dataspaces.model.Mount mount;
    private final UriInfo uriInfo;
    private final HttpHeaders httpHeaders;
    private final com.atomgraph.linkeddatahub.Application system;

    /**
     * Constructs the resource for a request that matched a mount.
     *
     * @param mount the matched mount
     * @param uriInfo request URI information
     * @param httpHeaders request headers
     * @param system the system application
     */
    @Inject
    public Mount(Optional<com.atomgraph.linkeddatahub.dataspaces.model.Mount> mount, @Context UriInfo uriInfo, @Context HttpHeaders httpHeaders,
            com.atomgraph.linkeddatahub.Application system)
    {
        if (mount.isEmpty()) throw new NotFoundException("The request URI is not mounted");
        
        this.mount = mount.get();
        this.uriInfo = uriInfo;
        this.httpHeaders = httpHeaders;
        this.system = system;
    }

    /**
     * Forwards a <code>GET</code>.
     *
     * @return the target's response
     */
    @GET
    public Response get()
    {
        return forward(HttpMethod.GET, null);
    }

    /**
     * Forwards a <code>HEAD</code>, so that the target is not asked for a body only to drop it.
     *
     * @return the target's response, with no body
     */
    @HEAD
    public Response head()
    {
        return forward(HttpMethod.HEAD, null);
    }

    /**
     * Forwards a <code>POST</code> with its body.
     *
     * @param body request body
     * @return the target's response
     */
    @POST
    public Response post(InputStream body)
    {
        return forward(HttpMethod.POST, body);
    }

    /**
     * Forwards a <code>PUT</code> with its body.
     *
     * @param body request body
     * @return the target's response
     */
    @PUT
    public Response put(InputStream body)
    {
        return forward(HttpMethod.PUT, body);
    }

    /**
     * Forwards a <code>PATCH</code> with its body.
     *
     * @param body request body
     * @return the target's response
     */
    @PATCH
    public Response patch(InputStream body)
    {
        return forward(HttpMethod.PATCH, body);
    }

    /**
     * Forwards a <code>DELETE</code>.
     *
     * @return the target's response
     */
    @DELETE
    public Response delete()
    {
        return forward(HttpMethod.DELETE, null);
    }

    /**
     * Forwards the request to the mount's target and returns its answer.
     *
     * @param method HTTP method
     * @param body request body, or <code>null</code> for a method without one
     * @return the target's response, its body streamed
     */
    public Response forward(String method, InputStream body)
    {
        URI target = getMount().getTarget(getUriInfo().getRequestUri());
        if (log.isDebugEnabled()) log.debug("Forwarding {} <{}> to mount target <{}>", method, getUriInfo().getRequestUri(), target);

        Invocation.Builder builder = getSystem().getMountClient().target(target).request();
        for (String name : FORWARDED_REQUEST_HEADERS)
        {
            List<String> values = getHttpHeaders().getRequestHeader(name);
            if (values != null) values.forEach(value -> builder.header(name, value));
        }

        final Response upstream;
        try
        {
            if (body != null)
            {
                MediaType mediaType = getHttpHeaders().getMediaType() != null ? getHttpHeaders().getMediaType() : MediaType.APPLICATION_OCTET_STREAM_TYPE;
                upstream = builder.method(method, Entity.entity(body, mediaType));
            }
            else upstream = builder.method(method);
        }
        catch (ProcessingException ex)
        {
            if (log.isWarnEnabled()) log.warn("Mount target <{}> could not be reached", target, ex);
            throw new BadGatewayException(ex);
        }

        return getResponse(upstream, HttpMethod.HEAD.equals(method));
    }

    /**
     * Builds the response to the reader from the target's: its status, its end-to-end headers and its body, copied to
     * the reader as it arrives.
     *
     * @param upstream the target's response, closed once its body is copied or found absent
     * @param noBody true if the response carries no body, as for <code>HEAD</code>
     * @return response
     */
    public static Response getResponse(Response upstream, boolean noBody)
    {
        Response.ResponseBuilder rb = Response.status(upstream.getStatus());
        for (String name : FORWARDED_RESPONSE_HEADERS)
        {
            List<String> values = upstream.getStringHeaders().get(name);
            if (values != null) values.forEach(value -> rb.header(name, value));
        }
        rb.header("Content-Security-Policy", SANDBOX_POLICY);

        if (noBody || !upstream.hasEntity())
        {
            upstream.close();
            return rb.build();
        }

        StreamingOutput output = out ->
        {
            // the reader hanging up fails the write, and closing the response then drops the target's connection
            try (upstream; InputStream in = upstream.readEntity(InputStream.class))
            {
                in.transferTo(out);
            }
        };
        return rb.entity(output).build();
    }

    /**
     * Returns the matched mount.
     *
     * @return mount
     */
    public com.atomgraph.linkeddatahub.dataspaces.model.Mount getMount()
    {
        return mount;
    }

    /**
     * Returns the request URI information.
     *
     * @return URI info
     */
    public UriInfo getUriInfo()
    {
        return uriInfo;
    }

    /**
     * Returns the request headers.
     *
     * @return HTTP headers
     */
    public HttpHeaders getHttpHeaders()
    {
        return httpHeaders;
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
