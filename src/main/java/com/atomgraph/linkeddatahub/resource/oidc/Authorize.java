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
package com.atomgraph.linkeddatahub.resource.oidc;

import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.server.filter.request.auth.DPoPFilter;
import com.atomgraph.linkeddatahub.server.oidc.Clients;
import com.atomgraph.linkeddatahub.server.oidc.Issuer;
import com.atomgraph.linkeddatahub.server.security.IDTokenSecurityContext;
import jakarta.inject.Inject;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.FormParam;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.SecurityContext;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import java.io.IOException;
import java.net.URI;
import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.Set;
import org.apache.jena.rdf.model.Model;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The provider's authorization endpoint: the browser arrives here from a page that wants a token, and leaves with a
 * code for it, back at the page's callback.
 * <p>
 * The agent is the one the request is already authenticated as, by its certificate or by a Google or ORCID login's
 * cookie on this origin; an agent who is neither is sent to log in first, and comes back here. A page of one of this
 * deployment's dataspaces gets its code at once. Any other client is shown to the agent once, who lets it act for them
 * or not. With <code>prompt=none</code>, nothing is shown: the page learns that a login or a consent is missing.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://openid.net/specs/openid-connect-core-1_0.html#AuthorizationEndpoint">Authorization Endpoint</a>
 */
public class Authorize extends ProviderResource
{

    private static final Logger log = LoggerFactory.getLogger(Authorize.class);

    private final SecurityContext securityContext;
    private final UriInfo uriInfo;

    /**
     * Constructs the endpoint.
     *
     * @param dataspace the dataspace the request is for
     * @param system the system application
     * @param securityContext the request's security context
     * @param uriInfo the request URI
     */
    @Inject
    public Authorize(Dataspace dataspace, com.atomgraph.linkeddatahub.Application system, @Context SecurityContext securityContext, @Context UriInfo uriInfo)
    {
        super(dataspace, system);
        this.securityContext = securityContext;
        this.uriInfo = uriInfo;
    }

    /**
     * Answers an authorization request.
     *
     * @param responseType must be <code>code</code>
     * @param clientId the client ID: the URL of the client's document
     * @param redirectUri where to send the browser back to, one of the client's
     * @param scopeString requested scope
     * @param state the client's state, returned as is
     * @param nonce the nonce the ID token is to carry
     * @param codeChallenge the PKCE challenge
     * @param codeChallengeMethod must be <code>S256</code>
     * @param prompt <code>none</code> asks for no interaction
     * @return response
     */
    @GET
    public Response get(@QueryParam("response_type") String responseType, @QueryParam("client_id") String clientId,
            @QueryParam("redirect_uri") String redirectUri, @QueryParam("scope") String scopeString, @QueryParam("state") String state,
            @QueryParam("nonce") String nonce, @QueryParam("code_challenge") String codeChallenge,
            @QueryParam("code_challenge_method") String codeChallengeMethod, @QueryParam("prompt") String prompt)
    {
        Issuer issuer = getIssuer();

        // until the client and its redirect URI are known, nothing is sent back to the redirect URI: it may be anyone's
        Clients.Registration client = getSystem().getClients().resolve(clientId);
        if (client == null) return Pages.error("This application cannot be signed in to: its client ID document cannot be read.");
        final URI redirect;
        try
        {
            redirect = redirectUri != null ? new URI(redirectUri) : null;
        }
        catch (java.net.URISyntaxException ex)
        {
            return Pages.error("This application asked to be answered at an address that is not its own.");
        }
        if (redirect == null || !client.redirectUris().contains(redirect)) return Pages.error("This application asked to be answered at an address that is not its own.");

        if (!"code".equals(responseType)) return redirectError(redirect, state, "unsupported_response_type", "Only the code flow is supported");
        Set<String> scope = scope(scopeString);
        if (!Issuer.isAcceptableScope(scope)) return redirectError(redirect, state, "invalid_scope", "The scope must include openid and webid");
        if (codeChallenge == null || !"S256".equals(codeChallengeMethod)) return redirectError(redirect, state, "invalid_request", "A PKCE challenge (S256) is required");

        boolean silent = "none".equals(prompt);
        if (!(securityContext.getUserPrincipal() instanceof Agent agent))
        {
            if (silent) return redirectError(redirect, state, "login_required", "The browser is not logged in");
            return Pages.login(getSystem(), uriInfo.getRequestUri());
        }
        // a request authenticated by a token is a page's, not the browser's: it cannot consent to anything for the agent
        if (DPoPFilter.AUTH_SCHEME.equals(securityContext.getAuthenticationScheme())) return redirectError(redirect, state, "login_required", "The browser is not logged in");

        String webid = agent.getURI();
        if (!namesIssuer(webid))
            return redirectError(redirect, state, "access_denied", "The WebID does not name this provider as its issuer");

        String session = session();
        if (client.trusted() || issuer.hasConsent(webid, client.clientId()))
            return redirectCode(redirect, state, issuer.issueCode(new Issuer.Grant(webid, client.clientId(), redirect, codeChallenge, nonce, scope, session)));

        if (silent) return redirectError(redirect, state, "consent_required", "The agent has not let this application act for them");
        String id = issuer.startInteraction(new Issuer.Interaction(webid, client.clientId(), redirect, codeChallenge, nonce, scope, state, session, issuer.interactionExpiry()));
        return Pages.consent(client, webid, id, uriInfo.getAbsolutePath());
    }

    /**
     * Answers the consent screen.
     *
     * @param id the identifier of the request the screen was shown for
     * @param decision <code>allow</code> or anything else
     * @return redirect to the client
     */
    @POST
    @Consumes(MediaType.APPLICATION_FORM_URLENCODED)
    public Response post(@FormParam("interaction") String id, @FormParam("decision") String decision)
    {
        Issuer issuer = getIssuer();
        if (!(securityContext.getUserPrincipal() instanceof Agent agent) || DPoPFilter.AUTH_SCHEME.equals(securityContext.getAuthenticationScheme()))
            return Pages.error("The browser is not logged in.");

        Issuer.Interaction interaction = issuer.takeInteraction(id, agent.getURI());
        if (interaction == null) return Pages.error("This sign-in request has expired. Go back to the application and sign in again.");
        if (!"allow".equals(decision)) return redirectError(interaction.redirectUri(), interaction.state(), "access_denied", "The agent did not let this application act for them");

        try
        {
            issuer.consent(interaction.webid(), interaction.clientId());
        }
        catch (IOException ex)
        {
            if (log.isErrorEnabled()) log.error("Could not store the consent of <{}> to <{}>", interaction.webid(), interaction.clientId(), ex);
            return redirectError(interaction.redirectUri(), interaction.state(), "server_error", "The consent could not be stored");
        }

        String code = issuer.issueCode(new Issuer.Grant(interaction.webid(), interaction.clientId(), interaction.redirectUri(), interaction.codeChallenge(),
            interaction.nonce(), interaction.scope(), interaction.session()));
        return redirectCode(interaction.redirectUri(), interaction.state(), code);
    }

    /**
     * Tells whether the agent's WebID names this provider as its issuer: the provider issues no token a resource server
     * would refuse.
     *
     * @param webid the agent's WebID
     * @return true if named
     */
    protected boolean namesIssuer(String webid)
    {
        try
        {
            URI webID = URI.create(webid);
            Model profile = getSystem().getWebIDModelCache().get(webID);
            if (profile == null || !DPoPFilter.isIssuer(profile.createResource(webid), getIssuer().issuerString()))
                profile = com.atomgraph.linkeddatahub.server.filter.request.auth.WebIDFilter.loadWebIDFromURI(getSystem(), getSystem().getNoCertClient(),
                    getSystem().getMediaTypes().getReadable(Model.class).toArray(MediaType[]::new), webID);
            return profile != null && DPoPFilter.isIssuer(profile.createResource(webid), getIssuer().issuerString());
        }
        catch (ProcessingException | IllegalArgumentException | com.atomgraph.linkeddatahub.server.exception.auth.webid.WebIDLoadingException ex)
        {
            if (log.isWarnEnabled()) log.warn("Could not read the WebID <{}>", webid, ex);
            return false;
        }
    }

    /**
     * Returns the login session the request is authenticated by, which the grant is to last no longer than.
     *
     * @return session name, or null for an agent authenticated by its certificate
     */
    protected String session()
    {
        if (securityContext instanceof IDTokenSecurityContext idToken) return getSystem().getSessions().session(idToken.getJWTToken());
        return null;
    }

    /**
     * Parses a scope parameter.
     *
     * @param scope space-separated scope
     * @return set of scope values
     */
    public static Set<String> scope(String scope)
    {
        if (scope == null) return Set.of();
        return new LinkedHashSet<>(Arrays.asList(scope.trim().split("\\s+")));
    }

    private Response redirectCode(URI redirect, String state, String code)
    {
        UriBuilder builder = UriBuilder.fromUri(redirect).queryParam("code", code).queryParam("iss", getIssuer().issuerString());
        if (state != null) builder.queryParam("state", state);
        return Response.seeOther(builder.build()).cacheControl(noStore()).header("Referrer-Policy", "no-referrer").build();
    }

    private Response redirectError(URI redirect, String state, String error, String description)
    {
        UriBuilder builder = UriBuilder.fromUri(redirect).queryParam("error", error).queryParam("error_description", description).queryParam("iss", getIssuer().issuerString());
        if (state != null) builder.queryParam("state", state);
        return Response.seeOther(builder.build()).cacheControl(noStore()).header("Referrer-Policy", "no-referrer").build();
    }

}
