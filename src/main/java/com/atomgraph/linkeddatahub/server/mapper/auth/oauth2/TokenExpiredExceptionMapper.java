/**
 *  Copyright 2020 Martynas Jusevičius <martynas@atomgraph.com>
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
package com.atomgraph.linkeddatahub.server.mapper.auth.oauth2;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.dataspaces.model.EndUserDataspace;
import static com.atomgraph.linkeddatahub.resource.oauth2.AuthorizeBase.REFERER_PARAM_NAME;
import com.atomgraph.linkeddatahub.server.filter.request.auth.IDTokenFilterBase;
import com.atomgraph.linkeddatahub.server.login.LoginProvider;
import com.atomgraph.linkeddatahub.server.login.LoginTokenExpiredException;
import com.atomgraph.server.mapper.ExceptionMapperBase;
import com.auth0.jwt.exceptions.TokenExpiredException;
import java.net.URI;
import java.util.Optional;
import jakarta.inject.Inject;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.Response.ResponseBuilder;
import jakarta.ws.rs.core.Response.Status;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.ExceptionMapper;
import org.apache.jena.rdf.model.ResourceFactory;

/**
 * Token expiration exception mapper
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class TokenExpiredExceptionMapper extends ExceptionMapperBase implements ExceptionMapper<TokenExpiredException>
{

    @Context UriInfo uriInfo;
    @Inject jakarta.inject.Provider<Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace>> application;
    @Inject com.atomgraph.linkeddatahub.Application system;

    /**
     * Constructs mapper from media types.
     * 
     * @param mediaTypes registry of readable/writable media types
     */
    @Inject
    public TokenExpiredExceptionMapper(MediaTypes mediaTypes)
    {
        super(mediaTypes);
    }

    @Override
    public Response toResponse(TokenExpiredException ex)
    {
        if (!getDataspace().isPresent())
        {
            // If no application is present, just return a BAD_REQUEST response without redirect
            return getResponseBuilder(toResource(ex, Response.Status.BAD_REQUEST,
                        ResourceFactory.createResource("http://www.w3.org/2011/http-statusCodes#BadRequest")).
                    getModel()).
                build();
        }

        String path = getDataspace().get().getBaseURI().getPath();
        NewCookie expiredCookie = new NewCookie.Builder(IDTokenFilterBase.COOKIE_NAME).
            value("").
            path(path).
            maxAge(0).
            secure(true).
            build();

        ResponseBuilder builder = getResponseBuilder(toResource(ex, Response.Status.BAD_REQUEST,
                    ResourceFactory.createResource("http://www.w3.org/2011/http-statusCodes#BadRequest")).
                getModel()).
            cookie(expiredCookie);

        // signing in again, with the provider that issued the token, brings the agent back to this URL
        Optional<LoginProvider> provider = ex instanceof LoginTokenExpiredException expired ?
            system.getLoginProviders().get(expired.getProviderName()) : Optional.empty();
        if (provider.isEmpty()) return builder.build();

        URI redirectUri = UriBuilder.fromUri(provider.get().getAuthorizeURI(system.getBaseURI())).
            queryParam(REFERER_PARAM_NAME, getUriInfo().getRequestUri()). // we need to retain URL query parameters
            build();

        if (!getUriInfo().getAbsolutePath().equals(provider.get().getAuthorizeURI(system.getBaseURI()))) // prevent a perpetual redirect loop
            builder.status(Status.SEE_OTHER).
                location(redirectUri); // TO-DO: extract

        return builder.build();
    }
    
    /**
     * Returns admin application of the current dataspace.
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
     * Returns current application.
     *
     * @return optional application resource
     */
    public Optional<com.atomgraph.linkeddatahub.dataspaces.model.Dataspace> getDataspace()
    {
        return application.get();
    }
    
    @Override
    public UriInfo getUriInfo()
    {
        return uriInfo;
    }
    
}
