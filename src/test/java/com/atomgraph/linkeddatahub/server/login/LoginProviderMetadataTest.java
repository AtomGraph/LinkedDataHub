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

import jakarta.json.Json;
import jakarta.json.JsonObject;
import jakarta.json.JsonObjectBuilder;
import java.net.URI;
import java.util.Set;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

/**
 * Unit tests for reading a login provider's endpoints from its issuer's discovery document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LoginProviderMetadataTest
{

    private static final URI ISSUER = URI.create("https://login.example.com/tenant/v2.0");

    private static JsonObjectBuilder document(String issuer)
    {
        return Json.createObjectBuilder().
            add("issuer", issuer).
            add("authorization_endpoint", "https://login.example.com/tenant/oauth2/v2.0/authorize").
            add("token_endpoint", "https://login.example.com/tenant/oauth2/v2.0/token").
            add("userinfo_endpoint", "https://graph.example.com/oidc/userinfo").
            add("jwks_uri", "https://login.example.com/tenant/discovery/v2.0/keys").
            add("id_token_signing_alg_values_supported", Json.createArrayBuilder().add("RS256"));
    }

    /** The document is at the issuer's path with the well-known suffix, whether the issuer ends with a slash or not */
    @Test
    public void testDiscoveryURI()
    {
        assertEquals(URI.create("https://login.example.com/tenant/v2.0/.well-known/openid-configuration"), LoginProviderMetadata.discoveryURI(ISSUER));
        assertEquals(URI.create("https://example.okta.com/.well-known/openid-configuration"), LoginProviderMetadata.discoveryURI(URI.create("https://example.okta.com")));
        assertEquals(URI.create("https://example.okta.com/.well-known/openid-configuration"), LoginProviderMetadata.discoveryURI(URI.create("https://example.okta.com/")));
    }

    @Test
    public void testEndpointsRead()
    {
        LoginProviderMetadata metadata = LoginProviderMetadata.parse(document(ISSUER.toString()).build(), ISSUER);

        assertEquals(URI.create("https://login.example.com/tenant/oauth2/v2.0/authorize"), metadata.getAuthorizationEndpoint());
        assertEquals(URI.create("https://login.example.com/tenant/oauth2/v2.0/token"), metadata.getTokenEndpoint());
        assertEquals(URI.create("https://graph.example.com/oidc/userinfo"), metadata.getUserInfoEndpoint());
        assertEquals(URI.create("https://login.example.com/tenant/discovery/v2.0/keys"), metadata.getJWKSURI());
    }

    /** The scopes a provider lists are read; a provider that lists none has none */
    @Test
    public void testScopesSupported()
    {
        JsonObject listed = document(ISSUER.toString()).add("scopes_supported", Json.createArrayBuilder().add("openid").add("offline_access")).build();

        assertEquals(Set.of("openid", "offline_access"), LoginProviderMetadata.parse(listed, ISSUER).getScopesSupported());
        assertEquals(Set.of(), LoginProviderMetadata.parse(document(ISSUER.toString()).build(), ISSUER).getScopesSupported());
    }

    /** A provider without a UserInfo endpoint is usable: the ID token's claims are what there is */
    @Test
    public void testUserInfoOptional()
    {
        JsonObject document = Json.createObjectBuilder(document(ISSUER.toString()).build()).remove("userinfo_endpoint").build();

        assertNull(LoginProviderMetadata.parse(document, ISSUER).getUserInfoEndpoint());
    }

    /** The document has to name the configured issuer exactly: not another one, not one with a trailing slash, not a template */
    @Test
    public void testOtherIssuerRefused()
    {
        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(document("https://login.example.com/other/v2.0").build(), ISSUER));
        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(document(ISSUER + "/").build(), ISSUER));
        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(document("https://login.example.com/{tenantid}/v2.0").build(), ISSUER));
        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(Json.createObjectBuilder(document(ISSUER.toString()).build()).remove("issuer").build(), ISSUER));
    }

    @Test
    public void testRequiredEndpointMissingRefused()
    {
        for (String key : new String[] { "authorization_endpoint", "token_endpoint", "jwks_uri" })
        {
            JsonObject document = Json.createObjectBuilder(document(ISSUER.toString()).build()).remove(key).build();
            assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(document, ISSUER), key);
        }
    }

    @Test
    public void testRelativeEndpointRefused()
    {
        JsonObject document = document(ISSUER.toString()).add("jwks_uri", "/keys").build();

        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(document, ISSUER));
    }

    /** ID tokens are verified with RS256 alone, so a provider that says it signs with other algorithms only is refused */
    @Test
    public void testProviderWithoutRS256Refused()
    {
        JsonObject document = document(ISSUER.toString()).add("id_token_signing_alg_values_supported", Json.createArrayBuilder().add("ES256")).build();

        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(document, ISSUER));
    }

    @Test
    public void testNoDocumentRefused()
    {
        assertThrows(IllegalArgumentException.class, () -> LoginProviderMetadata.parse(null, ISSUER));
    }

}
