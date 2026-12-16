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
package com.atomgraph.linkeddatahub.server.filter.request;

import com.atomgraph.client.vocabulary.AC;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import com.atomgraph.linkeddatahub.writer.Mode;
import java.io.IOException;
import java.util.Collections;
import java.util.List;
import java.util.Optional;
import java.util.stream.Collectors;
import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.BadRequestException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;
import java.net.URISyntaxException;
import java.util.Map.Entry;
import org.apache.jena.rdf.model.Resource;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Request filter that sets request attribute with name <code>lds:Dataspace</code> and the current dataspace as the value
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@PreMatching
@Priority(700)
public class ApplicationFilter implements ContainerRequestFilter
{

    private static final Logger log = LoggerFactory.getLogger(ApplicationFilter.class);
    
    @Inject com.atomgraph.linkeddatahub.Application system;

    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        // used by ModeFactory and ModelXSLTWriterBase - set early so it's available even if app matching fails
        if (request.getUriInfo().getQueryParameters().containsKey(AC.mode.getLocalName()))
        {
            List<String> modeUris = request.getUriInfo().getQueryParameters().get(AC.mode.getLocalName());
            List<Mode> modes = modeUris.stream().map(Mode::new).collect(Collectors.toList());
            request.setProperty(AC.mode.getURI(), modes);
        }
        else request.setProperty(AC.mode.getURI(), Collections.emptyList());

        // set early so content negotiation works even if app matching fails
        if (request.getUriInfo().getQueryParameters().containsKey(AC.accept.getLocalName()))
            setAccept(request, request.getUriInfo().getQueryParameters().getFirst(AC.accept.getLocalName()));

        // there always have to be an app
        Resource appResource = getSystem().matchApp(request.getUriInfo().getAbsolutePath());
        if (appResource == null)
        {
            // Set empty Optional so response filters can safely check
            request.setProperty(LDS.Dataspace.getURI(), Optional.empty());
            throw new NotFoundException("Request URI '" + request.getUriInfo().getAbsolutePath() + "' has not matched any lds:Dataspace");
        }

        // instead of InfModel, do faster explicit checks for subclasses and add rdf:type
        if (!appResource.canAs(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class) &&
                !appResource.canAs(com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace.class) &&
                !appResource.canAs(com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace.class))
            throw new IllegalStateException("Resource <" + appResource + "> cannot be cast to lds:Dataspace");

        com.atomgraph.linkeddatahub.dataspaces.model.Dataspace app = appResource.as(com.atomgraph.linkeddatahub.dataspaces.model.Dataspace.class);
        request.setProperty(LDS.Dataspace.getURI(), Optional.of(app)); // wrap in Optional so response filters can handle missing applications
        
        // use the ?uri URL parameter to override the effective request URI if its URI value is relative to the app's base URI
        final URI requestURI;
        if (request.getUriInfo().getQueryParameters().containsKey(AC.uri.getLocalName()))
            try
            {
                URI graphURI = new URI(request.getUriInfo().getQueryParameters().getFirst(AC.uri.getLocalName()));
                if (!app.getBaseURI().relativize(graphURI).isAbsolute()) // if ?graph query param value is relative to the app's base URI
                {
                    // pass on query parameters except ?graph
                    MultivaluedMap<String, String> queryParams = new MultivaluedHashMap();
                    queryParams.putAll(request.getUriInfo().getQueryParameters());
                    queryParams.remove(AC.uri.getLocalName());

                    UriBuilder builder = UriBuilder.fromUri(graphURI);
                    
                    for (Entry<String, List<String>> params : queryParams.entrySet())
                        for (String value : params.getValue())
                            builder.queryParam(params.getKey(), value);
                        
                    requestURI = builder.build();
                }
                else
                {
                    // only an http(s) document is opened: ?uri= is anyone's to set, and the client opens the document it names
                    if (!"http".equalsIgnoreCase(graphURI.getScheme()) && !"https".equalsIgnoreCase(graphURI.getScheme()))
                        throw new BadRequestException("URI <" + graphURI + "> is not an http(s) URI");
                    // ?uri= naming another origin's document is the address of the page that browses it: the app shell,
                    // whose client reads the document from its own origin. The server serves nothing of the document
                    if (!isShellRequest(request))
                        throw new NotFoundException("<" + graphURI + "> is not served here: dereference it");

                    request.setProperty(AC.uri.getURI(), graphURI); // the document the shell's client browses

                    // strip ?uri= from the effective request URI — server-side sees only the path;
                    // the ContainerRequestContext property is the sole indicator of the browsed document
                    MultivaluedMap<String, String> externalQueryParams = new MultivaluedHashMap();
                    externalQueryParams.putAll(request.getUriInfo().getQueryParameters());
                    externalQueryParams.remove(AC.uri.getLocalName());

                    UriBuilder externalBuilder = UriBuilder.fromUri(request.getUriInfo().getAbsolutePath());
                    for (Entry<String, List<String>> params : externalQueryParams.entrySet())
                        for (String value : params.getValue())
                            externalBuilder.queryParam(params.getKey(), value);

                    requestURI = externalBuilder.build();
                }
            }
            catch (URISyntaxException ex)
            {
                if (log.isErrorEnabled()) log.error("Graph URI syntax error", ex);
                throw new BadRequestException(ex);
            }
        else requestURI = request.getUriInfo().getRequestUri();
        request.setRequestUri(app.getBaseURI(), requestURI); // there's always a base URI

        // a request for a mounted URI is served by the mount resource, after authentication and authorization
        Resource mountResource = getSystem().matchMount(request.getUriInfo().getAbsolutePath());
        if (mountResource != null)
        {
            // instead of InfModel, do faster explicit checks for subclasses and add rdf:type
            if (!mountResource.canAs(com.atomgraph.linkeddatahub.dataspaces.model.Mount.class))
                throw new IllegalStateException("Resource <" + mountResource + "> cannot be cast to lds:Mount");

            com.atomgraph.linkeddatahub.dataspaces.model.Mount mount = mountResource.as(com.atomgraph.linkeddatahub.dataspaces.model.Mount.class);
            if (log.isDebugEnabled()) log.debug("Request URI <{}> has matched lds:Mount <{}>", request.getUriInfo().getRequestUri(), mount);
            request.setProperty(LDS.Mount.getURI(), Optional.of(mount));
        }
        else request.setProperty(LDS.Mount.getURI(), Optional.empty());
    }

    /**
     * Replaces the <code>Accept</code> header with the value of the <code>accept</code> query parameter.
     * The parameter names a single media type, which <code>DocumentHierarchyGraphStoreImpl.getWritableMediaTypes()</code>
     * parses as one. A value that does not parse as one is refused with 400 Bad Request before the header is touched:
     * the exception mapper that writes the 400 negotiates its response through that header, and would fail on the
     * malformed value and send a 500 instead.
     * The typical malformed value is <code>application/ld json</code>, from a link that left the <code>+</code> of
     * <code>application/ld+json</code> unencoded.
     *
     * @param request request context
     * @param accept query parameter value
     */
    public void setAccept(ContainerRequestContext request, String accept)
    {
        try
        {
            MediaType.valueOf(accept);
        }
        catch (IllegalArgumentException ex)
        {
            throw new BadRequestException("Malformed '" + AC.accept.getLocalName() + "' query parameter value: '" + accept + "'", ex);
        }

        request.getHeaders().putSingle(HttpHeaders.ACCEPT, accept);
    }

    /**
     * Returns the system application.
     * 
     * @return system app
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }
    
    /**
     * Returns true if the request asks for the app shell: a <code>GET</code> or <code>HEAD</code> whose top-ranked
     * acceptable type is (X)HTML. Browsers list <code>text/html</code> (or <code>application/xhtml+xml</code>) first;
     * a client that only also accepts (X)HTML at a lower quality, as Saxon-JS's <code>document()</code> does, asks for
     * the document itself.
     *
     * @param request the request
     * @return true if the shell is asked for
     */
    protected boolean isShellRequest(ContainerRequestContext request)
    {
        if (!"GET".equalsIgnoreCase(request.getMethod()) && !"HEAD".equalsIgnoreCase(request.getMethod())) return false;

        for (MediaType mediaType : request.getAcceptableMediaTypes())
        {
            if (mediaType.isWildcardType() || mediaType.isWildcardSubtype()) continue;
            return mediaType.isCompatible(MediaType.TEXT_HTML_TYPE) || mediaType.isCompatible(MediaType.APPLICATION_XHTML_XML_TYPE);
        }
        return false;
    }

}