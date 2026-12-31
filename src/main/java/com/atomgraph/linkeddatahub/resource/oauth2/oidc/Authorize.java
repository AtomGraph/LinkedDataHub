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
package com.atomgraph.linkeddatahub.resource.oauth2.oidc;

import com.atomgraph.linkeddatahub.resource.oauth2.AuthorizeBase;
import jakarta.inject.Inject;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;

/**
 * JAX-RS resource that sends a login to one of the OpenID Connect providers configured by their issuers.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see Provider
 */
@Path("oauth2/authorize/{provider}")
public class Authorize extends AuthorizeBase
{

    private final Provider provider;

    /**
     * Constructs resource from current request info.
     *
     * @param httpServletRequest servlet request
     * @param application application
     * @param system JAX-RS application
     * @param name the provider's name
     */
    @Inject
    public Authorize(@Context HttpServletRequest httpServletRequest, com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application, com.atomgraph.linkeddatahub.Application system,
            @PathParam("provider") String name)
    {
        super(httpServletRequest, application, system, getProvider(system, name).getClientID());
        this.provider = getProvider(system, name);
    }

    /**
     * Returns a configured provider by name.
     *
     * @param system system application
     * @param name provider name
     * @return provider
     * @throws NotFoundException if no provider has that name
     */
    public static Provider getProvider(com.atomgraph.linkeddatahub.Application system, String name)
    {
        Provider provider = system.getOIDCProviders().get(name);
        if (provider == null) throw new NotFoundException("No OpenID Connect provider named '" + name + "'");
        return provider;
    }

    @Override
    protected URI getAuthorizeEndpoint()
    {
        return getProvider().getMetadata(getSystem().getClient()).authorizationEndpoint();
    }

    @Override
    protected String getScope()
    {
        return getProvider().getScope(getProvider().getMetadata(getSystem().getClient()));
    }

    @Override
    protected Class<?> getLoginClass()
    {
        return Login.class;
    }

    /**
     * Returns the provider's login endpoint on the root dataspace.
     *
     * @return redirect URI
     */
    @Override
    protected URI getRedirectURI()
    {
        return UriBuilder.fromUri(getSystem().getBaseURI()).
            path(getLoginClass()).
            build(getProvider().getName());
    }

    /**
     * Returns the provider this login goes to.
     *
     * @return provider
     */
    public Provider getProvider()
    {
        return provider;
    }

}
