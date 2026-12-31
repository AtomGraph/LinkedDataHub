/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.server.filter.request.auth.oidc;

import com.atomgraph.linkeddatahub.resource.oauth2.oidc.Authorize;
import com.atomgraph.linkeddatahub.resource.oauth2.oidc.Login;
import com.atomgraph.linkeddatahub.resource.oauth2.oidc.Provider;
import com.atomgraph.linkeddatahub.server.filter.request.auth.IDTokenFilterBase;
import com.auth0.jwt.JWT;
import com.auth0.jwt.exceptions.JWTDecodeException;
import jakarta.annotation.Priority;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.ServiceUnavailableException;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.PreMatching;
import jakarta.ws.rs.core.SecurityContext;
import jakarta.ws.rs.core.UriBuilder;
import java.io.IOException;
import java.net.URI;
import java.util.List;
import java.util.Optional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Authentication filter that matches the ID tokens of the OpenID Connect providers configured by their issuers against the
 * user accounts. One filter serves every such provider: a token is checked with the provider whose issuer it names, which
 * this filter holds for the request it is authenticating.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see Provider
 */
@PreMatching
@Priority(Priorities.USER + 20) // has to execute after WebIDFilter
public class IDTokenFilter extends IDTokenFilterBase
{

    private static final Logger log = LoggerFactory.getLogger(IDTokenFilter.class);

    /** The provider of the token being authenticated on this thread: a filter runs on the request's thread, start to end */
    private final ThreadLocal<Provider> provider = new ThreadLocal<>();

    @Override
    protected void initClientCredentials()
    {
        // per provider: see getClientID() and getClientSecret()
    }

    /**
     * Skips the login and authorize endpoints of every provider, as the base class does its own provider's.
     *
     * @param request request context
     * @throws IOException never
     */
    @Override
    public void filter(ContainerRequestContext request) throws IOException
    {
        URI path = request.getUriInfo().getAbsolutePath();
        for (Provider candidate : getSystem().getOIDCProviders().values())
            if (path.equals(getLoginURL(candidate)) || path.equals(getAuthorizeURL(candidate))) return;

        super.filter(request);
    }

    /**
     * Authenticates a token with the provider whose issuer it names. The token of no such provider, or of one whose
     * discovery document cannot be read, leaves the request unauthenticated by this filter rather than failing it.
     *
     * @param request request context
     * @return security context, or null
     */
    @Override
    public SecurityContext authenticate(ContainerRequestContext request)
    {
        String token = getJWTToken(request);
        if (token == null) return null;

        final Optional<Provider> tokenProvider;
        try
        {
            String issuer = JWT.decode(token).getIssuer();
            tokenProvider = getSystem().getOIDCProviders().values().stream().
                filter(p -> p.getIssuer().toString().equals(issuer)).
                findFirst();
        }
        catch (JWTDecodeException ex)
        {
            return null;
        }
        if (tokenProvider.isEmpty()) return null;

        provider.set(tokenProvider.get());
        try
        {
            return super.authenticate(request);
        }
        catch (ServiceUnavailableException ex)
        {
            if (log.isWarnEnabled()) log.warn("{} is unavailable, its token is not authenticated: {}", tokenProvider.get(), ex.getMessage());
            return null;
        }
        finally
        {
            provider.remove();
        }
    }

    /**
     * Returns the provider of the token being authenticated.
     *
     * @return provider
     * @throws IllegalStateException outside of {@link #authenticate(ContainerRequestContext)}
     */
    protected Provider getProvider()
    {
        Provider current = provider.get();
        if (current == null) throw new IllegalStateException("No OpenID Connect provider outside of authenticate()");
        return current;
    }

    @Override
    protected String getClientID()
    {
        return getProvider().getClientID();
    }

    @Override
    protected String getClientSecret()
    {
        return getProvider().getClientSecret();
    }

    @Override
    protected List<String> getIssuers()
    {
        return List.of(getProvider().getMetadata(getSystem().getClient()).issuer());
    }

    @Override
    protected URI getJWKSEndpoint()
    {
        return getProvider().getMetadata(getSystem().getClient()).jwksURI();
    }

    @Override
    protected URI getTokenEndpoint()
    {
        return getProvider().getMetadata(getSystem().getClient()).tokenEndpoint();
    }

    /**
     * Returns null: the login endpoints are skipped by {@link #filter(ContainerRequestContext)}, for every provider.
     *
     * @return null
     */
    @Override
    protected URI getLoginURL()
    {
        return null;
    }

    /**
     * Returns the authorize endpoint of the first provider, where {@link #login} sends an agent.
     *
     * @return endpoint URI, or null if no provider is configured
     */
    @Override
    protected URI getAuthorizeURL()
    {
        return getSystem().getOIDCProviders().values().stream().findFirst().map(this::getAuthorizeURL).orElse(null);
    }

    /**
     * Returns a provider's login endpoint.
     *
     * @param provider provider
     * @return endpoint URI
     */
    protected URI getLoginURL(Provider provider)
    {
        return UriBuilder.fromUri(getContextURI()).path(Login.class).build(provider.getName());
    }

    /**
     * Returns a provider's authorize endpoint.
     *
     * @param provider provider
     * @return endpoint URI
     */
    protected URI getAuthorizeURL(Provider provider)
    {
        return UriBuilder.fromUri(getContextURI()).path(Authorize.class).build(provider.getName());
    }

}
