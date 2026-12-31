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

import jakarta.json.JsonObject;
import jakarta.json.JsonString;
import jakarta.json.JsonValue;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;
import java.util.List;
import java.util.Optional;

/**
 * The endpoints of an OpenID Connect provider, read from its discovery document
 * (<a href="https://openid.net/specs/openid-connect-discovery-1_0.html">OpenID Connect Discovery 1.0</a>).
 *
 * @param issuer the issuer identifier, the only <code>iss</code> its ID tokens are accepted with
 * @param authorizationEndpoint the authorization endpoint
 * @param tokenEndpoint the token endpoint
 * @param jwksURI the JSON Web Key Set that signs its ID tokens
 * @param userInfoEndpoint the UserInfo endpoint, if the provider has one
 * @param scopesSupported the scopes the provider lists, empty if it lists none
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public record ProviderMetadata(String issuer, URI authorizationEndpoint, URI tokenEndpoint, URI jwksURI,
        Optional<URI> userInfoEndpoint, List<String> scopesSupported)
{

    /** Path of the discovery document under the issuer */
    public static final String WELL_KNOWN_PATH = ".well-known/openid-configuration";

    /**
     * Returns the URI of an issuer's discovery document: the issuer with <code>/.well-known/openid-configuration</code>
     * appended to its path (Discovery 1.0, 4).
     *
     * @param issuer issuer identifier
     * @return discovery document URI
     */
    public static URI discoveryURI(URI issuer)
    {
        return UriBuilder.fromUri(issuer).path(WELL_KNOWN_PATH).build();
    }

    /**
     * Fetches and reads an issuer's discovery document.
     *
     * @param client HTTP client
     * @param issuer issuer identifier
     * @return provider metadata
     * @throws IllegalStateException if the document cannot be fetched or is not one of this issuer
     */
    public static ProviderMetadata fetch(Client client, URI issuer)
    {
        try (Response response = client.target(discoveryURI(issuer)).request(MediaType.APPLICATION_JSON_TYPE).get())
        {
            if (response.getStatusInfo().getFamily() != Response.Status.Family.SUCCESSFUL)
                throw new IllegalStateException("OpenID Connect discovery document of issuer '%s' could not be fetched: HTTP %d".formatted(issuer, response.getStatus()));

            return parse(response.readEntity(JsonObject.class), issuer.toString());
        }
    }

    /**
     * Reads a discovery document. Its <code>issuer</code> has to be the configured one, exactly (Discovery 1.0, 4.3):
     * a document naming another issuer would have the login accept that issuer's tokens.
     *
     * @param document discovery document
     * @param expectedIssuer the configured issuer identifier
     * @return provider metadata
     * @throws IllegalStateException if the issuer differs or a required endpoint is missing or not absolute
     */
    public static ProviderMetadata parse(JsonObject document, String expectedIssuer)
    {
        String issuer = string(document, "issuer").orElseThrow(() -> new IllegalStateException("OpenID Connect discovery document has no 'issuer'"));
        if (!issuer.equals(expectedIssuer))
            throw new IllegalStateException("OpenID Connect discovery document names issuer '%s', not the configured '%s'".formatted(issuer, expectedIssuer));

        List<String> scopes = document.containsKey("scopes_supported") && document.get("scopes_supported").getValueType() == JsonValue.ValueType.ARRAY ?
            document.getJsonArray("scopes_supported").stream().
                filter(v -> v.getValueType() == JsonValue.ValueType.STRING).
                map(v -> ((JsonString)v).getString()).
                toList() :
            List.of();

        return new ProviderMetadata(issuer,
            endpoint(document, "authorization_endpoint").orElseThrow(() -> missing("authorization_endpoint")),
            endpoint(document, "token_endpoint").orElseThrow(() -> missing("token_endpoint")),
            endpoint(document, "jwks_uri").orElseThrow(() -> missing("jwks_uri")),
            endpoint(document, "userinfo_endpoint"),
            scopes);
    }

    /**
     * Returns the scope a login asks for: <code>openid email profile</code>, and <code>offline_access</code> as well when
     * the provider lists it, so that a refresh token is issued.
     *
     * @return space-separated scope
     */
    public String scope()
    {
        return scopesSupported().contains("offline_access") ? "openid email profile offline_access" : "openid email profile";
    }

    private static Optional<String> string(JsonObject document, String key)
    {
        return document.containsKey(key) && document.get(key).getValueType() == JsonValue.ValueType.STRING ?
            Optional.of(document.getString(key)) : Optional.empty();
    }

    private static Optional<URI> endpoint(JsonObject document, String key)
    {
        return string(document, key).map(value ->
        {
            URI uri = URI.create(value);
            if (!uri.isAbsolute()) throw new IllegalStateException("OpenID Connect discovery document's '%s' is not an absolute URI: '%s'".formatted(key, value));
            return uri;
        });
    }

    private static IllegalStateException missing(String key)
    {
        return new IllegalStateException("OpenID Connect discovery document has no '%s'".formatted(key));
    }

}
