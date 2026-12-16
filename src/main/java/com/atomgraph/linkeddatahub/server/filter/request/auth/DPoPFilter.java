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
package com.atomgraph.linkeddatahub.server.filter.request.auth;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.server.exception.auth.webid.WebIDLoadingException;
import com.atomgraph.linkeddatahub.server.filter.request.AuthenticationFilter;
import com.atomgraph.linkeddatahub.server.oidc.Issuer;
import com.atomgraph.linkeddatahub.server.oidc.TokenVerifier;
import com.atomgraph.linkeddatahub.server.security.WebIDSecurityContext;
import com.atomgraph.linkeddatahub.vocabulary.FOAF;
import com.atomgraph.linkeddatahub.vocabulary.Solid;
import jakarta.annotation.Priority;
import jakarta.ws.rs.NotAuthorizedException;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.SecurityContext;
import java.io.IOException;
import java.net.URI;
import java.util.List;
import java.util.stream.Collectors;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.RDFNode;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.RDF;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Authenticates a request by a Solid-OIDC access token and its DPoP proof: as the token's WebID, when the WebID's
 * profile names the token's issuer as its <code>solid:oidcIssuer</code>. Any provider's token is accepted on those terms,
 * this deployment's own, another instance's, or any Solid provider's, so an agent is the same agent on every origin it
 * reaches with a token.
 * <p>
 * It runs before the client certificate and the login cookie are looked at. A request that carries a token is
 * authenticated by that token or refused, never by credentials the browser added on its own: a token is what the page
 * chose to send. It is also what lets a write from another origin through ({@link com.atomgraph.linkeddatahub.server.filter.request.OriginFilter}),
 * since a token is never sent without the page sending it.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@PreMatching
@Priority(Priorities.USER - 5) // after SessionFilter, before WebIDFilter: a token the page sends outranks a certificate the browser sends
public class DPoPFilter extends AuthenticationFilter
{

    private static final Logger log = LoggerFactory.getLogger(DPoPFilter.class);

    /** The authentication scheme */
    public static final String AUTH_SCHEME = "DPoP";
    /** The header the proof comes in */
    public static final String DPOP_HEADER = "DPoP";

    private final jakarta.ws.rs.core.MediaType[] acceptedTypes = new MediaTypes().getReadable(Model.class).toArray(jakarta.ws.rs.core.MediaType[]::new);

    @Override
    public String getScheme()
    {
        return AUTH_SCHEME;
    }

    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        if (getDataspace().isEmpty()) return; // ApplicationFilter has already answered 404
        if (getAccessToken(request) == null) return;

        super.filter(request);
    }

    /**
     * Returns the DPoP-bound access token the request carries.
     *
     * @param request the request
     * @return token or null
     */
    public static String getAccessToken(ContainerRequestContext request)
    {
        String authorization = request.getHeaderString(HttpHeaders.AUTHORIZATION);
        if (authorization == null || !authorization.regionMatches(true, 0, AUTH_SCHEME + " ", 0, AUTH_SCHEME.length() + 1)) return null;

        return authorization.substring(AUTH_SCHEME.length() + 1).strip();
    }

    @Override
    public SecurityContext authenticate(ContainerRequestContext request)
    {
        String accessToken = getAccessToken(request);
        URI uri = request.getUriInfo().getAbsolutePath(); // the proof names the URI without its query

        try
        {
            TokenVerifier.Verified verified = getSystem().getTokenVerifier().verify(request.getMethod(), uri, accessToken, request.getHeaderString(DPOP_HEADER));
            URI webID = URI.create(verified.webid());
            getSystem().getURLValidator().validate(webID); // LNK-004: the WebID is the token's to name

            Model profile = loadWebID(webID);
            Resource agent = profile.createResource(webID.toString());
            if (!isIssuer(agent, verified.issuer()))
            {
                if (log.isDebugEnabled()) log.debug("The WebID <{}> does not name <{}> as its issuer", webID, verified.issuer());
                throw unauthorized("The WebID does not name the token's issuer");
            }
            getSystem().getWebIDModelCache().put(webID, profile); // now it's safe to cache

            // imitate type inference, otherwise we'll get Jena's polymorphism exception
            return new WebIDSecurityContext(getScheme(), agent.addProperty(RDF.type, FOAF.Agent).as(Agent.class));
        }
        catch (TokenVerifier.InvalidTokenException ex)
        {
            if (log.isDebugEnabled()) log.debug("DPoP-bound access token refused: {}", ex.getMessage());
            throw unauthorized(ex.getMessage());
        }
        catch (ProcessingException | IllegalArgumentException | WebIDLoadingException ex)
        {
            if (log.isDebugEnabled()) log.debug("The WebID of a DPoP-bound access token cannot be read", ex);
            throw unauthorized("The WebID cannot be read");
        }
    }

    /**
     * Tells whether a WebID's profile names the issuer. A trailing slash does not tell issuers apart.
     *
     * @param agent the agent, in its profile
     * @param issuer the issuer
     * @return true if named
     */
    public static boolean isIssuer(Resource agent, String issuer)
    {
        List<String> issuers = agent.listProperties(Solid.oidcIssuer).toList().stream().
            map(statement -> statement.getObject()).
            filter(RDFNode::isURIResource).
            map(node -> stripSlash(node.asResource().getURI())).
            collect(Collectors.toList());

        return issuers.contains(stripSlash(issuer));
    }

    private static String stripSlash(String uri)
    {
        return uri.endsWith("/") ? uri.substring(0, uri.length() - 1) : uri;
    }

    /**
     * Loads a WebID's profile, from the cache if there.
     *
     * @param webID the WebID
     * @return profile
     */
    public Model loadWebID(URI webID)
    {
        Model cached = getSystem().getWebIDModelCache().get(webID);
        if (cached != null) return cached;

        return WebIDFilter.loadWebIDFromURI(getSystem(), getSystem().getNoCertClient(), acceptedTypes, webID);
    }

    /**
     * Returns the refusal of a request whose token does not authenticate it.
     *
     * @param description why
     * @return exception
     */
    public static NotAuthorizedException unauthorized(String description)
    {
        String challenge = AUTH_SCHEME + " error=\"invalid_token\", error_description=\"" + description.replace("\"", "'") + "\", algs=\"" +
            Issuer.DPOP_ALGORITHMS.stream().map(Object::toString).sorted().collect(Collectors.joining(" ")) + "\"";
        return new NotAuthorizedException(Response.status(Response.Status.UNAUTHORIZED).header(HttpHeaders.WWW_AUTHENTICATE, challenge).build());
    }

    @Override
    public void login(Dataspace app, ContainerRequestContext request)
    {
        throw new UnsupportedOperationException("A token is the page's to obtain");
    }

    @Override
    public void logout(Dataspace app, ContainerRequestContext request)
    {
        throw new UnsupportedOperationException("A token is the page's to drop");
    }

}
