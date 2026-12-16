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
import com.atomgraph.linkeddatahub.server.oidc.Issuer;
import jakarta.inject.Inject;
import jakarta.json.Json;
import jakarta.json.JsonArrayBuilder;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.core.CacheControl;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.util.Collection;

/**
 * The provider's OpenID configuration, by which a client and a resource server find its endpoints and keys.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://openid.net/specs/openid-connect-discovery-1_0.html">OpenID Connect Discovery</a>
 */
public class Configuration extends ProviderResource
{

    /**
     * Constructs the endpoint.
     *
     * @param dataspace the dataspace the request is for
     * @param system the system application
     */
    @Inject
    public Configuration(Dataspace dataspace, com.atomgraph.linkeddatahub.Application system)
    {
        super(dataspace, system);
    }

    /**
     * Returns the configuration.
     *
     * @return JSON response
     */
    @GET
    public Response get()
    {
        Issuer issuer = getIssuer();
        CacheControl cacheControl = new CacheControl();
        cacheControl.setMaxAge(3600);

        String json = Json.createObjectBuilder().
            add("issuer", issuer.issuerString()).
            add("authorization_endpoint", issuer.getAuthorizationEndpoint().toString()).
            add("token_endpoint", issuer.getTokenEndpoint().toString()).
            add("jwks_uri", issuer.getJWKSEndpoint().toString()).
            add("scopes_supported", array(Issuer.SCOPES.stream().sorted().toList())).
            add("response_types_supported", array(java.util.List.of("code"))).
            add("response_modes_supported", array(java.util.List.of("query"))).
            add("grant_types_supported", array(java.util.List.of("authorization_code", "refresh_token"))).
            add("subject_types_supported", array(java.util.List.of("public"))).
            add("id_token_signing_alg_values_supported", array(java.util.List.of("ES256"))).
            add("token_endpoint_auth_methods_supported", array(java.util.List.of("none"))).
            add("code_challenge_methods_supported", array(java.util.List.of("S256"))).
            add("dpop_signing_alg_values_supported", array(Issuer.DPOP_ALGORITHMS.stream().map(Object::toString).sorted().toList())).
            add("claims_supported", array(java.util.List.of("sub", "webid", "iss", "aud", "nonce", "azp"))).
            add("prompt_values_supported", array(java.util.List.of("none", "consent", "login"))).
            add("authorization_response_iss_parameter_supported", true).
            add("solid_oidc_supported", "https://solidproject.org/TR/solid-oidc").
            build().toString();

        return Response.ok(json, MediaType.APPLICATION_JSON_TYPE).cacheControl(cacheControl).build();
    }

    private static JsonArrayBuilder array(Collection<String> values)
    {
        JsonArrayBuilder array = Json.createArrayBuilder();
        values.forEach(array::add);
        return array;
    }

}
