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
import static com.atomgraph.core.model.SPARQLEndpoint.DEFAULT_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.NAMED_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.QUERY;
import com.atomgraph.core.model.impl.SPARQLEndpointImpl;
import com.atomgraph.core.model.impl.dataset.ServiceImpl;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.server.model.impl.Dispatcher;
import com.atomgraph.linkeddatahub.server.util.ClassStatistics;
import com.atomgraph.linkeddatahub.server.util.EntityTags;
import com.atomgraph.linkeddatahub.vocabulary.VoID;
import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.core.CacheControl;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.Query;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.RDF;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The dataspace's VoID description, at the well-known URI VoID registers (<code>/.well-known/void</code>): its dataset,
 * the SPARQL endpoint it is queried at, and its instances per class as class partitions, which the platform keeps
 * in a file outside the store and current as documents are written ({@link ClassStatistics}). Every response links to the dataset it describes
 * (<code>Link: &lt;…/.well-known/void#dataset&gt;; rel="void:inDataset"</code>), and, like <code>/context</code>, it
 * answers a SPARQL query over itself: the drawer's class list asks it for the largest classes instead of counting every
 * typed resource in the store. Readable by whoever may query the endpoint, since that is who could count the classes
 * there (AuthorizationFilter).
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class DatasetDescription
{

    private static final Logger log = LoggerFactory.getLogger(DatasetDescription.class);

    /** The fragment that identifies the dataset in its description */
    public static final String DATASET_FRAGMENT = "dataset";

    private final Dataspace dataspace;
    private final com.atomgraph.linkeddatahub.Application system;
    private final MediaTypes mediaTypes;
    private final Request request;
    private final HttpHeaders httpHeaders;
    private final UriInfo uriInfo;

    /**
     * Constructs the description resource.
     *
     * @param dataspace the dataspace described
     * @param system the system application
     * @param mediaTypes registry of the media types models are written in
     * @param request JAX-RS request context
     * @param httpHeaders request headers
     * @param uriInfo request URI information
     */
    @Inject
    public DatasetDescription(Dataspace dataspace, com.atomgraph.linkeddatahub.Application system, MediaTypes mediaTypes,
            @jakarta.ws.rs.core.Context Request request, @jakarta.ws.rs.core.Context HttpHeaders httpHeaders, @jakarta.ws.rs.core.Context UriInfo uriInfo)
    {
        this.dataspace = dataspace;
        this.system = system;
        this.mediaTypes = mediaTypes;
        this.request = request;
        this.httpHeaders = httpHeaders;
        this.uriInfo = uriInfo;
    }

    /**
     * Returns the description, or a SPARQL query's result over it.
     * The counts change with every write, so caches revalidate it on every use.
     *
     * @param query SPARQL query (optional): without one the description itself is returned
     * @param defaultGraphUris default graph URIs (ignored: the description is one graph)
     * @param namedGraphUris named graph URIs (ignored)
     * @return the description as RDF, or the query's result
     */
    @GET
    public Response get(@QueryParam(QUERY) Query query,
            @QueryParam(DEFAULT_GRAPH_URI) List<URI> defaultGraphUris, @QueryParam(NAMED_GRAPH_URI) List<URI> namedGraphUris)
    {
        Model description = getDescription();
        CacheControl cacheControl = new CacheControl();
        cacheControl.setNoCache(true);
        if (query != null)
        {
            // re-parse query to set explicit fallback base URI, as /context does
            query = QueryFactory.create(query.toString(), getUriInfo().getAbsolutePath().toString());
            Response result = new SPARQLEndpointImpl(getRequest(), getHttpHeaders(), getUriInfo(),
                    new ServiceImpl(DatasetFactory.create(description), getMediaTypes()), getMediaTypes()).
                get(query, defaultGraphUris, namedGraphUris);
            return Response.fromResponse(result).cacheControl(cacheControl).build();
        }

        return new com.atomgraph.core.model.impl.Response(getRequest(), getHttpHeaders(),
                description,
                null,
                EntityTags.entityTag(getUriInfo().getAbsolutePath(), description),
                getMediaTypes().getWritable(Model.class),
                getSystem().getSupportedLanguages(),
                new ArrayList<>(),
                new HTMLMediaTypePredicate()).
            getResponseBuilder().
            cacheControl(cacheControl).
            build();
    }

    /**
     * Returns the description: the dataset, its endpoint and its class partitions as they are kept for its store. A
     * store without counts, or whose counts cannot be read, is described without partitions.
     *
     * @return description model
     */
    public Model getDescription()
    {
        Resource dataset = org.apache.jena.rdf.model.ResourceFactory.createResource(getDatasetURI(getUriInfo().getBaseUriBuilder()).toString());
        Model description;
        try
        {
            description = getSystem().getClassStatistics().describe(ClassStatistics.key(getDataspace().getService().getSPARQLEndpoint().getURI()), dataset);
        }
        catch (java.io.IOException ex)
        {
            if (log.isWarnEnabled()) log.warn("Class statistics of <{}> not read: {}", getDataspace().getService().getSPARQLEndpoint(), ex.getMessage());
            description = org.apache.jena.rdf.model.ModelFactory.createDefaultModel();
        }

        description.add(dataset, RDF.type, VoID.Dataset).
            add(dataset, VoID.sparqlEndpoint, description.createResource(getUriInfo().getBaseUriBuilder().path(Dispatcher.class, "getSPARQLEndpoint").build().toString()));

        return description;
    }

    /**
     * Returns the URI of the dataset a dataspace's description is of, which responses link to.
     *
     * @param baseUriBuilder builder of the dataspace's base URI
     * @return dataset URI
     */
    public static URI getDatasetURI(UriBuilder baseUriBuilder)
    {
        return baseUriBuilder.path(Dispatcher.class, "getDatasetDescription").fragment(DATASET_FRAGMENT).build();
    }

    /**
     * Returns the described dataspace.
     *
     * @return dataspace
     */
    public Dataspace getDataspace()
    {
        return dataspace;
    }

    /**
     * Returns the system application.
     *
     * @return JAX-RS application
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }

    /**
     * Returns the registry of media types.
     *
     * @return media types
     */
    public MediaTypes getMediaTypes()
    {
        return mediaTypes;
    }

    /**
     * Returns the request context.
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
     * @return headers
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
