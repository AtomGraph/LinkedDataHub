/**
 *  Copyright 2020 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.imports;

import com.atomgraph.client.MediaTypes;
import com.atomgraph.core.model.DatasetAccessor;
import com.atomgraph.linkeddatahub.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.client.RedirectingClient;
import com.atomgraph.linkeddatahub.imports.stream.RDFGraphStoreOutput;
import com.atomgraph.linkeddatahub.imports.stream.csv.CSVGraphStoreOutput;
import com.atomgraph.linkeddatahub.imports.stream.csv.CSVGraphStoreOutputWriter;
import com.atomgraph.linkeddatahub.imports.stream.csv.ClientResponseSupplier;
import com.atomgraph.linkeddatahub.imports.stream.StreamRDFOutputWriter;
import com.atomgraph.linkeddatahub.model.CSVImport;
import com.atomgraph.linkeddatahub.model.Import;
import com.atomgraph.linkeddatahub.model.RDFImport;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.server.exception.ImportException;
import com.atomgraph.linkeddatahub.server.util.Skolemizer;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import com.atomgraph.linkeddatahub.vocabulary.PROV;
import com.atomgraph.linkeddatahub.vocabulary.VoID;
import com.univocity.parsers.common.TextParsingException;
import java.net.URI;
import java.util.Calendar;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutorService;
import java.util.function.Consumer;
import java.util.function.Function;
import java.util.function.Supplier;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.core.UriBuilder;
import org.apache.jena.query.Dataset;
import org.apache.jena.query.ParameterizedSparqlString;
import org.apache.jena.query.Query;
import org.apache.jena.query.Syntax;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.DCTerms;
import org.apache.jena.vocabulary.RDF;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Executor class for CSV and RDF imports.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ImportExecutor
{

    private static final Logger log = LoggerFactory.getLogger(ImportExecutor.class);

    /** CSV media type */
    public static final jakarta.ws.rs.core.MediaType TEXT_CSV_TYPE = MediaType.valueOf("text/csv");
    /** MS Excel media type */
    public static final jakarta.ws.rs.core.MediaType VNDMS_EXCEL_TYPE = MediaType.valueOf("application/vnd.ms-excel; q=0.4");
    /** Fallback media type */
    public static final jakarta.ws.rs.core.MediaType OCTET_STREAM_TYPE = MediaType.valueOf("application/octet-stream; q=0.1");
    /** An array of supported CSV media types */
    public static final jakarta.ws.rs.core.MediaType[] CSV_MEDIA_TYPES = { TEXT_CSV_TYPE, VNDMS_EXCEL_TYPE, OCTET_STREAM_TYPE };
    /** An array of supported RDF media types */
    public static final jakarta.ws.rs.core.MediaType[] RDF_MEDIA_TYPES = Stream.concat(MediaTypes.READABLE.get(Model.class).stream(), MediaTypes.READABLE.get(Dataset.class).stream()).
        collect(Collectors.toList()).
        toArray(jakarta.ws.rs.core.MediaType[]::new);

    private final ExecutorService execService;
    private final com.atomgraph.linkeddatahub.dataspaces.model.Dataspace dataspace;

    /**
     * Construct executor from thread pool.
     *
     * @param execService thread pool service
     */
    public ImportExecutor(ExecutorService execService)
    {
        this(execService, null);
    }

    /**
     * Construct executor from thread pool, for imports into a dataspace whose documents may be versioned.
     *
     * @param execService thread pool service
     * @param dataspace the dataspace the imports belong to, or null
     */
    public ImportExecutor(ExecutorService execService, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace dataspace)
    {
        this.execService = execService;
        this.dataspace = dataspace;
    }

    /**
     * Executes CSV import.
     *
     * @param service application's SPARQL service
     * @param adminService admin application's SPARQL service
     * @param system system application
     * @param appBaseURI application's base URI
     * @param gsc Graph Store client
     * @param csvImport CSV import resource
     */
    public void start(Service service, Service adminService, com.atomgraph.linkeddatahub.Application system, String appBaseURI, GraphStoreClient gsc, CSVImport csvImport)
    {
        if (csvImport == null) throw new IllegalArgumentException("CSVImport cannot be null");
        if (log.isDebugEnabled()) log.debug("Submitting new import to thread pool: {}", csvImport.toString());

        // LNK-002: validate the attacker-controlled import URIs to prevent SSRF before dereferencing them
        system.getURLValidator().validate(URI.create(csvImport.getFile().getURI()));
        system.getURLValidator().validate(URI.create(csvImport.getQuery().getURI())); // query is required on CSVImport
        RedirectingClient redirectingClient = new RedirectingClient(system.getURLValidator()); // validates redirect hops

        Resource provImport = ModelFactory.createDefaultModel().createResource(csvImport.getURI()).
                addProperty(PROV.startedAtTime, csvImport.getModel().createTypedLiteral(Calendar.getInstance()));

        String queryBaseURI = csvImport.getFile().getURI(); // file URI becomes the query base URI
        QueryLoader queryLoader = new QueryLoader(URI.create(csvImport.getQuery().getURI()), queryBaseURI, Syntax.syntaxARQ, gsc, redirectingClient);
        ParameterizedSparqlString pss = new ParameterizedSparqlString(queryLoader.get().toString(), queryBaseURI);
        pss.setIri(LDS.base.getLocalName(), appBaseURI); // app's base URI becomes $base
        final Query query = pss.asQuery();

        Supplier<Response> fileSupplier = new ClientResponseSupplier(gsc, redirectingClient, CSV_MEDIA_TYPES, URI.create(csvImport.getFile().getURI()));
        CompletableFuture.supplyAsync(fileSupplier, getExecutorService()).thenApplyAsync(getStreamRDFOutputWriter(service, adminService, system,
                gsc, queryBaseURI, query, csvImport), getExecutorService()).
            thenAcceptAsync(success(service, system, csvImport, provImport), getExecutorService()).
            exceptionally(failure(service, system, csvImport, provImport));
    }

    /**
     * Executes RDF import.
     *
     * @param service application's SPARQL service
     * @param adminService admin application's SPARQL service
     * @param system system application
     * @param appBaseURI application's base URI
     * @param gsc Graph Store client
     * @param rdfImport RDF import resource
     */
    public void start(Service service, Service adminService, com.atomgraph.linkeddatahub.Application system, String appBaseURI, GraphStoreClient gsc, RDFImport rdfImport)
    {
        if (rdfImport == null) throw new IllegalArgumentException("RDFImport cannot be null");
        if (log.isDebugEnabled()) log.debug("Submitting new import to thread pool: {}", rdfImport.toString());

        // LNK-002: validate the attacker-controlled import URIs to prevent SSRF before dereferencing them
        system.getURLValidator().validate(URI.create(rdfImport.getFile().getURI()));
        if (rdfImport.getQuery() != null) system.getURLValidator().validate(URI.create(rdfImport.getQuery().getURI())); // query is optional on RDFImport
        RedirectingClient redirectingClient = new RedirectingClient(system.getURLValidator()); // validates redirect hops

        Resource provImport = ModelFactory.createDefaultModel().createResource(rdfImport.getURI()).
                addProperty(PROV.startedAtTime, rdfImport.getModel().createTypedLiteral(Calendar.getInstance()));

        String queryBaseURI = rdfImport.getFile().getURI(); // file URI becomes the query base URI
        final Query query;
        if (rdfImport.getQuery() != null) // query is optional on RDFImport
        {
            QueryLoader queryLoader = new QueryLoader(URI.create(rdfImport.getQuery().getURI()), queryBaseURI, Syntax.syntaxARQ, gsc, redirectingClient);
            ParameterizedSparqlString pss = new ParameterizedSparqlString(queryLoader.get().toString(), queryBaseURI);
            pss.setIri(LDS.base.getLocalName(), appBaseURI); // app's base URI becomes $base
            query = pss.asQuery();
        }
        else
            query = null;

        Supplier<Response> fileSupplier = new ClientResponseSupplier(gsc, redirectingClient, RDF_MEDIA_TYPES, URI.create(rdfImport.getFile().getURI()));
        CompletableFuture.supplyAsync(fileSupplier, getExecutorService()).thenApplyAsync(getStreamRDFOutputWriter(service, adminService, system,
                gsc, queryBaseURI, query, rdfImport), getExecutorService()).
            thenAcceptAsync(success(service, system, rdfImport, provImport), getExecutorService()).
            exceptionally(failure(service, system, rdfImport, provImport));
    }

    /**
     * Invoked when CSV import completes successfully.
     *
     * @param service application's SPARQL service
     * @param system system application
     * @param csvImport import resource
     * @param provImport provenance resource
     * @return consumer of the RDF output
     */
    protected Consumer<CSVGraphStoreOutput> success(final Service service, final com.atomgraph.linkeddatahub.Application system, final CSVImport csvImport, final Resource provImport)
    {
        return (CSVGraphStoreOutput output) ->
        {
            Resource dataset = provImport.getModel().createResource().
                addProperty(RDF.type, VoID.Dataset).
                addLiteral(VoID.distinctSubjects, output.getCSVGraphStoreRowProcessor().getSubjectCount()).
                addLiteral(VoID.triples, output.getCSVGraphStoreRowProcessor().getTripleCount()).
                addProperty(PROV.wasGeneratedBy, provImport); // connect Response to dataset
            provImport.addProperty(PROV.endedAtTime, provImport.getModel().createTypedLiteral(Calendar.getInstance()));

            appendProvGraph(provImport, system.getServiceContext(service).getGraphStoreClient());
            commitProvGraph(provImport, system);
        };
    }

    /**
     * Invoked when RDF import completes successfully.
     *
     * @param service application's SPARQL service
     * @param system system application
     * @param rdfImport import resource
     * @param provImport provenance resource
     * @return consumer of the RDF output
     */
    protected Consumer<RDFGraphStoreOutput> success(final Service service, final com.atomgraph.linkeddatahub.Application system, final RDFImport rdfImport, final Resource provImport)
    {
        return (RDFGraphStoreOutput output) ->
        {
            Resource dataset = provImport.getModel().createResource().
                addProperty(RDF.type, VoID.Dataset).
//                    addLiteral(VoID.distinctSubjects, output.getCSVStreamRDFProcessor().getSubjectCount()).
//                    addLiteral(VoID.triples, output.getCSVStreamRDFProcessor().getTripleCount()).
                addProperty(PROV.wasGeneratedBy, provImport); // connect Response to dataset
            provImport.addProperty(PROV.endedAtTime, provImport.getModel().createTypedLiteral(Calendar.getInstance()));

            appendProvGraph(provImport, system.getServiceContext(service).getGraphStoreClient());
            commitProvGraph(provImport, system);
        };
    }

    /**
     * Invoked when RDF import fails to complete.
     *
     * @param service application's SPARQL service
     * @param system system application
     * @param importInst import resource
     * @param provImport provenance resource
     * @return void function
     */
    protected Function<Throwable, Void> failure(final Service service, final com.atomgraph.linkeddatahub.Application system, final Import importInst, final Resource provImport)
    {
        return (Throwable t) -> {
            if (log.isErrorEnabled()) log.error("Could not write Import: {}", importInst, t);

            if (t instanceof CompletionException)
            {
                // could not parse CSV
                if (t.getCause() instanceof TextParsingException tpe)
                {
                    Resource exception = provImport.getModel().createResource().
                            addProperty(RDF.type, PROV.Entity).
                            addLiteral(DCTerms.description, tpe.getMessage()).
                            addProperty(PROV.wasGeneratedBy, provImport); // connect Response to exception
                    provImport.addProperty(PROV.endedAtTime, importInst.getModel().createTypedLiteral(Calendar.getInstance()));

                    appendProvGraph(provImport, system.getServiceContext(service).getGraphStoreClient());
                    commitProvGraph(provImport, system);
                }
                // could not save RDF
                if (t.getCause() instanceof ImportException ie)
                {
                    Resource exception = provImport.getModel().createResource().
                            addProperty(RDF.type, PROV.Entity).
                            addLiteral(DCTerms.description, ie.getMessage()).
                            addProperty(PROV.wasGeneratedBy, provImport); // connect Response to exception

                    provImport.addProperty(PROV.endedAtTime, importInst.getModel().createTypedLiteral(Calendar.getInstance()));

                    appendProvGraph(provImport, system.getServiceContext(service).getGraphStoreClient());
                    commitProvGraph(provImport, system);
                }
            }

            return null;
        };
    }

    /**
     * Schedules the commit of the import's graph after its provenance was appended to it straight in the store, so that
     * the import document's history holds it, if the dataspace is versioned.
     *
     * @param provImport import resource
     * @param system system application
     */
    protected void commitProvGraph(Resource provImport, com.atomgraph.linkeddatahub.Application system)
    {
        if (getDataspace() == null) return;

        URI graphURI = UriBuilder.fromUri(provImport.getURI()).fragment(null).build();
        system.getGraphVersioningService().commitAsync(system, getDataspace(), graphURI, system.getSecretaryWebIDURI().toString(), HttpMethod.POST);
    }

    /**
     * Appends provenance metadata to the graph of the import.
     *
     * @param provImport import resource
     * @param accessor GSP graph accessor
     */
    protected void appendProvGraph(Resource provImport, DatasetAccessor accessor)
    {
        URI graphURI = UriBuilder.fromUri(provImport.getURI()).fragment(null).build(); // skip fragment from the Import URI to get its graph URI
        if (log.isDebugEnabled()) log.debug("Appending import metadata to graph: {}", graphURI);

        new Skolemizer(graphURI.toString()).apply(provImport.getModel()); // make sure we don't store blank nodes
        accessor.add(graphURI.toString(), provImport.getModel());
    }

    /**
     * Returns output writer for CSV imports.
     *
     * @param service SPARQL service of the application
     * @param adminService SPARQL service of the admin application
     * @param system system application
     * @param gsc Graph Store client
     * @param baseURI base URI
     * @param query transformation query
     * @param imp import resource
     * @return function
     */
    protected Function<Response, CSVGraphStoreOutput> getStreamRDFOutputWriter(Service service, Service adminService, com.atomgraph.linkeddatahub.Application system, GraphStoreClient gsc, String baseURI, Query query, CSVImport imp)
    {
        return new CSVGraphStoreOutputWriter(service, adminService, system, gsc, baseURI, query, imp.getDelimiter());
    }

    /**
     * Returns output writer for RDF imports.
     *
     * @param service SPARQL service of the application
     * @param adminService SPARQL service of the admin application
     * @param system system application
     * @param gsc Graph Store client
     * @param baseURI base URI
     * @param query transformation query
     * @param imp import resource
     * @return function
     */
    protected Function<Response, RDFGraphStoreOutput> getStreamRDFOutputWriter(Service service, Service adminService, com.atomgraph.linkeddatahub.Application system, GraphStoreClient gsc, String baseURI, Query query, RDFImport imp)
    {
        return new StreamRDFOutputWriter(service, adminService, system, gsc, baseURI, query, imp.getGraphName() != null ? imp.getGraphName().getURI() : null);
    }


    /**
     * Returns the dataspace the imports belong to.
     *
     * @return dataspace, or null if not known
     */
    public com.atomgraph.linkeddatahub.dataspaces.model.Dataspace getDataspace()
    {
        return dataspace;
    }

    /**
     * Returns executor service that contains a thread pool.
     *
     * @return service
     */
    protected ExecutorService getExecutorService()
    {
        return execService;
    }

}
