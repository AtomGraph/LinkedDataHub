/**
 *  Copyright 2025 Martynas Jusevičius <martynas@atomgraph.com>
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

import com.atomgraph.client.MediaTypes;
import com.atomgraph.client.util.HTMLMediaTypePredicate;
import com.atomgraph.client.vocabulary.AC;
import com.atomgraph.core.exception.BadGatewayException;
import com.atomgraph.core.util.ModelUtils;
import com.atomgraph.linkeddatahub.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.client.RedirectingClient;
import com.atomgraph.linkeddatahub.client.filter.auth.IDTokenDelegationFilter;
import com.atomgraph.linkeddatahub.client.filter.auth.WebIDDelegationFilter;
import com.atomgraph.linkeddatahub.io.HtmlJsonLDReaderFactory;
import com.atomgraph.linkeddatahub.server.security.AgentContext;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.URISyntaxException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.Set;
import java.util.function.BiFunction;
import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.ForbiddenException;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.client.Invocation;
import jakarta.ws.rs.client.WebTarget;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.EntityTag;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import org.apache.jena.query.ResultSet;
import org.apache.jena.query.ResultSetRewindable;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFLanguages;
import org.apache.jena.riot.RiotException;
import org.apache.jena.riot.resultset.ResultSetReaderRegistry;
import org.apache.jena.sparql.resultset.SPARQLResult;
import org.glassfish.jersey.message.internal.MessageBodyProviderNotFoundException;
import java.util.regex.Pattern;
import jakarta.ws.rs.NotAcceptableException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import com.atomgraph.core.io.ModelProvider;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.server.exception.auth.AuthorizationException;
import com.atomgraph.linkeddatahub.server.util.Authorizer;
import com.atomgraph.linkeddatahub.server.util.ServiceTargets;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import com.atomgraph.core.io.SPARQLResultProvider;
import com.atomgraph.core.util.ResultSetUtils;

/**
 * JAX-RS request filter that intercepts proxy requests and short-circuits the pipeline
 * via {@link ContainerRequestContext#abortWith(Response)} before {@link AuthorizationFilter} runs.
 * <p>
 * The proxy target is resolved by {@link #resolveTargetURI}: an explicit {@code ?uri=} query parameter pointing to an
 * external URI (not relative to the current application base). Requests relative to the app base are ignored here
 * because {@link ApplicationFilter} already rewrote the request URI for those.
 * A mounted URI ({@code lds:Mount}) is not a case of this filter, which runs ahead of access control: it is a resource
 * behind {@link AuthorizationFilter}, served by {@link com.atomgraph.linkeddatahub.resource.Mount}.
 * <p>
 * ACL is not checked for proxy requests: the proxy is a global transport function, not a document
 * operation. Access control is enforced by the target endpoint - which is only meaningful if the
 * target sees the caller as what it is. An authenticated caller is delegated to the target with the
 * platform's certificate and {@code On-Behalf-Of}; a caller with no identity is forwarded with no
 * certificate at all ({@link com.atomgraph.linkeddatahub.Application#getExternalNoCertClient()}),
 * never with the platform's own.
 * <p>
 * This filter does <em>not</em> proxy requests from clients that explicitly accept (X)HTML.
 * Rendering arbitrary external URIs as (X)HTML through the full server-side pipeline
 * (SPARQL DESCRIBE + XSLT) is expensive and creates a resource-exhaustion attack vector.
 * When the {@code Accept} header contains a non-wildcard {@code text/html} or
 * {@code application/xhtml+xml} type, the filter returns immediately so the downstream handler
 * serves the LDH application shell; the client-side Saxon-JS layer then issues a second, RDF-typed
 * request that hits this filter and is proxied cheaply. Pure API clients that send only
 * {@code *}{@code /*} (e.g. curl) reach the proxy because they do not list an explicit HTML type.
 * When the proxy is disabled the app shell is not served either: a target that is neither one of this
 * instance's dataspaces nor a mapped document is refused with {@code 403} whatever the {@code Accept}.
 * <p>
 * External HTTP responses are dispatched on upstream {@code Content-Type} via Jena's live
 * RIOT registry (the same predicate {@code ModelProvider.isReadable} consults): RDF langs route
 * to {@link Model} (including HTML with embedded JSON-LD via {@code HtmlJsonLDReader} and
 * RDF/POST), SPARQL results langs route to {@link ResultSet}, and both branches are re-served
 * through the same content-negotiating builders used by local responses so the client gets the
 * format it asked for via {@code Accept}. Bodies in non-RDF types (binary, octet-stream, etc.)
 * are piped through as raw {@link InputStream} when the client accepts their type, and answered
 * {@code 406 Not Acceptable} when it does not.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@PreMatching
@Priority(Priorities.USER + 50) // after auth filters (Priorities.USER = 4000), before AuthorizationFilter (Priorities.USER + 100)
public class ProxyRequestFilter implements ContainerRequestFilter
{

    private static final Logger log = LoggerFactory.getLogger(ProxyRequestFilter.class);
    private static final Pattern LINK_SPLITTER = Pattern.compile(",(?=\\s*<)");
    /**
     * End-to-end response headers forwarded verbatim from the upstream. Excludes hop-by-hop headers
     * (RFC 7230 §6.1), framing headers re-emitted by the container, origin-bound security headers
     * (CSP, HSTS, CORS), cookies, and {@code Content-Type}/{@code Link} which are set explicitly.
     * {@code Vary} is not among them: it is merged, see {@link #mergeVary(String, String)}.
     */
    private static final Set<String> FORWARDED_RESPONSE_HEADERS = Set.of(
        HttpHeaders.ETAG,
        HttpHeaders.LAST_MODIFIED,
        HttpHeaders.CACHE_CONTROL,
        HttpHeaders.EXPIRES,
        HttpHeaders.CONTENT_LANGUAGE,
        HttpHeaders.CONTENT_DISPOSITION,
        HttpHeaders.CONTENT_LOCATION,
        HttpHeaders.LOCATION,
        HttpHeaders.RETRY_AFTER,
        "Age");
    /**
     * The policy a body relayed byte for byte is served with, the one an upload is served with on its own origin: the
     * bytes are the origin's but served from this origin, so they must run nothing and load nothing here. The origin's
     * own policy is not forwarded, being bound to the origin; a body re-serialized from a Model or a result set is the
     * proxy's own and needs none.
     */
    private static final String SANDBOX_POLICY = "default-src 'none'; sandbox";
    /**
     * Conditional request headers forwarded verbatim to the upstream so preconditions are evaluated
     * at the origin: {@code If-Match}/{@code If-Unmodified-Since} carry optimistic-concurrency
     * validators on writes, {@code If-None-Match}/{@code If-Modified-Since} carry cache validation on
     * reads. Excludes {@code Authorization}/{@code Cookie} (agent identity is delegated explicitly via
     * {@link WebIDDelegationFilter}/{@link IDTokenDelegationFilter}) and {@code Range}, whose byte
     * offsets do not survive the Model re-serialization the proxy performs.
     */
    private static final Set<String> FORWARDED_REQUEST_HEADERS = Set.of(
        HttpHeaders.IF_MATCH,
        HttpHeaders.IF_NONE_MATCH,
        HttpHeaders.IF_MODIFIED_SINCE,
        HttpHeaders.IF_UNMODIFIED_SINCE);

    @Inject com.atomgraph.linkeddatahub.Application system;
    @Inject MediaTypes mediaTypes;
    @Inject jakarta.inject.Provider<Optional<Dataspace>> dataspace;
    @Context Request request;
    @Context HttpHeaders httpHeaders;

    @Override
    public void filter(ContainerRequestContext requestContext) throws IOException
    {
        Optional<URI> targetOpt = resolveTargetURI(requestContext);
        if (targetOpt.isEmpty()) return; // not a proxy request

        URI targetURI = targetOpt.get();

        // strip #fragment (servers do not receive fragment identifiers)
        if (targetURI.getFragment() != null)
        {
            try
            {
                targetURI = new URI(targetURI.getScheme(), targetURI.getAuthority(), targetURI.getPath(), targetURI.getQuery(), null);
            }
            catch (URISyntaxException ex)
            {
                // should not happen when only removing the fragment
            }
        }

        // with the proxy disabled, refuse a target that is neither one of this instance's dataspaces nor a mapped document
        // before the (X)HTML bypass below: that bypass renders the app shell for whatever ?uri= names, so every distinct
        // value is an uncached server-side render with its own requests to /ns and /sparql, and the shell is useless anyway
        // when the RDF request it then issues is refused. A burst of 2,500 such renders exhausted the platform's heap
        boolean isRegisteredApp = getSystem().matchApp(targetURI) != null;
        // the endpoint of a service the deployment declares for an extension (a Neptune cluster, say): forwarded with the
        // extension's components (its request signing), on an address the deployment chose, so even an internal one
        List<Object> serviceComponents = getSystem().getDeclaredServiceComponents(targetURI);
        boolean isDeclaredService = !serviceComponents.isEmpty();
        if (!getSystem().isEnableLinkedDataProxy() && !isRegisteredApp && !isDeclaredService && !getSystem().getRepository().isMapped(targetURI.toString()))
            throw new ForbiddenException("Linked Data proxy not enabled");

        // do not proxy requests from clients whose top-ranked acceptable type is (X)HTML — they
        // expect the app shell, which the downstream handler serves. Browsers list text/html (or
        // application/xhtml+xml) at q=1.0; API clients that happen to also accept (X)HTML at a
        // lower q (e.g. SaxonJS document() sends application/xml q=1.0, application/xhtml+xml q=0.8)
        // must still reach the proxy.
        // (X)HTML is not offered for proxied documents — rendering external RDF as HTML server-side
        // (SPARQL DESCRIBE + XSLT) is expensive and creates a resource-exhaustion attack vector.
        // Per the JAX-RS spec, getAcceptableMediaTypes() is sorted by q descending, so the first
        // non-wildcard type is the top-ranked one.
        for (MediaType mt : requestContext.getAcceptableMediaTypes())
        {
            if (mt.isWildcardType() || mt.isWildcardSubtype()) continue;
            if (mt.isCompatible(MediaType.TEXT_HTML_TYPE) || mt.isCompatible(MediaType.APPLICATION_XHTML_XML_TYPE)) return;
            break; // first non-wildcard wasn't (X)HTML — proceed with proxy
        }

        boolean isSafeMethod = "GET".equalsIgnoreCase(requestContext.getMethod())
            || "HEAD".equalsIgnoreCase(requestContext.getMethod());

        // serve mapped URIs (e.g. system ontologies) directly from the DataManager cache
        if (isSafeMethod && getSystem().getRepository().isMapped(targetURI.toString()))
        {
            if (log.isDebugEnabled()) log.debug("Serving mapped URI from DataManager cache: {}", targetURI);
            Model model = org.apache.jena.rdf.model.ModelFactory.createModelForGraph(getSystem().getRepository().get(targetURI.toString()));
            requestContext.abortWith(getResponse(model, Response.Status.OK));
            return;
        }

        if (!isRegisteredApp && !isDeclaredService && !getSystem().isEnableLinkedDataProxy())
            throw new ForbiddenException("Linked Data proxy not enabled"); // GET is supported, the proxy is not offered
        if (isDeclaredService) authorizeDeclaredService(requestContext);
        // LNK-009: validate that the target URI is not an internal/private address (SSRF protection). A declared service's
        // endpoint is the deployment's choice, not the caller's: a cluster inside the VPC is on a private address
        else getSystem().getURLValidator().validate(targetURI);

        // an authenticated caller is delegated with the platform's certificate plus On-Behalf-Of, which the origin verifies
        // against acl:delegates by dereferencing the caller's WebID - any instance can, not only this one. Reads are
        // delegated only to this instance's dataspaces, so browsing a foreign origin does not announce the caller to it;
        // writes are delegated to any origin, as a write to another instance needs the caller's access there. The ID token
        // is a bearer credential and goes to this instance's dataspaces only. Every other request goes out with no
        // certificate and no delegation
        AgentContext agentContext = (AgentContext) requestContext.getProperty(AgentContext.class.getCanonicalName());
        // a target per redirect hop, delegated by that hop's origin and method: a write a 303 turns into a GET reaches its
        // next hop as a read, so it is not delegated to a foreign origin there either
        final URI declaredTarget = targetURI;
        BiFunction<URI, String, WebTarget> targets = (uri, method) ->
        {
            // a declared service gets its extension's components and no certificate or delegation: it is not a dataspace,
            // and it authenticates the platform its own way. A redirect elsewhere is an ordinary hop, validated as such
            if (isDeclaredService && uri.equals(declaredTarget))
            {
                WebTarget target = getSystem().getExternalNoCertClient().target(uri);
                serviceComponents.forEach(target::register);
                return target;
            }

            boolean isDataspace = getSystem().matchApp(uri) != null;
            boolean isRead = HttpMethod.GET.equalsIgnoreCase(method) || HttpMethod.HEAD.equalsIgnoreCase(method);
            boolean isDelegated = agentContext != null && (isDataspace || !isRead);
            WebTarget target = (isDelegated ? getSystem().getExternalClient() : getSystem().getExternalNoCertClient()).target(uri);
            if (isDataspace) return GraphStoreClient.delegate(target, agentContext, true, requestContext.getUriInfo().getBaseUri().getPath());
            if (isDelegated) target.register(new WebIDDelegationFilter(agentContext.getAgent()));
            return target;
        };

        MediaType[] clientAcceptTypes = requestContext.getAcceptableMediaTypes().toArray(MediaType[]::new);
        // asked once, before the first hop: that hop consumes and closes the entity stream, and asking again on a hop a
        // 303 led to throws on the closed stream. A write that declares a media type carries a body even when it is
        // empty, which hasEntity() reports as none: the origin needs the Content-Type to read it, and refuses with 400
        // the empty append it answers 204 directly
        boolean hasEntity = requestContext.hasEntity() ||
            (requestContext.getMediaType() != null && Set.of(HttpMethod.POST, HttpMethod.PUT, HttpMethod.PATCH).contains(requestContext.getMethod().toUpperCase(Locale.ROOT)));
        if (log.isDebugEnabled()) log.debug("Proxying {} {} → {}", requestContext.getMethod(), requestContext.getUriInfo().getRequestUri(), targetURI);

        try
        {
            // every redirect hop is validated like targetURI
            Response clientResponse = new RedirectingClient(getSystem().getURLValidator()).invoke(targets, targetURI, requestContext.getMethod(), (target, method) ->
            {
                Invocation.Builder builder = target.request().
                    accept(clientAcceptTypes).
                    header(HttpHeaders.USER_AGENT, GraphStoreClient.USER_AGENT);

                // forward conditional request headers so preconditions reach the origin, which owns the
                // validators - without this the origin sees an unconditional request and a proxied If-Match
                // write silently loses its optimistic-concurrency guard
                for (String name : FORWARDED_REQUEST_HEADERS)
                {
                    String value = requestContext.getHeaderString(name);
                    if (value != null) builder.header(name, value);
                }

                // the entity goes with the request's own method only (a 303 continues as GET)
                return hasEntity && method.equalsIgnoreCase(requestContext.getMethod())
                    ? builder.method(method, Entity.entity(requestContext.getEntityStream(), requestContext.getMediaType()))
                    : builder.method(method);
            }).response();

            try (clientResponse)
            {
                requestContext.abortWith(getResponse(clientResponse, targetURI, requestContext.getMethod(), List.of(clientAcceptTypes)));
            }
        }
        catch (MessageBodyProviderNotFoundException ex)
        {
            if (log.isWarnEnabled()) log.warn("Proxied URI {} returned non-RDF media type", targetURI);
            throw new NotAcceptableException(ex);
        }
        catch (RiotException ex)
        {
            if (log.isWarnEnabled()) log.warn("Proxied URI {} returned body typed as RDF but unparseable", targetURI);
            throw new BadGatewayException(ex);
        }
        catch (ProcessingException ex)
        {
            if (log.isWarnEnabled()) log.warn("Could not dereference proxied URI: {}", targetURI, ex);
            throw new BadGatewayException(ex);
        }
    }

    /**
     * Authorizes a proxied request to a declared service as a query of the dataspace's own SPARQL endpoint: the request
     * reads the deployment's store on the agent's behalf, so whoever may query the dataspace's endpoint may query this
     * one, and no one else. A public dataspace lets anyone read, as it lets anyone read its endpoint; otherwise the agent
     * needs <code>acl:Read</code> on <code>{base}sparql</code> for <code>GET</code> and <code>HEAD</code>, and
     * <code>acl:Append</code> for <code>POST</code>, the modes its seeded authorization grants authenticated agents.
     * Other methods are refused.
     *
     * @param requestContext the request
     * @throws AuthorizationException if the agent may not query the dataspace
     */
    protected void authorizeDeclaredService(ContainerRequestContext requestContext)
    {
        Dataspace dataspace = getDataspace().orElseThrow(() -> new ForbiddenException("No dataspace to authorize the service request against"));
        String method = requestContext.getMethod().toUpperCase(Locale.ROOT);
        boolean isRead = HttpMethod.GET.equals(method) || HttpMethod.HEAD.equals(method);
        if (!isRead && !HttpMethod.POST.equals(method)) throw new ForbiddenException("Only queries are forwarded to a declared service");
        if (isRead && dataspace.isReadAllowed()) return;

        Resource accessMode = isRead ? ACL.Read : ACL.Append;
        Agent agent = requestContext.getSecurityContext() != null && requestContext.getSecurityContext().getUserPrincipal() instanceof Agent principal ? principal : null;
        Resource endpoint = ResourceFactory.createResource(dataspace.getBase().getURI() + ServiceTargets.SPARQL_PATH);
        Authorizer authorizer = new Authorizer(getSystem(), dataspace);
        if (authorizer.authorize(authorizer.getDocumentContext(endpoint), agent, accessMode) == null)
            throw new AuthorizationException("Access not authorized for the dataspace's SPARQL endpoint", URI.create(endpoint.getURI()), accessMode);
    }

    /**
     * Resolves the proxy target URI for the current request.
     * Returns empty if this request should not be proxied.
     *
     * @param requestContext the current request context
     * @return optional target URI to proxy to
     */
    protected Optional<URI> resolveTargetURI(ContainerRequestContext requestContext)
    {
        // external ?uri= — ApplicationFilter strips it from UriInfo and stores it here
        URI proxyTarget = (URI) requestContext.getProperty(AC.uri.getURI());
        if (proxyTarget != null) return Optional.of(proxyTarget);

        return Optional.empty();
    }

    /**
     * Converts the proxy target's HTTP response into a JAX-RS response for the original caller.
     * Dispatches on upstream {@code Content-Type} via Jena's live RIOT registry:
     * <ul>
     *   <li>{@link RDFLanguages#contentTypeToLang} + {@link ResultSetReaderRegistry#isRegistered}
     *       → parse as {@code SPARQLResult}, re-serialize through
     *       {@link #getResponse(SPARQLResult, Response.StatusType)}: a result set, or the boolean an ASK answers with;</li>
     *   <li>{@link RDFLanguages#contentTypeToLang} only → parse as {@code Model}, re-serialize
     *       through {@link #getResponse(Model, Response.StatusType)} so the client gets the
     *       format it asked for via {@code Accept};</li>
     *   <li>anything else → pipe raw bytes with upstream {@code Content-Type} verbatim, if the
     *       client accepts that type, otherwise {@code 406 Not Acceptable}.</li>
     * </ul>
     * Why the live RIOT registry and not {@code MediaTypes.getReadable(...)}: the latter is a
     * static-initializer snapshot built the first time {@code client.MediaTypes} loads, which
     * happens during {@code Application}'s constructor argument evaluation — before the
     * constructor body registers the late langs (HTML, RDFPOST). Those langs are present in the
     * live RIOT registry by request time (which is why {@code ModelProvider.isReadable} also
     * queries it directly), but they are permanently absent from the {@code MediaTypes} snapshot.
     * <p>
     * Selecting the entity class up-front from the upstream {@code Content-Type} guarantees the
     * later {@code selectVariant} call inside the typed builders runs over a single-class writable
     * list (Model-only or ResultSet-only), so the cross-class mismatch fixed by commit
     * {@code 56f7730cf} (pre-selecting a variant from a combined {@code Model+ResultSet} list
     * before knowing the entity type, then writing a {@code Model} body to a sparql-results
     * variant → 500) is structurally unreachable: by the time {@code selectVariant} runs, the
     * entity class is known.
     * <p>
     * {@code Link} headers and end-to-end cache/content headers from upstream are overlaid on top
     * of all three branches. The Model and raw branches forward the origin's {@code ETag}/{@code Last-Modified}
     * (writes against the proxied document send {@code If-Match} through this proxy to the origin, which
     * compares against its own validator); only the ResultSet branch keeps the builder-stamped validators.
     *
     * @param clientResponse response from the proxy target
     * @param targetURI upstream URI (used as the parse base URI hint for {@code ModelProvider})
     * @param method HTTP method
     * @param acceptable media types the original caller accepts, in preference order
     * @return JAX-RS response to return to the original caller
     */
    protected Response getResponse(Response clientResponse, URI targetURI, String method, List<MediaType> acceptable)
    {
        // HEAD responses have no body by HTTP semantics. Routing them through
        // the typed branches below would parse an empty entity into an empty
        // Model/ResultSet, then re-stamp ETag/Last-Modified off that empty
        // value — producing validators that disagree with the upstream GET.
        // Forward the upstream headers (including ETag) verbatim instead.
        if (HttpMethod.HEAD.equalsIgnoreCase(method))
        {
            // the same 406 a GET gets for a non-RDF body the caller does not accept
            if (clientResponse.getStatusInfo().getFamily() == Response.Status.Family.SUCCESSFUL && !isAcceptable(clientResponse.getMediaType(), acceptable))
                throw new NotAcceptableException();

            Response.ResponseBuilder rb = Response.status(clientResponse.getStatus());
            if (clientResponse.getMediaType() != null) rb.type(clientResponse.getMediaType());
            return overlayHeaders(rb.build(), clientResponse, true);
        }

        if (clientResponse.getMediaType() == null)
        {
            Response.ResponseBuilder rb = Response.status(clientResponse.getStatus());
            for (String name : FORWARDED_RESPONSE_HEADERS)
            {
                String value = clientResponse.getHeaderString(name);
                if (value != null) rb.header(name, value);
            }
            return rb.build();
        }

        // error responses relay verbatim: the body is a diagnostic representation, not negotiable
        // content, so it must not go through the Model/ResultSet re-serialization branches - parsing a
        // non-RDF or empty error body there throws and masks the origin's status as 502/406. A proxied
        // write that the origin rejects (412 on a stale If-Match, 401/403 on an unauthorized delta)
        // must reach the client as that status, with the origin's validators forwarded
        Response.Status.Family family = clientResponse.getStatusInfo().getFamily();
        if (family == Response.Status.Family.CLIENT_ERROR || family == Response.Status.Family.SERVER_ERROR)
        {
            clientResponse.bufferEntity();
            Response.ResponseBuilder rb = Response.status(clientResponse.getStatus()).
                type(clientResponse.getMediaType()).
                entity(clientResponse.readEntity(InputStream.class)).
                header("Content-Security-Policy", SANDBOX_POLICY);
            return overlayHeaders(rb.build(), clientResponse, true);
        }

        // dispatch on the live Jena RIOT registry — same predicate ModelProvider.isReadable uses,
        // so any RDF lang Jersey can read into a Model (including HTML via HtmlJsonLDReader and
        // RDFPOST) routes to the Model branch. We can't use MediaTypes.getReadable(Model.class)
        // here: that list is captured by a static initializer in client.MediaTypes the first time
        // its class is loaded — earlier than Application's constructor body registers the late
        // langs (HTML, RDFPOST), so they're permanently absent from the static snapshot.
        MediaType upstreamCT = clientResponse.getMediaType();
        MediaType formatType = new MediaType(upstreamCT.getType(), upstreamCT.getSubtype()); // strip charset
        Lang lang = RDFLanguages.contentTypeToLang(formatType.toString());

        if (lang != null && ResultSetReaderRegistry.isRegistered(lang))
        {
            // a results body is a result set or, when the upstream answered an ASK, a boolean; the content type does not
            // say which, and reading a boolean as a result set throws
            SPARQLResult result = clientResponse.readEntity(SPARQLResult.class);
            return overlayHeaders(getResponse(result, clientResponse.getStatusInfo()), clientResponse, false);
        }

        if (lang != null)
        {
            // base URI hint so ModelProvider (and HtmlJsonLDReader through it) resolve relative IRIs against the upstream URI
            clientResponse.getHeaders().putSingle(ModelProvider.REQUEST_URI_HEADER, targetURI.toString());
            Model model;
            try
            {
                model = clientResponse.readEntity(Model.class);
            }
            catch (RiotException ex)
            {
                // an HTML page carrying no JSON-LD is a document for people with no RDF representation, which is what
                // the caller asked for: 406, so the client opens the page itself. A 502 would say the origin failed
                if (HtmlJsonLDReaderFactory.HTML.equals(lang))
                {
                    if (log.isDebugEnabled()) log.debug("Proxied URI {} returned HTML with no readable JSON-LD", targetURI);
                    throw new NotAcceptableException(ex);
                }
                throw ex;
            }
            // forward the origin's validators (replacing the ones the Model builder stamps off the re-serialized
            // bytes): a client editing the proxied document sends If-Match through this proxy to the origin, which
            // compares against its own ETag - a re-serialization validator would 412 every proxied write. The proxy
            // performs no byte-validator-dependent features of its own (no Range, no conditional evaluation), so the
            // origin's resource-state validator is the correct one to surface
            return overlayHeaders(getResponse(model, clientResponse.getStatusInfo()), clientResponse, true);
        }

        // upstream is neither RDF nor SPARQL results - a type the caller did not ask for is 406, as for HTML without
        // JSON-LD above: a client asking for RDF (the object block) then embeds the URI itself instead of receiving bytes
        // it cannot read
        if (!isAcceptable(upstreamCT, acceptable)) throw new NotAcceptableException();

        // pipe raw bytes; buffer so the stream remains readable after try-with-resources closes the client response
        clientResponse.bufferEntity();
        InputStream entity = clientResponse.readEntity(InputStream.class);

        Response.ResponseBuilder rb = Response.status(clientResponse.getStatus()).
            type(upstreamCT).
            entity(entity).
            header("Content-Security-Policy", SANDBOX_POLICY);

        return overlayHeaders(rb.build(), clientResponse, true);
    }

    /**
     * Returns whether an upstream body of the given type can answer the caller. An RDF or SPARQL results type always
     * can, since it is re-serialized into the format the caller asked for; any other type only if the caller accepts it.
     *
     * @param upstreamType upstream {@code Content-Type}, if any
     * @param acceptable media types the original caller accepts
     * @return true if the body can be served
     */
    protected boolean isAcceptable(MediaType upstreamType, List<MediaType> acceptable)
    {
        if (upstreamType == null) return true;

        MediaType formatType = new MediaType(upstreamType.getType(), upstreamType.getSubtype()); // strip charset
        if (RDFLanguages.contentTypeToLang(formatType.toString()) != null) return true;

        return acceptable.stream().anyMatch(formatType::isCompatible);
    }

    /**
     * Copies the upstream {@code Link} and end-to-end cache/content headers onto the given
     * built response, replacing any locally stamped values. {@code ETag}/{@code Last-Modified}
     * are skipped when {@code copyValidators} is {@code false} (the ResultSet branch), where the
     * builder-stamped validators stand. The Model branch forwards the origin's validators so
     * {@code If-Match} preconditions on proxied writes validate against the origin's own ETag.
     *
     * @param response the response built by the typed or raw branch
     * @param clientResponse upstream response to copy headers from
     * @param copyValidators whether to forward {@code ETag} and {@code Last-Modified}
     * @return response with overlaid upstream headers
     */
    protected Response overlayHeaders(Response response, Response clientResponse, boolean copyValidators)
    {
        Response.ResponseBuilder rb = Response.fromResponse(response);

        // forward all Link headers from the external response so the client receives remote hypermedia
        // (e.g. sd:endpoint pointing to the remote SPARQL endpoint);
        // ResponseHeadersFilter will see sd:endpoint already present and skip injecting the local one
        String linkHeader = clientResponse.getHeaderString(HttpHeaders.LINK);
        if (linkHeader != null)
            for (String part : LINK_SPLITTER.split(linkHeader))
                rb.header(HttpHeaders.LINK, part.trim());

        for (String name : FORWARDED_RESPONSE_HEADERS)
        {
            if (!copyValidators && (HttpHeaders.ETAG.equalsIgnoreCase(name) || HttpHeaders.LAST_MODIFIED.equalsIgnoreCase(name))) continue;
            String value = clientResponse.getHeaderString(name);
            if (value != null) rb.header(name, null).header(name, value); // replace, not append - the upstream value overlays any locally stamped one
        }

        rb.header(HttpHeaders.VARY, null).header(HttpHeaders.VARY, mergeVary(response.getHeaderString(HttpHeaders.VARY), clientResponse.getHeaderString(HttpHeaders.VARY)));

        return rb.build();
    }

    /**
     * Merges the locally stamped {@code Vary} with the upstream's, always including {@code Accept}. The upstream's
     * value describes how the upstream's representation varies, and the proxy's varies on more: this filter itself
     * chooses between the application shell and the proxied body by {@code Accept}, and the typed branches re-serialize
     * into the negotiated format. Replacing the local value with the upstream's let a cache store the proxied RDF under
     * the bare URL — an upstream's {@code Cache-Control: max-age=300} with {@code Vary: Accept-Encoding} served the
     * next browser navigation RDF/XML for five minutes.
     *
     * @param local the {@code Vary} stamped on the locally built response, or {@code null}
     * @param upstream the upstream's {@code Vary}, or {@code null}
     * @return the merged field list, or {@code *} if either side varies on everything
     */
    protected static String mergeVary(String local, String upstream)
    {
        Set<String> seen = new HashSet<>();
        List<String> fields = new ArrayList<>();
        for (String value : new String[] { HttpHeaders.ACCEPT, local, upstream })
            if (value != null)
                for (String field : value.split(","))
                {
                    String trimmed = field.trim();
                    if (trimmed.equals("*")) return "*";
                    if (!trimmed.isEmpty() && seen.add(trimmed.toLowerCase(Locale.ROOT))) fields.add(trimmed); // field names are case-insensitive
                }

        return String.join(", ", fields);
    }

    /**
     * Builds a response for the given RDF model with type-appropriate content negotiation.
     * Used for locally-served responses (DataManager cache) and for
     * the proxy's Model branch.
     *
     * @param model RDF model
     * @param statusType response status
     * @return JAX-RS response
     */
    protected Response getResponse(Model model, Response.StatusType statusType)
    {
        List<MediaType> writableTypes = new ArrayList<>(getMediaTypes().getWritable(Model.class));
        writableTypes.removeIf(mt -> mt.isCompatible(MediaType.TEXT_HTML_TYPE) ||
            mt.isCompatible(MediaType.APPLICATION_XHTML_XML_TYPE));

        return new com.atomgraph.core.model.impl.Response(getRequest(), getHttpHeaders(),
                model,
                null,
                new EntityTag(Long.toHexString(ModelUtils.hashModel(model))),
                writableTypes,
                getSystem().getSupportedLanguages(),
                new ArrayList<>(),
                new HTMLMediaTypePredicate()).
            getResponseBuilder().
            status(statusType).
            build();
    }

    /**
     * Builds a response for a SPARQL results body: a result set, or the boolean an ASK answers with.
     *
     * @param result SPARQL result as read from the upstream response
     * @param statusType response status
     * @return JAX-RS response
     */
    protected Response getResponse(SPARQLResult result, Response.StatusType statusType)
    {
        if (result.isBoolean()) return getBooleanResponse(result, statusType);
        if (result.isResultSet()) return getResponse((ResultSetRewindable)result.getResultSet(), statusType); // SPARQLResultProvider reads rows rewindable

        throw new IllegalArgumentException("A SPARQL results body holds a result set or a boolean");
    }

    /**
     * Builds a response for the boolean result of an ASK, offering only the result set media types a boolean can be
     * written in: Jena has no boolean encoding in Thrift or Protobuf, and (X)HTML has no writer for one.
     *
     * @param result boolean result
     * @param statusType response status
     * @return JAX-RS response
     */
    protected Response getBooleanResponse(SPARQLResult result, Response.StatusType statusType)
    {
        if (!result.isBoolean()) throw new IllegalArgumentException("SPARQLResult is not a boolean");

        return new com.atomgraph.core.model.impl.Response(getRequest(), getHttpHeaders(),
                result,
                null,
                new EntityTag(Long.toHexString(ResultSetUtils.hashBoolean(result.getBooleanResult()))),
                getMediaTypes().getWritable(ResultSet.class).stream().filter(SPARQLResultProvider::isBooleanWriteable).toList(),
                getSystem().getSupportedLanguages(),
                new ArrayList<>(),
                new HTMLMediaTypePredicate()).
            getResponseBuilder().
            status(statusType).
            build();
    }

    /**
     * Builds a response for the given SPARQL result set with type-appropriate content negotiation.
     * Used by the proxy's ResultSet branch when an upstream returns SPARQL results.
     *
     * @param resultSet SPARQL result set (rewindable so we can hash without consuming)
     * @param statusType response status
     * @return JAX-RS response
     */
    protected Response getResponse(ResultSetRewindable resultSet, Response.StatusType statusType)
    {
        long hash = ResultSetUtils.hashResultSet(resultSet);
        resultSet.reset();

        return new com.atomgraph.core.model.impl.Response(getRequest(), getHttpHeaders(),
                resultSet,
                null,
                new EntityTag(Long.toHexString(hash)),
                getMediaTypes().getWritable(ResultSet.class),
                getSystem().getSupportedLanguages(),
                new ArrayList<>(),
                new HTMLMediaTypePredicate()).
            getResponseBuilder().
            status(statusType).
            build();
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
     * Returns the dataspace the request was matched to.
     *
     * @return optional dataspace
     */
    public Optional<Dataspace> getDataspace()
    {
        return dataspace.get();
    }

    /**
     * Returns the media types registry used for content negotiation and outbound {@code Accept} headers.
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

}
