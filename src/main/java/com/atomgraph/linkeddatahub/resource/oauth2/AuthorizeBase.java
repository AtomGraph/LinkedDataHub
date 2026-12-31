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
package com.atomgraph.linkeddatahub.resource.oauth2;

import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import java.math.BigInteger;
import java.net.URI;
import java.net.URISyntaxException;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Abstract base class for OAuth 2.0 authorization endpoints.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public abstract class AuthorizeBase
{
    private static final Logger log = LoggerFactory.getLogger(AuthorizeBase.class);

    /** JWT cookie name */
    public static final String COOKIE_NAME = "LinkedDataHub.state";
    /** Cookie that holds the nonce the ID token of this login must carry */
    public static final String NONCE_COOKIE_NAME = "LinkedDataHub.nonce";
    /** URL parameter name */
    public static final String REFERER_PARAM_NAME = "referer";

    private final HttpServletRequest httpServletRequest;
    private final Dataspace application;
    private final com.atomgraph.linkeddatahub.Application system;
    private final String clientID;

    /**
     * Constructs resource from current request info.
     *
     * @param httpServletRequest servlet request
     * @param application application
     * @param system JAX-RS application
     * @param clientID OAuth client ID
     */
    public AuthorizeBase(HttpServletRequest httpServletRequest, Dataspace application, com.atomgraph.linkeddatahub.Application system, String clientID)
    {
        if (!application.canAs(EndUserDataspace.class))
            throw new IllegalStateException("The " + getClass() + " endpoint is only available on end-user applications");

        this.httpServletRequest = httpServletRequest;
        this.application = application;
        this.system = system;
        this.clientID = clientID;
        if (log.isDebugEnabled()) log.debug("Constructing {}", getClass());
    }

    /**
     * Implements the HTTP <code>GET</code> method.
     *
     * @param originUri URI to redirect back to
     * @return response object
     */
    @GET
    public Response get(@QueryParam(REFERER_PARAM_NAME) String originUri)
    {
        URI redirectUri = getRedirectURI();

        // the referer must be on one of this instance's dataspaces
        URI referer = checkReferer(getSystem(), getEndUserDataspace().getBaseURI(), originUri);

        String state = new BigInteger(130, new SecureRandom()).toString(32);
        String stateValue = Base64.getEncoder().encodeToString((state + ";" + referer).getBytes(StandardCharsets.UTF_8));
        // path "/" makes the cookie visible to all dataspaces; SameSite=Lax lets the provider's redirect back carry it
        NewCookie stateCookie = new NewCookie.Builder(COOKIE_NAME).
            value(stateValue).
            path("/").
            secure(true).
            httpOnly(true).
            sameSite(NewCookie.SameSite.LAX).
            build();

        // the provider puts the nonce into the ID token it issues for this request; the callback accepts only a token that
        // carries the nonce this browser was given, so a token issued for another login cannot be passed to it
        String nonce = new BigInteger(130, new SecureRandom()).toString(32);
        NewCookie nonceCookie = new NewCookie.Builder(NONCE_COOKIE_NAME).
            value(nonce).
            path("/").
            secure(true).
            httpOnly(true).
            sameSite(NewCookie.SameSite.LAX).
            build();

        UriBuilder authUriBuilder = getAuthorizeUriBuilder(getAuthorizeEndpoint(), getClientID(), redirectUri.toString(), getScope(), stateValue, nonce);

        return Response.seeOther(authUriBuilder.build()).
            cookie(stateCookie, nonceCookie).
            build();
    }

    /**
     * Returns the URI to redirect to after login: the referer resolved against the base, without its fragment, if it is
     * an HTTP(S) URI on the origin of one of this instance's dataspaces; otherwise the base.
     *
     * @param system JAX-RS application, which knows the registered dataspaces
     * @param base base URI of the current dataspace, and the fallback
     * @param referer referer as given by the client, may be null
     * @return referer URI, or the base
     */
    public static URI checkReferer(com.atomgraph.linkeddatahub.Application system, URI base, String referer)
    {
        if (referer == null || referer.isBlank()) return base;

        try
        {
            URI uri = base.resolve(new URI(referer));
            if (!"https".equalsIgnoreCase(uri.getScheme()) && !"http".equalsIgnoreCase(uri.getScheme())) return base;
            if (uri.getHost() == null || uri.getRawUserInfo() != null) return base;
            if (system.matchApp(uri) == null)
            {
                if (log.isWarnEnabled()) log.warn("OAuth referer <{}> is not a registered dataspace, using <{}>", uri, base);
                return base;
            }

            String uriString = uri.toString();
            int hash = uriString.indexOf('#');
            return hash < 0 ? uri : URI.create(uriString.substring(0, hash));
        }
        catch (URISyntaxException | IllegalArgumentException ex)
        {
            return base;
        }
    }

    /**
     * Returns the OAuth authorization endpoint URI.
     *
     * @return authorization endpoint URI
     */
    protected abstract URI getAuthorizeEndpoint();

    /**
     * Returns the OAuth scope string.
     *
     * @return scope string
     */
    protected abstract String getScope();

    /**
     * Returns the Login class for building the redirect URI.
     *
     * @return Login class
     */
    protected abstract Class<?> getLoginClass();

    /**
     * Returns the redirect URI: the login endpoint, which must be on the domain, not sub-domains (i.e. on the root dataspace).
     *
     * @return redirect URI
     */
    protected URI getRedirectURI()
    {
        return UriBuilder.fromUri(getSystem().getBaseURI()).
            path(getLoginClass()).
            build();
    }

    /**
     * Builds a URI for the OAuth 2.0 / OpenID Connect authorization request.
     * Constructs the authorization endpoint URL with standard OAuth parameters.
     *
     * @param endpoint OAuth authorization endpoint URI
     * @param clientID OAuth client ID
     * @param redirectURI redirect URI for the authorization response
     * @param scope OAuth scope string
     * @param stateValue state parameter for CSRF protection
     * @param nonce nonce the ID token must carry, which the callback checks against the nonce cookie
     * @return URI builder with authorization request parameters
     */
    public UriBuilder getAuthorizeUriBuilder(URI endpoint, String clientID, String redirectURI, String scope, String stateValue, String nonce)
    {
        return UriBuilder.fromUri(endpoint).
            queryParam("response_type", "code").
            queryParam("client_id", clientID).
            queryParam("redirect_uri", redirectURI).
            queryParam("scope", scope).
            queryParam("state", stateValue).
            queryParam("nonce", nonce);
    }

    /**
     * Returns the end-user application of the current dataspace.
     *
     * @return application resource
     */
    public EndUserDataspace getEndUserDataspace()
    {
        if (getDataspace().canAs(EndUserDataspace.class))
            return getDataspace().as(EndUserDataspace.class);
        else
            return getDataspace().as(AdminDataspace.class).getEndUserDataspace();
    }

    /**
     * Returns servlet request.
     *
     * @return servlet request
     */
    public HttpServletRequest getHttpServletRequest()
    {
        return httpServletRequest;
    }

    /**
     * Returns matched application.
     *
     * @return application resource
     */
    public Dataspace getDataspace()
    {
        return application;
    }

    /**
     * Returns system application.
     *
     * @return JAX-RS application
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }

    /**
     * Returns OAuth client ID.
     *
     * @return client ID
     */
    protected String getClientID()
    {
        return clientID;
    }

}
