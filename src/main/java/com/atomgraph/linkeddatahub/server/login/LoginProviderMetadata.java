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
package com.atomgraph.linkeddatahub.server.login;

import com.atomgraph.linkeddatahub.server.util.JWTVerifier;
import jakarta.json.JsonArray;
import jakarta.json.JsonObject;
import jakarta.json.JsonString;
import jakarta.json.JsonValue;
import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;
import java.util.Objects;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * The endpoints of a login provider: where the browser is sent to sign in, where the code is exchanged for tokens, where
 * the provider's signing keys are published and, optionally, where the person's details are read.
 * They come from the issuer's OpenID Connect discovery document, or are fixed for the providers whose endpoints are known.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://openid.net/specs/openid-connect-discovery-1_0.html">OpenID Connect Discovery 1.0</a>
 */
public final class LoginProviderMetadata
{

    /** Path of the discovery document, relative to the issuer */
    public static final String DISCOVERY_PATH = ".well-known/openid-configuration";

    /** The scope that asks for a refresh token (OpenID Connect Core 1.0, 11) */
    public static final String OFFLINE_ACCESS = "offline_access";

    private final URI authorizationEndpoint, tokenEndpoint, userInfoEndpoint, jwksURI;
    private final Set<String> scopesSupported;

    /**
     * Constructs the metadata of a provider that lists no scopes.
     *
     * @param authorizationEndpoint authorization endpoint
     * @param tokenEndpoint token endpoint
     * @param userInfoEndpoint UserInfo endpoint, or null if the provider has none
     * @param jwksURI URI of the provider's JSON Web Key Set
     */
    public LoginProviderMetadata(URI authorizationEndpoint, URI tokenEndpoint, URI userInfoEndpoint, URI jwksURI)
    {
        this(authorizationEndpoint, tokenEndpoint, userInfoEndpoint, jwksURI, Set.of());
    }

    /**
     * Constructs the metadata.
     *
     * @param authorizationEndpoint authorization endpoint
     * @param tokenEndpoint token endpoint
     * @param userInfoEndpoint UserInfo endpoint, or null if the provider has none
     * @param jwksURI URI of the provider's JSON Web Key Set
     * @param scopesSupported the scopes the provider lists (<code>scopes_supported</code>)
     */
    public LoginProviderMetadata(URI authorizationEndpoint, URI tokenEndpoint, URI userInfoEndpoint, URI jwksURI, Set<String> scopesSupported)
    {
        this.scopesSupported = Set.copyOf(Objects.requireNonNull(scopesSupported, "scopesSupported is required"));
        this.authorizationEndpoint = Objects.requireNonNull(authorizationEndpoint, "authorization_endpoint is required");
        this.tokenEndpoint = Objects.requireNonNull(tokenEndpoint, "token_endpoint is required");
        this.userInfoEndpoint = userInfoEndpoint;
        this.jwksURI = Objects.requireNonNull(jwksURI, "jwks_uri is required");
    }

    /**
     * Returns the address of an issuer's discovery document: the issuer with {@value #DISCOVERY_PATH} appended to its path.
     *
     * @param issuer issuer
     * @return discovery document URI
     */
    public static URI discoveryURI(URI issuer)
    {
        return UriBuilder.fromUri(issuer).path(DISCOVERY_PATH).build();
    }

    /**
     * Reads the endpoints from an issuer's discovery document.
     * The document's <code>issuer</code> must be the configured issuer, character for character: a document that names
     * another issuer describes another provider (OpenID Connect Discovery 1.0, 4.3).
     *
     * @param document the discovery document
     * @param issuer the configured issuer
     * @return the provider's endpoints
     * @throws IllegalArgumentException if the document names another issuer, lacks a required endpoint, or the provider
     * does not sign ID tokens with the one algorithm accepted
     */
    public static LoginProviderMetadata parse(JsonObject document, URI issuer)
    {
        if (document == null) throw new IllegalArgumentException("No discovery document");

        String documentIssuer = string(document, "issuer");
        if (!issuer.toString().equals(documentIssuer))
            throw new IllegalArgumentException("The discovery document of <" + issuer + "> names the issuer '" + documentIssuer + "'");

        // a provider that lists its algorithms has to list the one ID tokens are verified with
        if (document.containsKey("id_token_signing_alg_values_supported") &&
                document.get("id_token_signing_alg_values_supported").getValueType() == JsonValue.ValueType.ARRAY)
        {
            JsonArray algorithms = document.getJsonArray("id_token_signing_alg_values_supported");
            if (algorithms.stream().noneMatch(value -> value instanceof JsonString string && JWTVerifier.ALGORITHM.equals(string.getString())))
                throw new IllegalArgumentException("The provider <" + issuer + "> does not sign ID tokens with " + JWTVerifier.ALGORITHM);
        }

        return new LoginProviderMetadata(uri(document, "authorization_endpoint", true),
            uri(document, "token_endpoint", true),
            uri(document, "userinfo_endpoint", false),
            uri(document, "jwks_uri", true),
            strings(document, "scopes_supported"));
    }

    private static Set<String> strings(JsonObject document, String key)
    {
        JsonValue value = document.get(key);
        if (!(value instanceof JsonArray array)) return Set.of();
        return array.stream().
            filter(JsonString.class::isInstance).
            map(item -> ((JsonString) item).getString()).
            collect(Collectors.toUnmodifiableSet());
    }

    private static String string(JsonObject document, String key)
    {
        JsonValue value = document.get(key);
        return value instanceof JsonString string ? string.getString() : null;
    }

    private static URI uri(JsonObject document, String key, boolean required)
    {
        String value = string(document, key);
        if (value == null)
        {
            if (required) throw new IllegalArgumentException("The discovery document has no '" + key + "'");
            return null;
        }

        URI uri = URI.create(value);
        if (!uri.isAbsolute()) throw new IllegalArgumentException("The discovery document's '" + key + "' is not an absolute URI: " + value);
        return uri;
    }

    /**
     * Returns the authorization endpoint.
     *
     * @return endpoint URI
     */
    public URI getAuthorizationEndpoint()
    {
        return authorizationEndpoint;
    }

    /**
     * Returns the token endpoint.
     *
     * @return endpoint URI
     */
    public URI getTokenEndpoint()
    {
        return tokenEndpoint;
    }

    /**
     * Returns the UserInfo endpoint.
     *
     * @return endpoint URI, or null if the provider has none
     */
    public URI getUserInfoEndpoint()
    {
        return userInfoEndpoint;
    }

    /**
     * Returns the URI of the provider's JSON Web Key Set.
     *
     * @return JWKS URI
     */
    public URI getJWKSURI()
    {
        return jwksURI;
    }

    /**
     * Returns the scopes the provider lists.
     *
     * @return scopes, empty if it lists none
     */
    public Set<String> getScopesSupported()
    {
        return scopesSupported;
    }

}
