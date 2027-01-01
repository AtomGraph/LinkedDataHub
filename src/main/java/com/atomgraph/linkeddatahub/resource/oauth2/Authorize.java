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
package com.atomgraph.linkeddatahub.resource.oauth2;

import com.atomgraph.linkeddatahub.server.login.LoginProvider;
import com.atomgraph.linkeddatahub.server.login.LoginProviderMetadata;
import jakarta.inject.Inject;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.WebApplicationException;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;
import java.util.Map;

/**
 * JAX-RS resource that sends the browser to a login provider's authorization endpoint.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Path(LoginProvider.AUTHORIZE_PATH + "/{provider}")
public class Authorize extends AuthorizeBase
{

    private final LoginProvider provider;

    /**
     * Constructs resource from current request info.
     *
     * @param httpServletRequest servlet request
     * @param application application
     * @param system JAX-RS application
     * @param name name of the login provider
     */
    @Inject
    public Authorize(@Context HttpServletRequest httpServletRequest, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application,
            com.atomgraph.linkeddatahub.Application system, @PathParam("provider") String name)
    {
        this(httpServletRequest, application, system, provider(system, name));
    }

    private Authorize(HttpServletRequest httpServletRequest, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application,
            com.atomgraph.linkeddatahub.Application system, LoginProvider provider)
    {
        super(httpServletRequest, application, system, provider.getClientID());
        this.provider = provider;
    }

    /**
     * Returns the configured login provider of a name.
     *
     * @param system JAX-RS application
     * @param name provider name
     * @return provider
     * @throws NotFoundException if no provider has the name
     */
    public static LoginProvider provider(com.atomgraph.linkeddatahub.Application system, String name)
    {
        return system.getLoginProviders().get(name).orElseThrow(() -> new NotFoundException("No login provider named '" + name + "'"));
    }

    /**
     * Returns a login provider's endpoints.
     *
     * @param system JAX-RS application
     * @param provider provider
     * @return endpoints
     * @throws WebApplicationException with <code>502 Bad Gateway</code> if its discovery document cannot be read or is not usable
     */
    public static LoginProviderMetadata metadata(com.atomgraph.linkeddatahub.Application system, LoginProvider provider)
    {
        try
        {
            return system.getLoginProviders().getMetadata(provider, system.getClient());
        }
        catch (IllegalStateException ex)
        {
            throw new WebApplicationException("The endpoints of login provider '" + provider.getName() + "' cannot be read", ex, Response.Status.BAD_GATEWAY);
        }
    }

    @Override
    protected URI getAuthorizeEndpoint()
    {
        return metadata(getSystem(), getProvider()).getAuthorizationEndpoint();
    }

    @Override
    protected String getScope()
    {
        return getProvider().getScope(metadata(getSystem(), getProvider()));
    }

    @Override
    protected URI getRedirectURI()
    {
        return getProvider().getLoginURI(getSystem().getBaseURI());
    }

    @Override
    public UriBuilder getAuthorizeUriBuilder(URI endpoint, String clientID, String redirectURI, String scope, String stateValue, String nonce)
    {
        UriBuilder builder = super.getAuthorizeUriBuilder(endpoint, clientID, redirectURI, scope, stateValue, nonce);
        for (Map.Entry<String, String> parameter : getProvider().getAuthorizeParameters().entrySet())
            builder.queryParam(parameter.getKey(), parameter.getValue());
        return builder;
    }

    /**
     * Returns the login provider.
     *
     * @return provider
     */
    public LoginProvider getProvider()
    {
        return provider;
    }

}
