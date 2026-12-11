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

import com.atomgraph.linkeddatahub.resource.DatasetDescription;
import com.atomgraph.linkeddatahub.vocabulary.VoID;

import com.atomgraph.client.util.HTMLMediaTypePredicate;
import com.atomgraph.client.vocabulary.AC;
import com.atomgraph.core.vocabulary.SD;
import com.atomgraph.linkeddatahub.server.util.LanguageNegotiator;
import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.server.model.impl.Dispatcher;
import com.atomgraph.linkeddatahub.server.model.impl.DocumentHierarchyGraphStoreImpl;
import com.atomgraph.linkeddatahub.server.security.AuthorizationContext;
import com.atomgraph.linkeddatahub.client.GitHubClient;
import com.atomgraph.linkeddatahub.server.util.GraphVersioningService;
import com.atomgraph.linkeddatahub.server.util.Link;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import com.atomgraph.linkeddatahub.vocabulary.LDH;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import com.atomgraph.linkeddatahub.writer.TimeMapWriter;
import java.io.IOException;
import java.net.URI;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import java.util.stream.Collectors;
import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerResponseContext;
import jakarta.ws.rs.container.ContainerResponseFilter;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.Response;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Response filter that sets <code>Link</code> response headers with hypermedia links.
 * 
 * @author {@literal Martynas Jusevičius <martynas@atomgraph.com>}
 */
@Priority(Priorities.USER + 300)
public class ResponseHeadersFilter implements ContainerResponseFilter
{

    private static final Logger log = LoggerFactory.getLogger(ResponseHeadersFilter.class);

    @Inject com.atomgraph.linkeddatahub.Application system;
    @Inject jakarta.inject.Provider<Optional<Dataspace>> app;
    @Inject jakarta.inject.Provider<Optional<AuthorizationContext>> authorizationContext;

    @Override
    public void filter(ContainerRequestContext request, ContainerResponseContext response)throws IOException
    {
        if (response.getStatusInfo().equals(Response.Status.NO_CONTENT))
            response.getHeaders().remove(HttpHeaders.CONTENT_TYPE); // needs to be explicitly unset for some reason

        // Content-Language states the language of the representation, and must agree with the document's own <html lang>.
        // Both come from this one computation. Variant selection cannot supply it: it matched only when the reader's top
        // preference happened to be an offered language, so it announced es on a page holding no Spanish and said nothing
        // at all on a page that was entirely Lithuanian
        // only where the rendering actually depends on language. An RDF representation is byte-identical for every reader -
        // its literals carry their own tags and none is dropped - so it is intended for all language audiences, which RFC 9110
        // spells as no Content-Language at all. Labelling it would also contradict its own Vary, which carries no
        // Accept-Language dimension for exactly the same reason
        if (response.hasEntity() && response.getMediaType() != null && getDataspace().isPresent() && new HTMLMediaTypePredicate().test(response.getMediaType()))
            response.getHeaders().putSingle(HttpHeaders.CONTENT_LANGUAGE,
                LanguageNegotiator.publishedTag(request.getAcceptableLanguages(), getSystem().getSupportedLanguages()));

        if (request.getSecurityContext().getUserPrincipal() instanceof Agent)
        {
            Agent agent = ((Agent)(request.getSecurityContext().getUserPrincipal()));
            response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(URI.create(agent.getURI())).rel(ACL.agent.getURI()).build());
        }

        boolean isTimeMap = request.getUriInfo().getQueryParameters().containsKey(DocumentHierarchyGraphStoreImpl.TIMEMAP_PARAM_NAME);
        boolean isTimeGate = request.getUriInfo().getQueryParameters().containsKey(DocumentHierarchyGraphStoreImpl.TIMEGATE_PARAM_NAME);
        // historical version, TimeMap and TimeGate views are read-only: advertise acl:Read at most, so the UI disables edit affordances
        boolean isSnapshotRequest = DocumentHierarchyGraphStoreImpl.isSnapshotRequest(request.getUriInfo());

        // A HEAD is granted to any agent with a mode on the document, so that a writer can learn the entity tag a
        // conditional write has to quote (see AuthorizationFilter). One that may not read does not get the graph's
        // last modification: the entity tag is a hash of the graph, and every write stamps dct:modified into it at
        // millisecond precision, so Last-Modified would narrow a guess at the content from milliseconds to seconds.
        // Content-Length stays, because it cannot be dropped here - Jersey computes it when it serializes, after
        // this filter has run - and it costs nothing that the tag has not already given away: anyone able to
        // confirm the content by its hash knows its length too.
        if (HttpMethod.HEAD.equals(request.getMethod()) && getAuthorizationContext().isPresent() &&
                !getAuthorizationContext().get().getModeURIs().contains(URI.create(ACL.Read.getURI())))
            response.getHeaders().remove(HttpHeaders.LAST_MODIFIED);

        if (getAuthorizationContext().isPresent())
            getAuthorizationContext().get().getModeURIs().stream().
                filter(mode -> !isSnapshotRequest || mode.toString().equals(ACL.Read.getURI())).
                forEach(mode -> response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(mode).rel(ACL.mode.getURI()).build()));

        // for proxy requests the external Link headers are forwarded by ProxyRequestFilter, and a mounted URI answers with its
        // target's: suppress local-only hypermedia for both
        boolean isProxyRequest = request.getProperty(AC.uri.getURI()) != null ||
            (request.getProperty(LDS.Mount.getURI()) instanceof Optional<?> mount && mount.isPresent());

        if (!isProxyRequest)
        {
            response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(request.getUriInfo().getBaseUriBuilder().path(Dispatcher.class, "getSPARQLEndpoint").build()).rel(SD.endpoint.getURI()).build());
            // the dataset that endpoint serves, described at the well-known VoID URI with its instances per class, which the
            // drawer's class list ranks by: a proxied LinkedDataHub forwards its own, and a store that sends none is counted live
            response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(DatasetDescription.getDatasetURI(request.getUriInfo().getBaseUriBuilder())).rel(VoID.inDataset.getURI()).build());

            // the property functions the endpoint supports, one Link each beside it, as the dataspace's service declares
            // them: the page asks a text index for a search where text:query is among them, and the regex where it is not
            if (getDataspace().isPresent() && getDataspace().get().getService() != null)
                getDataspace().get().getService().getPropertyFeatures().
                    forEach(feature -> response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(URI.create(feature.getURI())).rel(SD.propertyFeature.getURI()).build()));
        }

        // Only add application-specific links if application is present and this is not a proxy request
        if (!isProxyRequest && getDataspace().isPresent())
        {
            Dataspace application = getDataspace().get();
            // add Link rel=lds:dataspace
            response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(URI.create(application.getURI())).rel(LDS.dataspace.getURI()).build());
            // add Link rel=lds:ontology, if the ontology URI is specified
            if (application.getOntology() != null)
                response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(URI.create(application.getOntology().getURI())).rel(LDS.ontology.getURI()).build());
            // add Link rel=lds:admin: on an end-user dataspace the pairing the server derives from the admin
            // subdomain, published so that clients never derive it themselves; an admin dataspace points at itself,
            // so that a client handed either base finds the admin one, and one finding no link knows the server predates it
            if (application.canAs(EndUserDataspace.class))
            {
                AdminDataspace admin = application.as(EndUserDataspace.class).getAdminDataspace();
                if (admin != null)
                    response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(admin.getBaseURI()).rel(LDS.admin.getURI()).build());
            }
            if (application.canAs(AdminDataspace.class))
                response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(application.getBaseURI()).rel(LDS.admin.getURI()).build());
            // add Memento (RFC 7089) hypermedia, if the document is versioned
            if (getSystem().getGraphVersioningService().getRepository(application.getURI()).isPresent() &&
                    request.getUriInfo().getMatchedResources().stream().anyMatch(DocumentHierarchyGraphStoreImpl.class::isInstance))
            {
                URI originalURI = request.getUriInfo().getAbsolutePath(); // the query is what makes a URI a Memento, TimeMap or TimeGate
                URI timeMapURI = URI.create(originalURI + "?" + DocumentHierarchyGraphStoreImpl.TIMEMAP_PARAM_NAME);
                URI timeGateURI = URI.create(originalURI + "?" + DocumentHierarchyGraphStoreImpl.TIMEGATE_PARAM_NAME);

                // the TimeMap identifies itself with rel=self; everything else points at it with rel=timemap
                if (isTimeMap)
                    response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(timeMapURI).rel("self").type(TimeMapWriter.APPLICATION_LINK_FORMAT).build());
                else
                    response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(timeMapURI).rel("timemap").type(TimeMapWriter.APPLICATION_LINK_FORMAT).build());

                // the Original Resource MUST advertise a preferred TimeGate; the TimeGate does not link to itself
                if (!isTimeGate)
                    response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(timeGateURI).rel("timegate").build());

                // a Memento and a TimeGate MUST link to the Original Resource, and a TimeMap lists it;
                // the Original Resource itself MUST NOT carry rel=original
                if (isSnapshotRequest)
                    response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(originalURI).rel("original").build());

                if ((HttpMethod.GET.equals(request.getMethod()) || HttpMethod.HEAD.equals(request.getMethod())) &&
                        (response.getStatusInfo().getFamily() == Response.Status.Family.SUCCESSFUL || response.getStatus() == Response.Status.NOT_MODIFIED.getStatusCode()))
                {
                    String version = request.getUriInfo().getQueryParameters().getFirst(DocumentHierarchyGraphStoreImpl.VERSION_PARAM_NAME);
                    if (!isSnapshotRequest) addLastMementoLink(response, application, originalURI);
                    else if (version != null) addPrevMementoLink(response, application, originalURI, version);
                }
            }
            // add Link rel=ac:stylesheet, if the stylesheet URI is specified
            if (application.getStylesheet() != null)
                response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(URI.create(application.getStylesheet().getURI())).rel(AC.stylesheet.getURI()).build());

            // the compiled client stylesheet composed with this application's packages, set by
            // XsltExecutableFilter only once it exists. Advertised rather than injected as a stylesheet
            // parameter, so the client reads it the same way it reads acl:mode and the Memento relations
            Object clientStylesheet = request.getProperty(LDH.clientStylesheet.getURI());
            if (clientStylesheet != null)
                response.getHeaders().add(HttpHeaders.LINK, Link.fromUri(application.getBaseURI().resolve(clientStylesheet.toString())).rel(LDH.clientStylesheet.getURI()).build());
        }

        // A document changes under its URL - a write, or an access-control change that decides who may read it at all - so
        // a cache may store it but has to revalidate it, which the entity tag makes cheap. A response that already states
        // its freshness (a Memento, a TimeGate redirect) keeps it
        if ((HttpMethod.GET.equals(request.getMethod()) || HttpMethod.HEAD.equals(request.getMethod())) &&
                response.getHeaderString(HttpHeaders.CACHE_CONTROL) == null &&
                request.getUriInfo().getMatchedResources().stream().anyMatch(DocumentHierarchyGraphStoreImpl.class::isInstance))
            response.getHeaders().putSingle(HttpHeaders.CACHE_CONTROL, "no-cache");

        // A response to an authenticated agent is that agent's: it reflects their access, and its Link header names them.
        // Whatever authenticated the request - a certificate, an OAuth session, a delegation - no shared cache may store it
        if (request.getSecurityContext().getUserPrincipal() != null)
            response.getHeaders().putSingle(HttpHeaders.CACHE_CONTROL, privateCacheControl(response.getHeaderString(HttpHeaders.CACHE_CONTROL)));

        if (response.getHeaders().get(HttpHeaders.LINK) != null)
        {
            // combine Link header values into a single value because Saxon-JS 2.x is not able to deal with duplicate header names: https://saxonica.plan.io/issues/5199
            String linkValue = response.getHeaders().get(HttpHeaders.LINK).toString();
            response.getHeaders().putSingle(HttpHeaders.LINK, linkValue.substring(1, linkValue.length() - 1)); // trim leading and trailing bracket added by toString()
        }
    }

    /**
     * Links the Original Resource to its latest Memento: <code>rel="last memento"</code> with the Memento's
     * <code>datetime</code>. RFC 7089 &sect;2.2.4 lets a response from an Original Resource carry links with the
     * <code>memento</code> relation type, and requires their <code>datetime</code> attribute (the Memento's
     * <code>Memento-Datetime</code>, RFC 1123 in GMT); &sect;2.1.3 and the examples of &sect;4.1.2 qualify it with
     * <code>last</code> (RFC 8288) for the most recent one.
     * No link is sent while a commit of the document is on its way or after it failed: the latest Memento is then an
     * older state than the one served. While one is on its way the response is not stored either: the entity tag does
     * not change when the commit lands, so a cache revalidating it would keep the response without the link. A failed
     * commit lasts until the next write, which evicts the response anyway.
     *
     * @param response response context
     * @param dataspace the document's dataspace
     * @param originalURI document URI
     */
    public void addLastMementoLink(ContainerResponseContext response, Dataspace dataspace, URI originalURI)
    {
        GraphVersioningService versioning = getSystem().getGraphVersioningService();
        if (versioning.isCommitPending(originalURI))
        {
            response.getHeaders().putSingle(HttpHeaders.CACHE_CONTROL, "no-store");
            return;
        }

        try
        {
            versioning.getLatestMemento(dataspace.getURI(), dataspace.getBaseURI(), originalURI).
                filter(commit -> commit.datetime() != null).
                ifPresent(commit -> response.getHeaders().add(HttpHeaders.LINK, getMementoLink(originalURI, commit, "last")));
        }
        catch (RuntimeException ex)
        {
            if (log.isWarnEnabled()) log.warn("Could not read the latest version of <{}>; not linking it", originalURI, ex);
            response.getHeaders().putSingle(HttpHeaders.CACHE_CONTROL, "no-store");
        }
    }

    /**
     * Links a Memento to the one before it: <code>rel="prev memento"</code> with that Memento's <code>datetime</code>
     * (RFC 7089 &sect;2.2.4, which lets a response from a Memento carry links with the <code>memento</code> relation
     * type, and &sect;2.1.3, which names <code>prev</code> among the relation types that navigate between Mementos).
     * The first Memento has none. A Memento is immutable, and so is the one before it, unless the history does not list
     * this one yet - the repository host lists a commit seconds after making it - or could not be read: the response is
     * then not stored, as its entity tag is its commit SHA and a cache would keep it without the link for good.
     *
     * @param response response context
     * @param dataspace the document's dataspace
     * @param originalURI document URI
     * @param version commit SHA of the Memento, as requested
     */
    public void addPrevMementoLink(ContainerResponseContext response, Dataspace dataspace, URI originalURI, String version)
    {
        GraphVersioningService versioning = getSystem().getGraphVersioningService();
        try
        {
            if (!versioning.isListed(dataspace.getURI(), dataspace.getBaseURI(), originalURI, version))
                response.getHeaders().putSingle(HttpHeaders.CACHE_CONTROL, "no-store");
            versioning.getPriorMemento(dataspace.getURI(), dataspace.getBaseURI(), originalURI, version).
                ifPresent(commit -> response.getHeaders().add(HttpHeaders.LINK, getMementoLink(originalURI, commit, "prev")));
        }
        catch (RuntimeException ex)
        {
            if (log.isWarnEnabled()) log.warn("Could not read the version history of <{}>; not linking the Memento before '{}'", originalURI, version, ex);
            response.getHeaders().putSingle(HttpHeaders.CACHE_CONTROL, "no-store");
        }
    }

    /**
     * Returns the link to a document's Memento at a commit, with the <code>memento</code> relation type qualified by
     * another, and the <code>datetime</code> RFC 7089 &sect;2.2.4 requires.
     *
     * @param originalURI document URI
     * @param commit the commit
     * @param qualifier the relation type qualifying <code>memento</code>, such as <code>last</code> or <code>prev</code>
     * @return the link
     */
    public static Link getMementoLink(URI originalURI, GitHubClient.CommitInfo commit, String qualifier)
    {
        return Link.fromUri(URI.create(originalURI + "?" + DocumentHierarchyGraphStoreImpl.VERSION_PARAM_NAME + "=" + commit.sha())).
            rel(qualifier).
            rel("memento").
            param("datetime", TimeMapWriter.RFC_1123_GMT.format(commit.datetime().atZone(ZoneId.of("GMT")))).
            build();
    }

    /**
     * Makes a <code>Cache-Control</code> value private: <code>public</code> is dropped, and <code>private</code> is added
     * unless the value already forbids storing the response altogether. The other directives are kept.
     *
     * @param cacheControl the response's current value, or null when it has none
     * @return the private value
     */
    public static String privateCacheControl(String cacheControl)
    {
        if (cacheControl == null || cacheControl.isBlank()) return "private";

        List<String> directives = Arrays.stream(cacheControl.split(",")).
            map(String::trim).
            filter(directive -> !directive.isEmpty() && !directive.equalsIgnoreCase("public")).
            collect(Collectors.toCollection(ArrayList::new));

        if (directives.stream().noneMatch(directive -> directive.equalsIgnoreCase("private") || directive.equalsIgnoreCase("no-store")))
            directives.add(0, "private");

        return String.join(", ", directives);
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
     * Returns the current application.
     *
     * @return optional application resource
     */
    public Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace> getDataspace()
    {
        return app.get();
    }
    
    /**
     * Returns the current (optional) authorization context.
     * 
     * @return optional authorization context
     */
    public Optional<AuthorizationContext> getAuthorizationContext()
    {
        return authorizationContext.get();
    }
    
}
