/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package com.atomgraph.linkeddatahub.resource.oauth2.oidc;

import jakarta.json.Json;
import jakarta.json.JsonObject;
import jakarta.json.JsonObjectBuilder;
import java.net.URI;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/**
 * Unit tests for reading an OpenID Connect provider's discovery document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ProviderMetadataTest
{

    private static final String ISSUER = "https://login.example.com/tenant-1/v2.0";

    private static JsonObjectBuilder document(String issuer)
    {
        return Json.createObjectBuilder().
            add("issuer", issuer).
            add("authorization_endpoint", "https://login.example.com/tenant-1/oauth2/v2.0/authorize").
            add("token_endpoint", "https://login.example.com/tenant-1/oauth2/v2.0/token").
            add("jwks_uri", "https://login.example.com/tenant-1/discovery/v2.0/keys");
    }

    /** The discovery document is under the issuer's path, not at the host's root */
    @Test
    public void testDiscoveryURIKeepsIssuerPath()
    {
        assertEquals(URI.create("https://login.example.com/tenant-1/v2.0/.well-known/openid-configuration"), ProviderMetadata.discoveryURI(URI.create(ISSUER)));
        assertEquals(URI.create("https://keycloak.example.com/realms/staff/.well-known/openid-configuration"), ProviderMetadata.discoveryURI(URI.create("https://keycloak.example.com/realms/staff/")));
        assertEquals(URI.create("https://idp.example.com/.well-known/openid-configuration"), ProviderMetadata.discoveryURI(URI.create("https://idp.example.com")));
    }

    @Test
    public void testEndpointsRead()
    {
        ProviderMetadata metadata = ProviderMetadata.parse(document(ISSUER).
            add("userinfo_endpoint", "https://graph.example.com/oidc/userinfo").build(), ISSUER);

        assertEquals(ISSUER, metadata.issuer());
        assertEquals(URI.create("https://login.example.com/tenant-1/oauth2/v2.0/authorize"), metadata.authorizationEndpoint());
        assertEquals(URI.create("https://login.example.com/tenant-1/oauth2/v2.0/token"), metadata.tokenEndpoint());
        assertEquals(URI.create("https://login.example.com/tenant-1/discovery/v2.0/keys"), metadata.jwksURI());
        assertEquals(Optional.of(URI.create("https://graph.example.com/oidc/userinfo")), metadata.userInfoEndpoint());
    }

    @Test
    public void testUserInfoEndpointOptional()
    {
        assertEquals(Optional.empty(), ProviderMetadata.parse(document(ISSUER).build(), ISSUER).userInfoEndpoint());
    }

    /** A document naming another issuer would have the login accept that issuer's tokens (Discovery 1.0, 4.3) */
    @Test
    public void testOtherIssuerRefused()
    {
        assertThrows(IllegalStateException.class, () -> ProviderMetadata.parse(document("https://login.example.com/tenant-2/v2.0").build(), ISSUER));
        assertThrows(IllegalStateException.class, () -> ProviderMetadata.parse(document(ISSUER + "/").build(), ISSUER));
    }

    @Test
    public void testRequiredEndpointMissingRefused()
    {
        JsonObject document = Json.createObjectBuilder(document(ISSUER).build()).remove("jwks_uri").build();

        assertThrows(IllegalStateException.class, () -> ProviderMetadata.parse(document, ISSUER));
    }

    @Test
    public void testRelativeEndpointRefused()
    {
        assertThrows(IllegalStateException.class, () -> ProviderMetadata.parse(document(ISSUER).add("token_endpoint", "/token").build(), ISSUER));
    }

    /** A refresh token is asked for with offline_access only where the provider lists that scope */
    @Test
    public void testOfflineAccessOnlyWhenSupported()
    {
        assertEquals("openid email profile", ProviderMetadata.parse(document(ISSUER).build(), ISSUER).scope());
        assertEquals("openid email profile offline_access", ProviderMetadata.parse(document(ISSUER).
            add("scopes_supported", Json.createArrayBuilder(List.of("openid", "email", "offline_access"))).build(), ISSUER).scope());
    }

}
