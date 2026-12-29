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
import com.auth0.jwt.interfaces.DecodedJWT;
import jakarta.inject.Inject;
import jakarta.json.JsonObject;
import jakarta.servlet.ServletConfig;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import java.net.URI;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * JAX-RS resource that handles a login provider's callback: the redirect URI registered with it.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Path(LoginProvider.LOGIN_PATH + "/{provider}")
public class Login extends LoginBase
{

    private static final Logger log = LoggerFactory.getLogger(Login.class);

    /** The claims a first login reads to link and describe the agent; the UserInfo endpoint is asked when the ID token lacks one */
    public static final Set<String> USER_CLAIMS = Set.of("email", "name");

    private final LoginProvider provider;

    /**
     * Constructs endpoint.
     *
     * @param request current request
     * @param uriInfo URI information of the current request
     * @param httpHeaders HTTP headers
     * @param application current application
     * @param system system application
     * @param servletConfig servlet config
     * @param name name of the login provider
     */
    @Inject
    public Login(@Context Request request, @Context UriInfo uriInfo, @Context HttpHeaders httpHeaders,
            com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application,
            com.atomgraph.linkeddatahub.Application system, @Context ServletConfig servletConfig,
            @PathParam("provider") String name)
    {
        this(request, uriInfo, httpHeaders, application, system, servletConfig, Authorize.provider(system, name));
    }

    private Login(Request request, UriInfo uriInfo, HttpHeaders httpHeaders,
            com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application,
            com.atomgraph.linkeddatahub.Application system, ServletConfig servletConfig, LoginProvider provider)
    {
        super(request, uriInfo, httpHeaders, application, system, servletConfig, provider.getClientID(), provider.getClientSecret());
        this.provider = provider;
    }

    @Override
    public URI getTokenEndpoint()
    {
        return Authorize.metadata(getSystem(), getProvider()).getTokenEndpoint();
    }

    @Override
    protected URI getJWKSEndpoint()
    {
        return Authorize.metadata(getSystem(), getProvider()).getJWKSURI();
    }

    @Override
    protected List<String> getIssuers()
    {
        return getProvider().getIssuers();
    }

    @Override
    protected boolean isTrustEmail()
    {
        return getProvider().isTrustEmail();
    }

    /**
     * Returns the person's details: the ID token's claims and, where it lacks one of {@link #USER_CLAIMS}, the UserInfo
     * endpoint's. Google puts them into the ID token; ORCID gives them at the UserInfo endpoint.
     *
     * @param jwt the verified ID token
     * @param accessToken the access token, which the UserInfo endpoint is asked with
     * @return claim names to values
     */
    @Override
    protected Map<String, String> getUserInfo(DecodedJWT jwt, String accessToken)
    {
        Map<String, String> claims = claims(jwt);
        if (claims.keySet().containsAll(USER_CLAIMS)) return claims;

        URI userInfoEndpoint = Authorize.metadata(getSystem(), getProvider()).getUserInfoEndpoint();
        if (userInfoEndpoint == null) return claims;

        try (Response response = getSystem().getClient().target(userInfoEndpoint).
                request(MediaType.APPLICATION_JSON_TYPE).
                header(HttpHeaders.AUTHORIZATION, "Bearer " + accessToken).
                get())
        {
            if (!response.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL))
            {
                if (log.isWarnEnabled()) log.warn("The UserInfo endpoint <{}> answered {}", userInfoEndpoint, response.getStatus());
                return claims;
            }

            return merge(claims, userInfo(response.readEntity(JsonObject.class)));
        }
        catch (ProcessingException ex)
        {
            if (log.isWarnEnabled()) log.warn("The UserInfo endpoint <{}> could not be read", userInfoEndpoint, ex);
            return claims;
        }
    }

    /**
     * Returns the ID token's string and boolean claims as strings. <code>email_verified</code> is a boolean.
     *
     * @param jwt the ID token
     * @return claim names to values
     */
    public static Map<String, String> claims(DecodedJWT jwt)
    {
        return jwt.getClaims().entrySet().stream().
            filter(e -> e.getValue().asString() != null || e.getValue().asBoolean() != null).
            collect(Collectors.toMap(
                Map.Entry::getKey,
                e -> e.getValue().asString() != null ? e.getValue().asString() : e.getValue().asBoolean().toString()
            ));
    }

    /**
     * Returns a UserInfo response's string, number and boolean members as strings.
     *
     * @param json UserInfo response
     * @return claim names to values
     */
    public static Map<String, String> userInfo(JsonObject json)
    {
        Map<String, String> userInfo = new HashMap<>();
        json.forEach((key, value) ->
        {
            switch (value.getValueType())
            {
                case STRING -> userInfo.put(key, json.getString(key));
                case NUMBER, TRUE, FALSE -> userInfo.put(key, value.toString());
                default -> {} // NULL, ARRAY, OBJECT
            }
        });
        return userInfo;
    }

    /**
     * Fills the claims an ID token lacks from the UserInfo response.
     * The response is used only if it is about the token's subject (OpenID Connect Core 1.0, 5.3.2): otherwise it could
     * describe another person. A claim the token has stands. The email address and whether it was verified are taken
     * together, from the token if it has the address, from the UserInfo response otherwise, so that a verification never
     * vouches for another source's address.
     *
     * @param claims the verified ID token's claims
     * @param userInfo the UserInfo response's claims
     * @return the claims, with the missing ones filled in
     */
    public static Map<String, String> merge(Map<String, String> claims, Map<String, String> userInfo)
    {
        if (claims.get("sub") == null || !claims.get("sub").equals(userInfo.get("sub")))
        {
            if (log.isWarnEnabled()) log.warn("The UserInfo response is about subject '{}', not the ID token's '{}'; ignored", userInfo.get("sub"), claims.get("sub"));
            return claims;
        }

        Map<String, String> merged = new HashMap<>(claims);
        boolean emailFromToken = claims.containsKey("email");
        userInfo.forEach(merged::putIfAbsent);
        if (!emailFromToken)
        {
            merged.remove("email_verified");
            if (userInfo.containsKey("email_verified")) merged.put("email_verified", userInfo.get("email_verified"));
        }
        return merged;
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
