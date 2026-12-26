/**
 *  Copyright 2019 Martynas Jusevičius <martynas@atomgraph.com>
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

import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import com.atomgraph.core.MediaTypes;
import static com.atomgraph.core.model.SPARQLEndpoint.DEFAULT_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.NAMED_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.QUERY;
import static com.atomgraph.core.model.SPARQLEndpoint.UPDATE;
import static com.atomgraph.core.model.SPARQLEndpoint.USING_GRAPH_URI;
import static com.atomgraph.core.model.SPARQLEndpoint.USING_NAMED_GRAPH_URI;
import com.atomgraph.core.model.impl.dataset.ServiceImpl;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.server.filter.request.OntologyFilter;
import com.atomgraph.linkeddatahub.server.model.impl.Dispatcher;
import com.atomgraph.linkeddatahub.server.model.impl.DocumentHierarchyGraphStoreImpl;
import com.atomgraph.linkeddatahub.server.util.OntologyRepository;
import java.net.URI;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import jakarta.inject.Inject;
import jakarta.ws.rs.BadRequestException;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.FormParam;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.core.Response.Status;
import jakarta.ws.rs.core.SecurityContext;
import jakarta.ws.rs.core.UriInfo;
import org.apache.jena.ontapi.model.OntModel;
import org.apache.jena.query.DatasetFactory;
import org.apache.jena.query.Query;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.update.UpdateRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * JAX-RS resource that serves in-memory ontology as a SPARQL endpoint.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class Namespace extends com.atomgraph.core.model.impl.SPARQLEndpointImpl
{

    private static final Logger log = LoggerFactory.getLogger(Namespace.class);

    /** The methods this read-only endpoint allows: queries by GET and form POST, but no updates */
    public static final Set<String> ALLOWED_METHODS = Set.of(HttpMethod.GET, HttpMethod.HEAD, HttpMethod.OPTIONS, HttpMethod.POST);

    private final URI uri;
    private final Dataspace application;
    private final OntModel ontology;
    private final com.atomgraph.linkeddatahub.Application system;

    /**
     * Constructs endpoint from the in-memory ontology model.
     *
     * @param request current request
     * @param httpHeaders request headers
     * @param uriInfo current request's URI info
     * @param application current end-user application
     * @param ontology application's ontology
     * @param mediaTypes registry of readable/writable media types
     * @param securityContext JAX-RS security context
     * @param system system application
     */
    @Inject
    public Namespace(@Context Request request, @Context HttpHeaders httpHeaders, @Context UriInfo uriInfo,
            Dataspace application, Optional<OntModel> ontology, MediaTypes mediaTypes,
            @Context SecurityContext securityContext, com.atomgraph.linkeddatahub.Application system)
    {
        super(request, httpHeaders, uriInfo, new ServiceImpl(DatasetFactory.create(ontology.get()), mediaTypes), mediaTypes);
        this.uri = uriInfo.getAbsolutePath();
        this.application = application;
        this.ontology = ontology.get();
        this.system = system;
    }

    /**
     * If SPARQL query is provided, returns its result over the in-memory namespace ontology graph.
     * If query is not provided, returns the graph of the ontology this address is the document of (which is
     * standalone, i.e. <em>not</em> the full ontology imports closure): the dataspace's namespace ontology on the
     * endpoint itself, and on a second-level document the ontology of the namespace's imports closure that the
     * document describes. A second-level address that is the document of no such ontology is not found, with a
     * query or without one.
     * A query is answered over the namespace's imports closure, whichever of the addresses it is sent to.
     * Constructor instances are instantiated client-side from the ontology's <code>spin:constructor</code>
     * queries (fetched with a SPARQL query on this endpoint).
     * The endpoint is not versioned: a request for one of its Mementos, its TimeMap or its TimeGate is not found.
     *
     * @param query SPARQL query string (optional)
     * @param defaultGraphUris default graph URI (ignored)
     * @param namedGraphUris named graph URIs (ignored)
     *
     * {@link com.atomgraph.linkeddatahub.server.model.impl.Dispatcher#getNamespace()}
     *
     * @return response
     */
    @Override
    @GET
    public Response get(@QueryParam(QUERY) Query query,
            @QueryParam(DEFAULT_GRAPH_URI) List<URI> defaultGraphUris, @QueryParam(NAMED_GRAPH_URI) List<URI> namedGraphUris)
    {
        checkNotVersioned(getUriInfo());
        String ontologyURI = getOntologyURI().
            orElseThrow(() -> new NotFoundException("No ontology of the namespace's imports closure has this document"));

        // if query param is not provided and the app is end-user, return the namespace ontology associated with this document
        if (query == null)
        {
            if (getDataspace().canAs(EndUserDataspace.class))
            {
                if (log.isDebugEnabled()) log.debug("Returning raw namespace ontology: {}", ontologyURI);
                // not returning the injected in-memory ontology because it is the full imports closure (a union view);
                // the shared repository serves the standalone raw ontology graph
                OntologyRepository repository = getSystem().getRepository(getDataspace().as(EndUserDataspace.class));
                return getResponseBuilder(org.apache.jena.rdf.model.ModelFactory.createModelForGraph(repository.get(ontologyURI))).build();
            }
            else throw new BadRequestException("SPARQL query string not provided");
        }
        
        // re-parse query to set explicit fallback base URI
        query = QueryFactory.create(query.toString(), getUriInfo().getAbsolutePath().toString());
        return super.get(query, defaultGraphUris, namedGraphUris);
    }
    
    @Override
    @POST
    @Consumes(com.atomgraph.core.MediaType.APPLICATION_FORM_URLENCODED)
    public Response post(@FormParam(QUERY) String queryString, @FormParam(UPDATE) String updateString,
            @FormParam(DEFAULT_GRAPH_URI) List<URI> defaultGraphUris, @FormParam(NAMED_GRAPH_URI) List<URI> namedGraphUris,
            @FormParam(USING_GRAPH_URI) List<URI> usingGraphUris, @FormParam(USING_NAMED_GRAPH_URI) List<URI> usingNamedGraphUris)
    {
        checkNotVersioned(getUriInfo());
        if (updateString != null) throw updateNotAllowed();
        if (getOntologyURI().isEmpty()) throw new NotFoundException("No ontology of the namespace's imports closure has this document");

        // re-parse query to set explicit fallback base URI
        queryString = QueryFactory.create(queryString, getUriInfo().getAbsolutePath().toString()).toString();
        return super.post(queryString, updateString, defaultGraphUris, namedGraphUris, usingGraphUris, usingNamedGraphUris);
    }
    
    @Override
    @POST
    @Consumes(com.atomgraph.core.MediaType.APPLICATION_SPARQL_UPDATE)
    public Response post(UpdateRequest update, @QueryParam(USING_GRAPH_URI) List<URI> usingGraphUris, @QueryParam(USING_NAMED_GRAPH_URI) List<URI> usingNamedGraphUris)
    {
        throw updateNotAllowed();
    }
    
    /**
     * Returns the IRI of the ontology that this resource is the document of.
     * The endpoint itself (<code>ns</code>) is the document of the dataspace's namespace ontology, whatever that is
     * named. A second-level document (<code>ns/{slug}</code>) is the document of the ontology in the namespace's
     * imports closure whose IRI, without its fragment, is this resource's URI: the closure is asked which ontologies
     * it holds, and nothing is made out of the request URI.
     *
     * @return ontology IRI, or empty if this is the document of no ontology in the closure
     * @see com.atomgraph.linkeddatahub.server.filter.request.OntologyFilter#getOntologyDocuments(org.apache.jena.graph.Graph)
     */
    public Optional<String> getOntologyURI()
    {
        // the application ontology MUST use a <ns> URI! This is the URI this ontology endpoint is deployed on by the Dispatcher class
        if (getURI().equals(getUriInfo().getBaseUriBuilder().path(Dispatcher.class, "getNamespace").build()))
            return Optional.of(getDataspace().getOntology().getURI());

        return Optional.ofNullable(OntologyFilter.getOntologyDocuments(getOntology().getGraph()).get(getURI().normalize()));
    }

    /**
     * Refuses a request for a Memento, the TimeMap or the TimeGate of this endpoint. It is not a document and is not
     * versioned, and the parameters would otherwise be ignored: a request for an old version would be answered with
     * the current ontology.
     *
     * @param uriInfo URI info of the request
     * @throws NotFoundException if the request carries a <code>version</code>, <code>timemap</code> or <code>timegate</code> parameter
     */
    public static void checkNotVersioned(UriInfo uriInfo)
    {
        if (DocumentHierarchyGraphStoreImpl.isSnapshotRequest(uriInfo))
            throw new NotFoundException("The <ns> endpoint is not versioned: it has no Mementos, TimeMap or TimeGate");
    }

    /**
     * Returns the exception rejecting a SPARQL update, which names the methods this endpoint allows.
     * 
     * @return method not allowed exception
     */
    public NotAllowedException updateNotAllowed()
    {
        return new NotAllowedException("SPARQL updates are not allowed on the <ns> endpoint",
            Response.status(Status.METHOD_NOT_ALLOWED).allow(ALLOWED_METHODS).build());
    }
    
    /**
     * Returns URI of this resource.
     * 
     * @return resource URI
     */
    public URI getURI()
    {
        return uri;
    }
    
    /**
     * Returns the current application.
     * 
     * @return application resource
     */
    public Dataspace getDataspace()
    {
        return application;
    }
    
    /**
     * Returns the ontology of the current application.
     * 
     * @return application ontology
     */
    public OntModel getOntology()
    {
        return ontology;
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
    
}