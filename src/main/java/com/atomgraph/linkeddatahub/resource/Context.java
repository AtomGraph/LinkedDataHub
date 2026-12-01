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

import com.atomgraph.client.util.HTMLMediaTypePredicate;
import com.atomgraph.core.MediaTypes;
import com.atomgraph.linkeddatahub.server.util.EntityTags;
import com.atomgraph.linkeddatahub.server.util.PublicContext;
import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.BadRequestException;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.FormParam;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.POST;
import static com.atomgraph.core.model.SPARQLEndpoint.UPDATE;
import java.util.Set;
import org.apache.jena.update.UpdateRequest;
import static com.atomgraph.core.model.SPARQLEndpoint.DEFAULT_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.NAMED_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.QUERY;
import com.atomgraph.core.model.impl.SPARQLEndpointImpl;
import com.atomgraph.core.model.impl.dataset.ServiceImpl;
import java.net.URI;
import java.util.List;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.Query;
import org.apache.jena.query.QueryFactory;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.CacheControl;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import java.util.ArrayList;
import org.apache.jena.rdf.model.Model;

/**
 * JAX-RS resource serving the public dataspace context: every dataspace of this deployment, its type, title, origin,
 * ontology and stylesheet, and the <code>lds:admin</code> pairing of each end-user dataspace.
 * <p>
 * Served at <code>/context</code> on every dataspace and readable by anyone, since {@link PublicContext} withholds the
 * services and credentials the context dataset also holds. The client-side stylesheet preloads it, and HTTP clients
 * dereference it like any other document. Given a SPARQL query (<code>?query=</code>), it is a read-only endpoint over
 * the same public context, as <code>/ns</code> is over the ontology: a view's query whose service is
 * <code>/context</code> lists the deployment's dataspaces as any other results.
 * <p>
 * Anyone may POST here (the public authorization of <code>/context</code> grants <code>acl:Append</code>, as a SPARQL
 * query is POSTed), so every POST of this resource only answers a query: an update is refused, data has no handler. A
 * method that changes the context - LinkedDataHub-Cloud's PATCH - needs <code>acl:Write</code>, which the public do not
 * have; a POST that wrote must not be added here.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class Context
{

    private final com.atomgraph.linkeddatahub.Application system;
    private final MediaTypes mediaTypes;
    private final Request request;
    private final HttpHeaders httpHeaders;
    private final UriInfo uriInfo;

    /**
     * Constructs the context resource.
     *
     * @param system the system application
     * @param mediaTypes registry of the media types models are written in
     * @param request JAX-RS request context
     * @param httpHeaders request headers
     * @param uriInfo request URI information
     */
    @Inject
    public Context(com.atomgraph.linkeddatahub.Application system, MediaTypes mediaTypes, @jakarta.ws.rs.core.Context Request request, @jakarta.ws.rs.core.Context HttpHeaders httpHeaders, @jakarta.ws.rs.core.Context UriInfo uriInfo)
    {
        this.system = system;
        this.mediaTypes = mediaTypes;
        this.request = request;
        this.httpHeaders = httpHeaders;
        this.uriInfo = uriInfo;
    }

    /**
     * Returns the public dataspace context, or a SPARQL query's result over it.
     * The context changes at runtime (a new dataspace, a settings update), so caches revalidate it on every use.
     *
     * @param query SPARQL query (optional): without one the context itself is returned
     * @param defaultGraphUris default graph URIs (ignored: the public context is one graph)
     * @param namedGraphUris named graph URIs (ignored)
     * @return the context as RDF, or the query's result
     */
    @GET
    public Response get(@QueryParam(QUERY) Query query,
            @QueryParam(DEFAULT_GRAPH_URI) List<URI> defaultGraphUris, @QueryParam(NAMED_GRAPH_URI) List<URI> namedGraphUris)
    {
        Model context = PublicContext.of(getSystem().getContextModel(), getSystem().isEnableAssistant());
        CacheControl cacheControl = new CacheControl();
        cacheControl.setNoCache(true);
        if (query != null)
        {
            // re-parse query to set explicit fallback base URI, as <ns> does
            query = QueryFactory.create(query.toString(), getUriInfo().getAbsolutePath().toString());
            Response result = new SPARQLEndpointImpl(getRequest(), getHttpHeaders(), getUriInfo(),
                    new ServiceImpl(DatasetFactory.create(context), getMediaTypes()), getMediaTypes()).
                get(query, defaultGraphUris, namedGraphUris);
            return Response.fromResponse(result).cacheControl(cacheControl).build();
        }

        // negotiated, conditional and Vary-ing the way the documents' responses are
        return new com.atomgraph.core.model.impl.Response(getRequest(), getHttpHeaders(),
                context,
                null,
                EntityTags.entityTag(getUriInfo().getAbsolutePath(), context),
                getMediaTypes().getWritable(Model.class),
                getSystem().getSupportedLanguages(),
                new ArrayList<>(),
                new HTMLMediaTypePredicate()).
            getResponseBuilder().
            cacheControl(cacheControl).
            build();
    }

    /**
     * Answers a SPARQL query POSTed as a form, as {@link #get} does; a form carrying an update is refused.
     *
     * @param queryString the query
     * @param updateString an update, refused
     * @param defaultGraphUris default graph URIs (ignored)
     * @param namedGraphUris named graph URIs (ignored)
     * @return the query's result over the public context
     */
    @POST
    @Consumes(com.atomgraph.core.MediaType.APPLICATION_FORM_URLENCODED)
    public Response post(@FormParam(QUERY) String queryString, @FormParam(UPDATE) String updateString,
            @FormParam(DEFAULT_GRAPH_URI) List<URI> defaultGraphUris, @FormParam(NAMED_GRAPH_URI) List<URI> namedGraphUris)
    {
        if (updateString != null) throw updateNotAllowed();
        if (queryString == null) throw new BadRequestException("SPARQL query string not provided");
        return get(QueryFactory.create(queryString, getUriInfo().getAbsolutePath().toString()), defaultGraphUris, namedGraphUris);
    }

    /**
     * Answers a SPARQL query POSTed as itself ({@code application/sparql-query}), as a view's block sends it, as {@link #get} does.
     *
     * @param query the query
     * @param defaultGraphUris default graph URIs (ignored)
     * @param namedGraphUris named graph URIs (ignored)
     * @return the query's result over the public context
     */
    @POST
    @Consumes(com.atomgraph.core.MediaType.APPLICATION_SPARQL_QUERY)
    public Response post(Query query, @QueryParam(DEFAULT_GRAPH_URI) List<URI> defaultGraphUris, @QueryParam(NAMED_GRAPH_URI) List<URI> namedGraphUris)
    {
        if (query == null) throw new BadRequestException("SPARQL query not provided");
        return get(query, defaultGraphUris, namedGraphUris);
    }

    /**
     * Refuses a SPARQL update: the context is changed through its own API, never by an update on this endpoint.
     *
     * @param update the update
     * @return never
     */
    @POST
    @Consumes(com.atomgraph.core.MediaType.APPLICATION_SPARQL_UPDATE)
    public Response post(UpdateRequest update)
    {
        throw updateNotAllowed();
    }

    /** The methods a SPARQL client may use here: queries by GET and POST, no updates. */
    public static final Set<String> ALLOWED_METHODS = Set.of(HttpMethod.GET, HttpMethod.HEAD, HttpMethod.OPTIONS, HttpMethod.POST);

    /**
     * Returns the exception refusing a SPARQL update, naming the methods this endpoint allows.
     *
     * @return method not allowed exception
     */
    public NotAllowedException updateNotAllowed()
    {
        return new NotAllowedException("SPARQL updates are not allowed on the <context> endpoint",
            Response.status(Response.Status.METHOD_NOT_ALLOWED).allow(ALLOWED_METHODS).build());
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

    /**
     * Returns the registry of the media types models are written in.
     * 
     * @return media types
     */
    public MediaTypes getMediaTypes()
    {
        return mediaTypes;
    }

    /**
     * Returns the JAX-RS request.
     *
     * @return request
     */
    public Request getRequest()
    {
        return request;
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
     * Returns the request URI information.
     *
     * @return URI info
     */
    public UriInfo getUriInfo()
    {
        return uriInfo;
    }

}
