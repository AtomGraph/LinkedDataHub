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

import com.atomgraph.linkeddatahub.resource.oauth2.LoginBase;
import com.auth0.jwt.interfaces.DecodedJWT;
import jakarta.inject.Inject;
import jakarta.json.JsonObject;
import jakarta.servlet.ServletConfig;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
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
import java.util.Optional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * JAX-RS resource that handles the login of one of the OpenID Connect providers configured by their issuers: any whose
 * issuer publishes a discovery document, such as Microsoft Entra ID, Okta or Keycloak.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Path("oauth2/login/{provider}")
public class Login extends LoginBase
{

    private static final Logger log = LoggerFactory.getLogger(Login.class);

    private final Provider provider;

    /**
     * Constructs endpoint.
     *
     * @param request current request
     * @param uriInfo URI information of the current request
     * @param httpHeaders HTTP headers
     * @param application current application
     * @param system system application
     * @param servletConfig servlet config
     * @param name the provider's name
     */
    @Inject
    public Login(@Context Request request, @Context UriInfo uriInfo, @Context HttpHeaders httpHeaders,
            com.atomgraph.linkeddatahub.dataspaces.model.Dataspace application,
            com.atomgraph.linkeddatahub.Application system, @Context ServletConfig servletConfig,
            @PathParam("provider") String name)
    {
        super(request, uriInfo, httpHeaders, application, system, servletConfig,
            Authorize.getProvider(system, name).getClientID(), Authorize.getProvider(system, name).getClientSecret());
        this.provider = Authorize.getProvider(system, name);
    }

    @Override
    public URI getTokenEndpoint()
    {
        return getMetadata().tokenEndpoint();
    }

    @Override
    protected URI getJWKSEndpoint()
    {
        return getMetadata().jwksURI();
    }

    /**
     * Returns the configured issuer, the only one whose tokens are accepted.
     *
     * @return list with the issuer
     */
    @Override
    protected List<String> getIssuers()
    {
        return List.of(getMetadata().issuer());
    }

    /**
     * Returns the ID token's claims, completed by the UserInfo endpoint's where the provider has one.
     * The ID token's own claims win: they are signed. The UserInfo response counts only when its <code>sub</code> is the
     * token's (OpenID Connect Core 1.0, 5.3.2).
     *
     * @param jwt the decoded and verified ID token
     * @param accessToken the access token, which authorizes the UserInfo request
     * @return claim names to values
     */
    @Override
    protected Map<String, String> getUserInfo(DecodedJWT jwt, String accessToken)
    {
        Map<String, String> claims = new HashMap<>(com.atomgraph.linkeddatahub.resource.oauth2.google.Login.claims(jwt));
        getMetadata().userInfoEndpoint().ifPresent(endpoint ->
        {
            try (Response response = getSystem().getClient().target(endpoint).
                    request(MediaType.APPLICATION_JSON_TYPE).
                    header(HttpHeaders.AUTHORIZATION, "Bearer " + accessToken).
                    get())
            {
                if (response.getStatusInfo().getFamily() != Response.Status.Family.SUCCESSFUL)
                {
                    if (log.isWarnEnabled()) log.warn("UserInfo endpoint '{}' answered HTTP {}; the ID token's claims are used alone", endpoint, response.getStatus());
                    return;
                }
                if (!response.getMediaType().isCompatible(MediaType.APPLICATION_JSON_TYPE))
                {
                    // a signed or encrypted UserInfo response (application/jwt) is not read
                    if (log.isWarnEnabled()) log.warn("UserInfo endpoint '{}' answered {}; the ID token's claims are used alone", endpoint, response.getMediaType());
                    return;
                }
                userInfo(response.readEntity(JsonObject.class), jwt.getSubject()).forEach(claims::putIfAbsent);
            }
        });
        return claims;
    }

    /**
     * Returns the string, number and boolean members of a UserInfo response as strings, or nothing if its
     * <code>sub</code> is not the ID token's.
     *
     * @param json UserInfo response
     * @param subject the ID token's subject
     * @return claim names to values
     */
    public static Map<String, String> userInfo(JsonObject json, String subject)
    {
        Map<String, String> userInfo = new HashMap<>();
        if (!json.containsKey("sub") || json.get("sub").getValueType() != jakarta.json.JsonValue.ValueType.STRING ||
                !json.getString("sub").equals(subject))
        {
            if (log.isWarnEnabled()) log.warn("UserInfo response is not of the ID token's subject; it is not used");
            return userInfo;
        }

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
     * Returns the address a first login gives its agent: the verified one, or the one given where the provider is trusted with
     * its addresses.
     *
     * @param userInfo claims of the agent
     * @return address, if there is one to take
     */
    @Override
    protected Optional<String> getEmail(Map<String, String> userInfo)
    {
        return getProvider().getEmail(userInfo);
    }

    /**
     * Returns the provider's endpoints.
     *
     * @return provider metadata
     */
    public ProviderMetadata getMetadata()
    {
        return getProvider().getMetadata(getSystem().getClient());
    }

    /**
     * Returns the provider this login is of.
     *
     * @return provider
     */
    public Provider getProvider()
    {
        return provider;
    }

}
