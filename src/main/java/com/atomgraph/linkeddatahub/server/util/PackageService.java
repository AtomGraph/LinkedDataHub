/**
 *  Copyright 2025 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.server.util;

import jakarta.ws.rs.HttpMethod;
import com.atomgraph.client.util.jena.PrefixGraphRepository;
import com.atomgraph.linkeddatahub.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.client.RedirectingClient;
import com.atomgraph.linkeddatahub.server.exception.InternalURLException;
import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.vocabulary.DH;
import com.atomgraph.linkeddatahub.vocabulary.FOAF;
import com.atomgraph.linkeddatahub.vocabulary.SIOC;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.UUID;
import java.util.stream.Collectors;
import org.apache.jena.enhanced.UnsupportedPolymorphismException;
import org.apache.jena.graph.Graph;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.DCTerms;
import org.apache.jena.vocabulary.RDF;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Resolves the packages an application imports and the artifacts they deliver.
 *
 * An application declares an import with a single <code>ldh:import</code> triple; everything else about a
 * package - its ontology, its stylesheet - is read from the package's own Linked Data description. The
 * traversal from the import set to those descriptions is the same whichever artifact the caller is after,
 * so it lives here once and each caller plucks the property it needs from {@link #getPackages}.
 *
 * The service also materializes package ontologies. A package delivers its ontology rather than the
 * application owning it, so its constructors cannot be edited where they are: the copy this makes is the
 * application's own annotation document over the same vocabulary, which is editable like any other.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class PackageService
{

    private static final Logger log = LoggerFactory.getLogger(PackageService.class);

    /** Path of the ontologies container in the admin application. */
    public static final String ONTOLOGIES_PATH = "ontologies/";

    /** Webapp path the copies of imported packages' stylesheets are served under. */
    public static final String PUBLIC_PATH = "static/com/linkeddatahub/packages/";

    private final com.atomgraph.linkeddatahub.Application system;
    private final Set<Path> checked = ConcurrentHashMap.newKeySet();
    private final Set<Set<Path>> compared = ConcurrentHashMap.newKeySet();
    private final Set<Set<String>> comparedOntologies = ConcurrentHashMap.newKeySet();

    /**
     * Constructs the service from the system application, whose repository, service contexts and HTTP
     * client it resolves packages through.
     *
     * @param system system application
     */
    public PackageService(com.atomgraph.linkeddatahub.Application system)
    {
        this.system = system;
    }

    /**
     * Returns the URIs of the packages an application imports, ordered. Reads the declared import set only:
     * no description is resolved, which is what makes this usable as a cache key for the composed stylesheet
     * without the key itself costing a round trip per package.
     *
     * @param app application resource
     * @return list of package URIs
     */
    public List<URI> getPackageURIs(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app)
    {
        return app.getImportedPackages().stream().
            filter(Resource::isURIResource).
            map(pkg -> URI.create(pkg.getURI())).
            sorted().
            collect(Collectors.toList());
    }

    /**
     * Returns the descriptions of the packages an application imports, ordered by package URI.
     * Packages whose description cannot be resolved are skipped rather than failing the caller: a broken
     * package server must not take the application down with it.
     *
     * @param app application resource
     * @return list of package resources
     */
    public List<com.atomgraph.linkeddatahub.dataspaces.model.Package> getPackages(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app)
    {
        return app.getImportedPackages().stream().
            filter(Resource::isURIResource).
            map(Resource::getURI).
            sorted().
            map(this::getPackage).
            filter(Objects::nonNull).
            collect(Collectors.toList());
    }

    /**
     * Returns the stylesheet URLs of the packages an application imports. Packages without a stylesheet
     * (ontology-only ones) are skipped.
     *
     * @param app application resource
     * @return list of stylesheet URLs
     */
    public List<URI> getStylesheets(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app)
    {
        return getStylesheets(getPackages(app), app);
    }

    /**
     * Returns the stylesheet URLs of already-resolved packages, for a caller that holds the descriptions
     * and must not pay for resolving them twice.
     *
     * Each is the URL of this application's own copy, taken the first time the stylesheet is asked for
     * and served from the application's origin, so it resolves the way every other stylesheet the
     * platform compiles does: the XSLT resolver reads it out of the webapp rather than going over HTTP.
     * A deployment with no package root falls back to the URL the description declares, if it passes
     * {@link URLValidator}. A stylesheet that is refused or cannot be copied is left out.
     *
     * @param packages package resources
     * @param app application resource whose origin serves the copies
     * @return list of stylesheet URLs
     */
    public List<URI> getStylesheets(List<com.atomgraph.linkeddatahub.dataspaces.model.Package> packages, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app)
    {
        List<URI> stylesheets = packages.stream().
            filter(pkg -> pkg.getStylesheet() != null && pkg.getStylesheet().isURIResource()).
            map(pkg -> materializeStylesheet(pkg, app)).
            filter(Objects::nonNull).
            collect(Collectors.toList());
        reportConflicts(packages);

        return stylesheets;
    }

    /**
     * Compares what the stylesheets of one import set claim, once per set, and logs the terms two of them claim in the
     * same mode: there the package imported later replaces the other's rendering. Reporting only, as {@link #report} is.
     * Each stylesheet alone is checked by {@link #report}; this is the part of the contract only the set can break.
     *
     * @param packages the packages an application imports
     */
    protected void reportConflicts(List<com.atomgraph.linkeddatahub.dataspaces.model.Package> packages)
    {
        if (getSystem() == null || getSystem().getPackageRoot() == null) return;
        PackageContract contract = getSystem().getPackageContract();
        if (contract == null) return;

        try
        {
            reportConflicts(contract, packages);
        }
        catch (RuntimeException ex) // a report must not keep the stylesheets from being composed
        {
            if (log.isWarnEnabled()) log.warn("Could not compare what the imported packages claim", ex);
        }
    }

    private void reportConflicts(PackageContract contract, List<com.atomgraph.linkeddatahub.dataspaces.model.Package> packages)
    {

        java.util.Map<String, Path> copies = new java.util.TreeMap<>();
        for (com.atomgraph.linkeddatahub.dataspaces.model.Package pkg : packages)
            if (pkg.getStylesheet() != null && pkg.getStylesheet().isURIResource())
            {
                Path copy = Path.of(getSystem().getPackageRoot()).resolve(getStylesheetPath(pkg, URI.create(pkg.getStylesheet().getURI())));
                if (Files.exists(copy)) copies.put(pkg.getURI(), copy);
            }
        if (copies.size() < 2 || !compared.add(Set.copyOf(copies.values()))) return;

        java.util.Map<String, java.util.Map<String, Set<String>>> claims = new java.util.LinkedHashMap<>();
        for (java.util.Map.Entry<String, Path> copy : copies.entrySet())
            try
            {
                claims.put("<" + copy.getKey() + ">", contract.claims(copy.getValue().toUri().toURL()));
            }
            catch (IOException | net.sf.saxon.s9api.SaxonApiException ex)
            {
                if (log.isWarnEnabled()) log.warn("Could not read what package <{}> claims", copy.getKey(), ex);
            }

        List<PackageContract.Conflict> conflicts = PackageContract.conflicts(claims);
        if (!conflicts.isEmpty() && log.isWarnEnabled())
            log.warn("Imported packages break the package contract against each other in {} place(s):\n  {}", conflicts.size(),
                conflicts.stream().map(PackageContract.Conflict::toString).collect(Collectors.joining("\n  ")));
    }

    /**
     * Copies a package's stylesheet into this deployment's package root, unless it is already there, and
     * returns the URL it is served at.
     * The declared URL is validated before it is requested, and redirects are validated hop by hop.
     * With no package root, returns the declared URL once validated. Returns null, logging an error, when the
     * URL is refused or the copy fails: the XSLT import would otherwise fetch the declared URL itself, unvalidated.
     *
     * @param pkg package resource
     * @param app application resource whose origin serves the copy
     * @return URL to import the stylesheet from, or null if the stylesheet is left out
     */
    public URI materializeStylesheet(com.atomgraph.linkeddatahub.dataspaces.model.Package pkg, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app)
    {
        URI declared = URI.create(pkg.getStylesheet().getURI());
        if (getSystem() == null) return declared;
        if (getSystem().getPackageRoot() == null || app == null) return validate(declared) ? declared : null;

        String path = getStylesheetPath(pkg, declared);

        try
        {
            Path copy = Path.of(getSystem().getPackageRoot()).resolve(path);
            if (!Files.exists(copy))
            {
                if (!validate(declared)) return null;
                Files.createDirectories(copy.getParent());

                try (Response cr = new RedirectingClient(getSystem().getURLValidator()).
                        get(getSystem().getClient()::target, declared, target -> target.request(com.atomgraph.linkeddatahub.MediaType.TEXT_XSL_TYPE).get()).
                        response())
                {
                    if (!cr.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL))
                        throw new IOException("Status " + cr.getStatus());

                    // written beside the target and moved, so a reader never sees a half-copied stylesheet
                    Path temp = Files.createTempFile(copy.getParent(), "stylesheet", ".part");
                    try (InputStream is = cr.readEntity(InputStream.class))
                    {
                        Files.copy(is, temp, StandardCopyOption.REPLACE_EXISTING);
                    }
                    Files.move(temp, copy, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
                }

                if (log.isInfoEnabled()) log.info("Copied package stylesheet <{}> to '{}'", declared, copy);
            }
            report(pkg, declared, copy);

            return app.getBaseURI().resolve(PUBLIC_PATH + path);
        }
        catch (IOException | RuntimeException ex)
        {
            if (log.isErrorEnabled()) log.error("Could not copy package stylesheet <{}>, leaving it out", declared, ex);

            return null;
        }
    }

    /**
     * Checks a package stylesheet against the package contract once per copy, and logs what breaks it. Reporting only:
     * the stylesheet is composed whatever the result, until packages are on the contract (PACKAGE-CONTRACT.md).
     * A copy already on disk is checked too, so a stylesheet copied before the contract existed is reported.
     *
     * @param pkg package resource
     * @param declared the stylesheet URL the package declares
     * @param copy the application's copy of it
     */
    protected void report(com.atomgraph.linkeddatahub.dataspaces.model.Package pkg, URI declared, Path copy)
    {
        PackageContract contract = getSystem().getPackageContract();
        if (contract == null || !checked.add(copy)) return;

        try
        {
            List<PackageContract.Violation> violations = contract.check(copy.toUri().toURL());
            if (violations.isEmpty())
            {
                if (log.isDebugEnabled()) log.debug("Package <{}> stylesheet <{}> keeps the package contract", pkg.getURI(), declared);
            }
            else if (log.isWarnEnabled())
                log.warn("Package <{}> stylesheet <{}> breaks the package contract in {} place(s):\n  {}", pkg.getURI(), declared, violations.size(),
                    violations.stream().map(PackageContract.Violation::toString).collect(Collectors.joining("\n  ")));
        }
        catch (IOException | net.sf.saxon.s9api.SaxonApiException ex)
        {
            if (log.isWarnEnabled()) log.warn("Could not check package <{}> stylesheet <{}> against the package contract", pkg.getURI(), declared, ex);
        }
    }

    /**
     * Validates a declared stylesheet URL, logging an error if it is refused.
     *
     * @param stylesheet stylesheet URL
     * @return true if the URL may be requested
     */
    protected boolean validate(URI stylesheet)
    {
        try
        {
            getSystem().getURLValidator().validate(stylesheet);
            return true;
        }
        catch (InternalURLException | IllegalArgumentException ex)
        {
            if (log.isErrorEnabled()) log.error("Package stylesheet <{}> refused, leaving it out: {}", stylesheet, ex.getMessage());
            return false;
        }
    }

    /**
     * Returns the path a package's stylesheet copy is stored and served under, relative to the package
     * root: the package's slug and the stylesheet's own file name, so two packages shipping a
     * <code>skos.xsl</code> do not collide and a copy is recognizable on disk.
     *
     * @param pkg package resource
     * @param stylesheet declared stylesheet URL
     * @return relative path
     */
    public String getStylesheetPath(com.atomgraph.linkeddatahub.dataspaces.model.Package pkg, URI stylesheet)
    {
        String name = stylesheet.getPath().substring(stylesheet.getPath().lastIndexOf('/') + 1);

        return getSlug(URI.create(pkg.getURI())) + "/" + (name.isEmpty() ? "stylesheet.xsl" : name);
    }

    /**
     * Returns the ontology URIs of the packages an application imports. Packages without an ontology
     * (stylesheet-only ones) are skipped.
     *
     * @param app application resource
     * @return list of package ontology URIs
     */
    public List<URI> getOntologies(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app)
    {
        return getOntologies(getPackages(app));
    }

    /**
     * Returns the ontology URIs of already-resolved packages, for a caller that holds the descriptions
     * and must not pay for resolving them twice.
     *
     * @param packages package resources
     * @return list of package ontology URIs
     */
    public List<URI> getOntologies(List<com.atomgraph.linkeddatahub.dataspaces.model.Package> packages)
    {
        return packages.stream().
            map(com.atomgraph.linkeddatahub.dataspaces.model.Package::getOntology).
            filter(Objects::nonNull).
            filter(Resource::isURIResource).
            map(ontology -> URI.create(ontology.getURI())).
            collect(Collectors.toList());
    }

    /**
     * Materializes the ontology of every package an application imports as a document in its admin
     * application, so that constructors delivered by a package can be edited like any other.
     *
     * The package ontology is stored verbatim, under a <code>dh:Item</code> document that names it as its
     * <code>foaf:primaryTopic</code>. The document is the document and the ontology is the ontology, which
     * is how every other ontology document on this instance is shaped - the namespace ontology included -
     * and it means the copy says exactly what the package says, with nothing rewritten.
     *
     * The ontology therefore keeps its own URI, and resolving that URI is what picks the copy up: an
     * application's repository does not map the bundled package copies, so it asks the admin store, and
     * the store answers with this graph because the graph declares the ontology. Nothing has to substitute
     * one URI for another.
     *
     * Idempotent, and offline: the model is read through the global repository, which does map the bundled
     * package copies.
     *
     * @param app application resource carrying the import set
     * @param endUserApp end-user application whose admin application holds the documents
     */
    public void materialize(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app, EndUserDataspace endUserApp)
    {
        materialize(getPackages(app), endUserApp);
    }

    /**
     * Materializes the ontologies of already-resolved packages, for a caller that holds the descriptions
     * and must not pay for resolving them twice.
     *
     * @param packages package resources
     * @param endUserApp end-user application whose admin application holds the documents
     */
    public void materialize(List<com.atomgraph.linkeddatahub.dataspaces.model.Package> packages, EndUserDataspace endUserApp)
    {
        reportOntologyConflicts(packages);

        for (com.atomgraph.linkeddatahub.dataspaces.model.Package pkg : packages)
        {
            if (pkg.getOntology() == null || !pkg.getOntology().isURIResource()) continue;

            URI docURI = getDocumentURI(endUserApp, pkg);
            if (docURI == null) continue;

            try
            {
                if (containsGraph(endUserApp, docURI)) continue; // already materialized

                String ontologyURI = pkg.getOntology().getURI();
                Graph graph = getSystem().getRepository().get(ontologyURI);
                if (graph == null || graph.isEmpty())
                {
                    if (log.isWarnEnabled()) log.warn("Package ontology <{}> did not resolve; not materializing", ontologyURI);
                    continue;
                }

                // the ontology goes in as it is; only the document describing it is added
                Model model = ModelFactory.createDefaultModel().add(ModelFactory.createModelForGraph(graph));

                // reporting only, as the stylesheet's check is: what the ontology says about terms it does not define
                try
                {
                    List<PackageOntologyContract.Claim> reserved = PackageOntologyContract.check(model, ontologyURI);
                    if (!reserved.isEmpty() && log.isWarnEnabled())
                        log.warn("Package <{}> ontology <{}> breaks the package contract (reserved): it claims {} term(s) of the platform's or of the languages', which no package speaks for:\n  {}", pkg.getURI(), ontologyURI, reserved.size(),
                            reserved.stream().map(PackageOntologyContract.Claim::toString).collect(Collectors.joining("\n  ")));
                }
                catch (RuntimeException ex) // a report must not keep the ontology from being materialized
                {
                    if (log.isWarnEnabled()) log.warn("Could not check package <{}> ontology <{}> against the package contract", pkg.getURI(), ontologyURI, ex);
                }

                Resource doc = model.createResource(docURI.toString()).
                    addProperty(RDF.type, DH.Item).
                    addProperty(SIOC.HAS_CONTAINER, model.createResource(endUserApp.getAdminDataspace().getBaseURI().resolve(ONTOLOGIES_PATH).toString())).
                    addProperty(FOAF.primaryTopic, model.getResource(ontologyURI));
                if (pkg.hasProperty(DCTerms.title)) doc.addProperty(DCTerms.title, pkg.getProperty(DCTerms.title).getObject());

                // the data LDH writes is blank-node-free, which every write through the document resource
                // enforces by skolemizing. This one goes straight to the graph store - to avoid a
                // self-request deadlock from inside OntologyFilter - so it has to uphold the invariant
                // itself, or a vocabulary carrying an owl:Restriction or an rdf:List would put blank
                // nodes in the store. The entity tag is a digest of a sorted N-Triples serialization,
                // which is canonical only while that holds: Jena's _:bN labels are not stable across
                // reads, so a stored blank node means a different tag on every read.
                new Skolemizer(docURI.toString()).apply(model);

                getSystem().getServiceContext(endUserApp.getAdminDataspace().getService()).getGraphStoreClient().putModel(docURI.toString(), model);
                // written around the document resource, whose writes are what the response filter commits: the copy
                // is committed here, so that a versioned admin's history holds the ontology as it was delivered
                getSystem().getGraphVersioningService().commitAsync(getSystem(), endUserApp.getAdminDataspace(), docURI,
                    getSystem().getSecretaryWebIDURI().toString(), HttpMethod.PUT);

                if (log.isInfoEnabled()) log.info("Materialized package ontology <{}> as <{}>", ontologyURI, docURI);
            }
            catch (RuntimeException ex)
            {
                // a package whose ontology was never materialized is not resolvable for the application at
                // all, so OntologyFilter logs it and leaves it out of the closure rather than composing a
                // read-only copy of it that an agent would find uneditable
                if (log.isErrorEnabled()) log.error("Could not materialize package ontology as <{}>", docURI, ex);
            }
        }
    }

    /**
     * Compares what the ontologies of one import set claim, once per set, and logs the terms two of them say the
     * meaning of. Reporting only. The ontologies are read through the repository, as they are when materialized.
     *
     * @param packages the packages an application imports
     */
    protected void reportOntologyConflicts(List<com.atomgraph.linkeddatahub.dataspaces.model.Package> packages)
    {
        try
        {
            java.util.Map<String, String> ontologies = new java.util.TreeMap<>();
            for (com.atomgraph.linkeddatahub.dataspaces.model.Package pkg : packages)
                if (pkg.getOntology() != null && pkg.getOntology().isURIResource()) ontologies.put(pkg.getURI(), pkg.getOntology().getURI());
            if (ontologies.size() < 2 || !comparedOntologies.add(Set.copyOf(ontologies.values()))) return;

            java.util.Map<String, List<PackageOntologyContract.Claim>> claims = new java.util.LinkedHashMap<>();
            for (java.util.Map.Entry<String, String> ontology : ontologies.entrySet())
            {
                Graph graph = getSystem().getRepository().get(ontology.getValue());
                if (graph != null) claims.put("<" + ontology.getKey() + ">", PackageOntologyContract.claims(ModelFactory.createModelForGraph(graph), ontology.getValue()));
            }

            List<PackageOntologyContract.Conflict> conflicts = PackageOntologyContract.conflicts(claims);
            if (!conflicts.isEmpty() && log.isWarnEnabled())
                log.warn("Imported packages break the package contract against each other in {} place(s):\n  {}", conflicts.size(),
                    conflicts.stream().map(PackageOntologyContract.Conflict::toString).collect(Collectors.joining("\n  ")));
        }
        catch (RuntimeException ex) // a report must not keep the ontologies from being imported
        {
            if (log.isWarnEnabled()) log.warn("Could not compare what the imported packages' ontologies claim", ex);
        }
    }

    /**
     * Returns the URI of the document that holds an application's copy of a package's ontology.
     * Derived from the package URI's path so the document is recognizable in the ontologies container,
     * with a UUID fallback for a package URI that has no usable path.
     *
     * @param endUserApp end-user application resource
     * @param pkg package resource
     * @return document URI, or null if the admin application is unknown
     */
    public URI getDocumentURI(EndUserDataspace endUserApp, com.atomgraph.linkeddatahub.dataspaces.model.Package pkg)
    {
        AdminDataspace adminApp = endUserApp.getAdminDataspace();
        if (adminApp == null) return null;

        return adminApp.getUriBuilder().path(ONTOLOGIES_PATH).path("{slug}/").build(getSlug(URI.create(pkg.getURI())));
    }

    /**
     * Returns a package's slug: its URI path flattened, so a copy of one of its artifacts is recognizable
     * rather than named by a digest. A package URI with no usable path falls back to a UUID derived from
     * the URI, so two of them cannot collide on an empty slug.
     *
     * @param packageURI package URI
     * @return slug
     */
    public String getSlug(URI packageURI)
    {
        String path = packageURI.getPath();
        String slug = path == null ? "" : path.replaceAll("^/+|/+$", "").replace('/', '-');

        return slug.isEmpty() ? UUID.nameUUIDFromBytes(packageURI.toString().getBytes(StandardCharsets.UTF_8)).toString() : slug;
    }

    /**
     * Loads a package description from its URI.
     * Mapped locations (e.g. bundled package descriptions) and cached graphs are read from the graph
     * repository; a description that is a document of one of this instance's applications is read from that
     * application's store; other URIs are dereferenced over HTTP.
     *
     * @param packageURI package URI
     * @return package resource, or null if the description could not be resolved
     */
    public com.atomgraph.linkeddatahub.dataspaces.model.Package getPackage(String packageURI)
    {
        final PrefixGraphRepository repository = getSystem().getRepository();
        final Model model;

        if (repository.isCached(packageURI) || repository.isMapped(packageURI))
            model = ModelFactory.createModelForGraph(repository.get(packageURI));
        else
        {
            try
            {
                // a package described by a document on THIS instance is a named graph in the instance's own
                // store, and is read there. Fetched over HTTP instead, the request would come back through
                // this application: its ontology filter, finding the ontology just evicted by the settings
                // update that declared the import, resolves the package descriptions in turn and issues the
                // same fetch - the requests nest until the proxy times out, the loop the filter already
                // guards against for uploaded ontologies
                URI docURI = UriBuilder.fromUri(packageURI).fragment(null).build(); // skip fragment from the package URI to get its graph URI
                Resource appResource = getSystem().matchApp(docURI);
                if (appResource != null && appResource.canAs(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class))
                {
                    com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app = appResource.as(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class);
                    model = getSystem().getServiceContext(app.getService()).getGraphStoreClient().getModel(docURI.toString());
                }
                else
                {
                    // validate package URI to prevent SSRF attacks
                    getSystem().getURLValidator().validate(URI.create(packageURI));

                    model = GraphStoreClient.create(getSystem().getClient(), getSystem().getMediaTypes()).
                        getModel(new RedirectingClient(getSystem().getURLValidator()), packageURI);
                }
            }
            catch (RuntimeException ex) // invalid URI, 404 from the package server, connection refused, timeout...
            {
                if (log.isErrorEnabled()) log.error("Loading package description failed: {}", packageURI, ex);
                return null;
            }
        }

        try
        {
            return model.getResource(packageURI).as(com.atomgraph.linkeddatahub.dataspaces.model.Package.class);
        }
        catch (UnsupportedPolymorphismException ex)
        {
            if (log.isErrorEnabled()) log.error("Resource <{}> cannot be converted to a Package", packageURI, ex);
            return null;
        }
    }

    /**
     * Returns true if the application's admin store holds a graph with the given URI.
     *
     * @param endUserApp end-user application resource
     * @param graphURI graph URI
     * @return true if the graph exists
     */
    protected boolean containsGraph(EndUserDataspace endUserApp, URI graphURI)
    {
        try
        {
            return getSystem().getServiceContext(endUserApp.getAdminDataspace().getService()).getGraphStoreClient().containsModel(graphURI.toString());
        }
        catch (RuntimeException ex)
        {
            if (log.isWarnEnabled()) log.warn("Could not check for graph <{}>", graphURI, ex);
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
