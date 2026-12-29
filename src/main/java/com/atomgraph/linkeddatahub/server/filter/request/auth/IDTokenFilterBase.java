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
package com.atomgraph.linkeddatahub.server.filter.request.auth;

import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.server.filter.request.AuthenticationFilter;
import com.atomgraph.linkeddatahub.server.login.LoginProvider;
import com.atomgraph.linkeddatahub.server.login.LoginProviderMetadata;
import com.atomgraph.linkeddatahub.server.login.LoginTokenExpiredException;
import com.atomgraph.linkeddatahub.server.security.IDTokenSecurityContext;
import com.atomgraph.linkeddatahub.vocabulary.FOAF;
import com.atomgraph.linkeddatahub.vocabulary.LACL;
import com.atomgraph.linkeddatahub.vocabulary.SIOC;
import com.auth0.jwt.JWT;
import com.auth0.jwt.exceptions.JWTDecodeException;
import com.auth0.jwt.interfaces.DecodedJWT;
import java.io.IOException;
import java.net.URI;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Date;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.TimeUnit;
import jakarta.annotation.PostConstruct;
import jakarta.annotation.Priority;
import jakarta.json.JsonObject;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.ws.rs.InternalServerErrorException;
import jakarta.ws.rs.NotAuthorizedException;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.WebApplicationException;
import jakarta.ws.rs.client.Entity;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Cookie;
import jakarta.ws.rs.core.Form;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.SecurityContext;
import org.apache.jena.query.ParameterizedSparqlString;
import org.apache.jena.query.QuerySolutionMap;
import org.apache.jena.rdf.model.Literal;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.vocabulary.RDF;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Abstract base class for OAuth 2.0 / OpenID Connect ID token authentication filters.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@PreMatching
@Priority(Priorities.USER + 10) // has to execute after WebIDFilter
public abstract class IDTokenFilterBase extends AuthenticationFilter
{
    private static final Logger log = LoggerFactory.getLogger(IDTokenFilterBase.class);

    /** ID of the JWT authentication scheme */
    public static final String AUTH_SCHEME = "JWT";
    /** Name of the cookie that stores the ID token */
    public static final String COOKIE_NAME = "LinkedDataHub.id_token";

    @Context HttpServletRequest httpServletRequest;

    private ParameterizedSparqlString userAccountQuery;

    /**
     * Post-construct initialization of resources.
     */
    @PostConstruct
    public void init()
    {
        userAccountQuery = new ParameterizedSparqlString(getSystem().getUserAccountQuery().toString());
    }

    /**
     * Returns the login provider whose ID tokens carry an issuer.
     *
     * @param issuer the token's <code>iss</code> claim
     * @return provider, or empty if no configured provider issues such tokens
     */
    protected abstract Optional<LoginProvider> getProvider(String issuer);

    /**
     * Returns the endpoints of a login provider.
     *
     * @param provider provider
     * @return endpoints
     * @throws IllegalStateException if they cannot be read
     */
    protected LoginProviderMetadata getMetadata(LoginProvider provider)
    {
        if (provider.getMetadata() != null) return provider.getMetadata();

        return getSystem().getLoginProviders().getMetadata(provider, getSystem().getClient());
    }

    /**
     * Verifies the validity of the specified JWT ID token using JWKS-based signature verification.
     *
     * @param idToken ID token
     * @param provider the provider that issued it
     * @return true if valid
     * @see com.atomgraph.linkeddatahub.server.util.JWTVerifier#verify
     */
    protected boolean verify(DecodedJWT idToken, LoginProvider provider)
    {
        return com.atomgraph.linkeddatahub.server.util.JWTVerifier.verify(
            idToken,
            getMetadata(provider).getJWKSURI(),
            provider.getIssuers(),
            provider.getClientID(),
            getSystem().getClient(),
            getSystem().getJWKSCache()
        );
    }

    /**
     * Verifies the algorithm, signature, issuer and audience of the specified JWT ID token, but not its expiry.
     * An expired token that passes may be refreshed.
     *
     * @param idToken ID token
     * @param provider the provider that issued it
     * @return true if the signature verifies
     * @see com.atomgraph.linkeddatahub.server.util.JWTVerifier#verifySignature
     */
    protected boolean verifySignature(DecodedJWT idToken, LoginProvider provider)
    {
        return com.atomgraph.linkeddatahub.server.util.JWTVerifier.verifySignature(
            idToken,
            getMetadata(provider).getJWKSURI(),
            provider.getIssuers(),
            provider.getClientID(),
            getSystem().getClient(),
            getSystem().getJWKSCache()
        );
    }

    /**
     * Tells whether a request is for a provider's login or authorization endpoint, which no ID token is checked on: a
     * stale one would send the browser round in a loop.
     *
     * @param absolutePath the request's absolute path
     * @return true if it is one of them
     */
    protected boolean isLoginEndpoint(URI absolutePath)
    {
        return getSystem().getLoginProviders().list().stream().
            anyMatch(provider -> absolutePath.equals(provider.getLoginURI(getContextURI())) || absolutePath.equals(provider.getAuthorizeURI(getContextURI())));
    }

    @Override
    public String getScheme()
    {
        return AUTH_SCHEME;
    }

    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        if (request.getSecurityContext().getUserPrincipal() != null) return; // skip filter if agent already authorized
        if (!getDataspace().isPresent()) return; // skip if no application matched
        if (!getDataspace().get().canAs(EndUserDataspace.class) && !getDataspace().get().canAs(AdminDataspace.class)) return; // skip "primitive" apps

        // do not verify token for auth endpoints as that will lead to redirect loops
        if (isLoginEndpoint(request.getUriInfo().getAbsolutePath())) return;

        super.filter(request);
    }

    @Override
    public SecurityContext authenticate(ContainerRequestContext request)
    {
        String jwtString = getJWTToken(request);
        if (jwtString == null) return null;

        DecodedJWT jwt;
        try
        {
            jwt = JWT.decode(jwtString);
        }
        catch (JWTDecodeException ex)
        {
            if (log.isDebugEnabled()) log.debug("ID token cookie is not a JWT: {}", ex.getMessage());
            return null;
        }

        // the token is checked against the provider its issuer names, and claims are read only from a token whose signature
        // verifies; a token of an issuer no provider is configured with is no credential
        Optional<LoginProvider> providerOpt = getProvider(jwt.getIssuer());
        if (providerOpt.isEmpty())
        {
            if (log.isDebugEnabled()) log.debug("ID token issuer '{}' is not a configured login provider's", jwt.getIssuer());
            return null;
        }
        LoginProvider provider = providerOpt.get();
        try
        {
            if (!verifySignature(jwt, provider)) return null;
        }
        catch (IllegalStateException ex)
        {
            if (log.isWarnEnabled()) log.warn("The keys of login provider '{}' cannot be read, the ID token is not checked: {}", provider.getName(), ex.getMessage());
            return null;
        }
        if (jwt.getExpiresAt() == null) return null; // an ID token always carries exp (OpenID Connect Core 1.0, 2)
        // a token authenticates only while the login it came from is in force: not logged out of, and not older than the
        // limit. Otherwise it is no credential, whoever presents it and whether or not the provider would refresh it
        if (!getSystem().getSessions().isLive(jwtString)) return null;

        if (jwt.getExpiresAt().before(new Date()))
        {
            String refreshToken = getSystem().getRefreshToken(jwt.getIssuer(), jwt.getSubject());
            if (refreshToken != null)
            {
                if (log.isDebugEnabled()) log.debug("ID token for subject '{}' has expired at {}, refreshing it", jwt.getSubject(), jwt.getExpiresAt());
                DecodedJWT refreshed = refreshIDToken(provider, refreshToken);
                if (refreshed == null) throw new LoginTokenExpiredException(provider.getName(), jwt);
                // a refreshed ID token is about the same person, from the same issuer (OpenID Connect Core 1.0, 12.2)
                if (!jwt.getIssuer().equals(refreshed.getIssuer()) || !jwt.getSubject().equals(refreshed.getSubject()))
                {
                    if (log.isErrorEnabled()) log.error("The refreshed ID token of subject '{}' names issuer '{}' and subject '{}'", jwt.getSubject(), refreshed.getIssuer(), refreshed.getSubject());
                    return null;
                }
                jwt = refreshed;
                // the refreshed token is its session's too: it is sent on with the requests the platform makes for the agent
                getSystem().getSessions().alias(jwtString, jwt.getToken());
            }
            else
            {
                if (log.isDebugEnabled()) log.debug("ID token for subject '{}' has expired at {}, refresh token not found", jwt.getSubject(), jwt.getExpiresAt());
                throw new LoginTokenExpiredException(provider.getName(), jwt);
            }
        }
        if (!verify(jwt, provider)) return null; // full verification, expiry included, of the token in use

        List<String> cacheKey = cacheKey(getAdminDataspace().getBaseURI(), jwt);
        final Model agentModel;
        Literal userId = ResourceFactory.createStringLiteral(jwt.getSubject());
        // single get(): with containsKey()-then-get() the entry can expire between the calls and get() returns null
        Model cachedModel = getSystem().getOIDCModelCache().get(cacheKey);
        if (cachedModel != null) agentModel = cachedModel;
        else
        {
            QuerySolutionMap qsm = new QuerySolutionMap();
            qsm.add(SIOC.ID.getLocalName(), userId);
            qsm.add(LACL.issuer.getLocalName(), ResourceFactory.createStringLiteral(jwt.getIssuer()));

            // an account this dataspace made before accounts moved to the root admin dataspace stands; otherwise the root's,
            // which every dataspace of the instance shares. No other dataspace's accounts are read
            Model localModel = loadModel(getUserAccountQuery(), qsm, getAgentService());
            if (getResourceByPropertyValue(localModel, SIOC.ID, userId) != null || getAgentService().equals(getRootAgentService())) agentModel = localModel;
            else agentModel = loadModel(getUserAccountQuery(), qsm, getRootAgentService());
        }

        Resource account = getResourceByPropertyValue(agentModel, SIOC.ID, userId);
        if (account == null) return null; // UserAccount not found

        // we add token value to the UserAccount. This will allow SecurityContext to carry the token as well as DataManager to delegate it.
        Resource agent = account.getRequiredProperty(SIOC.ACCOUNT_OF).getResource();
        if (agent == null) throw new IllegalStateException("UserAccount is not attached to an agent (sioc:account_of property is missing)");

        // calculate ID token expiration in seconds and use it in the cache
        long expiration = ChronoUnit.SECONDS.between(Instant.now(), jwt.getExpiresAt().toInstant());
        getSystem().getOIDCModelCache().put(cacheKey, agentModel, expiration, TimeUnit.SECONDS);

        // imitate type inference, otherwise we'll get Jena's polymorphism exception
        return new IDTokenSecurityContext(getScheme(), agent.addProperty(RDF.type, FOAF.Agent).as(Agent.class), jwt.getToken()); // the refreshed token if there was a refresh
    }

    /**
     * Retrieves JWT token from the request context.
     *
     * @param request request context
     * @return token content
     */
    protected String getJWTToken(ContainerRequestContext request)
    {
        if (request == null) throw new IllegalArgumentException("ContainerRequest cannot be null");

        Cookie jwtCookie = request.getCookies().get(COOKIE_NAME);
        if (jwtCookie != null) return jwtCookie.getValue();

        return null;
    }

    @Override
    public void login(Dataspace app, ContainerRequestContext request)
    {
        // the first provider's sign-in: the page offers them all
        Optional<LoginProvider> provider = getSystem().getLoginProviders().list().stream().findFirst();
        if (provider.isEmpty()) return;

        Response response = Response.seeOther(provider.get().getAuthorizeURI(getContextURI())).build();
        throw new WebApplicationException(response);
    }

    @Override
    public void logout(Dataspace app, ContainerRequestContext request)
    {
        Cookie cookie = request.getCookies().get(COOKIE_NAME);
        if (cookie != null)
        {
            // Chrome does not seem to store permanent cookies (with Expires) from Domain=localhost
            // https://stackoverflow.com/questions/7346919/chrome-localhost-cookie-not-being-set
            NewCookie deleteCookie = new NewCookie.Builder(cookie.getName()).
                value(null).
                path(app.getBase().getURI()).
                expiry(new Date(0)).
                secure(true).
                httpOnly(true).
                build();

            Response response = Response.seeOther(request.getUriInfo().getAbsolutePath()).
                cookie(deleteCookie).
                build();
            throw new NotAuthorizedException(response);
        }
    }

    /**
     * Gets new ID token using a refresh token.
     *
     * @param provider the provider that issued the token
     * @param refreshToken refresh token
     * @return ID token, or null if the provider answered without one
     */
    public DecodedJWT refreshIDToken(LoginProvider provider, String refreshToken)
    {
        Form form = new Form().
            param("grant_type", "refresh_token").
            param("client_id", provider.getClientID()).
            param("client_secret", provider.getClientSecret()).
            param("refresh_token", refreshToken);

        try (Response cr = getSystem().getClient().target(getMetadata(provider).getTokenEndpoint()).
                request().post(Entity.form(form)))
        {
            JsonObject response = cr.readEntity(JsonObject.class);
            if (response.containsKey("error"))
            {
                if (log.isErrorEnabled()) log.error("OAuth error: '{}'", response.getString("error"));
                throw new InternalServerErrorException(response.getString("error"));
            }

            if (!response.containsKey("id_token")) return null; // a refresh need not give a new ID token

            return JWT.decode(response.getString("id_token"));
        }
    }

    /**
     * Returns the token cache key of an ID token on a dataspace.
     * The account model comes from the dataspace's admin dataset, so the entry is that dataspace's: keyed by the issuer
     * and subject alone, a token used on one dataspace authenticated on every other until it expired.
     *
     * @param adminBase base URI of the dataspace's admin application
     * @param jwt the ID token
     * @return the admin base, the issuer and the subject
     */
    public static List<String> cacheKey(URI adminBase, DecodedJWT jwt)
    {
        return List.of(adminBase.toString(), jwt.getIssuer(), jwt.getSubject());
    }

    /**
     * Returns the admin application of the current dataspace.
     *
     * @return admin application resource
     */
    public AdminDataspace getAdminDataspace()
    {
        if (getDataspace().get().canAs(EndUserDataspace.class))
            return getDataspace().get().as(EndUserDataspace.class).getAdminDataspace();
        else
            return getDataspace().get().as(AdminDataspace.class);
    }

    /**
     * Returns the SPARQL service of the root admin dataspace, which holds the accounts of every dataspace of the instance.
     *
     * @return service resource
     * @see com.atomgraph.linkeddatahub.Application#getRootAdminDataspace()
     */
    protected com.atomgraph.linkeddatahub.model.Service getRootAgentService()
    {
        return getSystem().getRootAdminDataspace().getService();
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
     * Returns the base URI of this LinkedDataHub instance.
     * It equals to the base URI of the root dataspace.
     *
     * @return root context URI
     */
    public URI getContextURI()
    {
        return getSystem().getBaseURI();
    }

    /**
     * Returns the user account lookup query.
     *
     * @return SPARQL string
     */
    public ParameterizedSparqlString getUserAccountQuery()
    {
        return userAccountQuery.copy();
    }

}
