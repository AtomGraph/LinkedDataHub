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

import com.atomgraph.linkeddatahub.vocabulary.Google;
import com.atomgraph.linkeddatahub.vocabulary.LDHC;
import com.atomgraph.linkeddatahub.vocabulary.ORCID;
import jakarta.json.Json;
import jakarta.json.JsonObject;
import java.net.URI;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit tests for the login providers read from the server's configuration: Google's and ORCID's settings as before, and
 * the providers <code>LOGIN_PROVIDERS</code> names.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LoginProvidersTest
{

    private static final URI BASE = URI.create("https://localhost:4443/");

    private static Map<String, String> google()
    {
        Map<String, String> config = new HashMap<>();
        config.put(Google.clientID.getURI(), "google-client");
        config.put(Google.clientSecret.getURI(), "google-secret");
        return config;
    }

    private static Map<String, String> orcid()
    {
        Map<String, String> config = new HashMap<>();
        config.put(ORCID.clientID.getURI(), "orcid-client");
        config.put(ORCID.clientSecret.getURI(), "orcid-secret");
        return config;
    }

    /** The settings of a listed provider, as the entrypoint writes them */
    private static Map<String, String> provider(String name, String issuer)
    {
        Map<String, String> config = new HashMap<>();
        config.put(LoginProviders.parameter(name, LoginProviders.ISSUER), issuer);
        config.put(LoginProviders.parameter(name, LoginProviders.CLIENT_ID), name + "-client");
        config.put(LoginProviders.parameter(name, LoginProviders.CLIENT_SECRET), name + "-secret");
        return config;
    }

    private static List<LoginProvider> fromConfig(Map<String, String> config)
    {
        return LoginProviders.fromConfig(config::get);
    }

    @Test
    public void testNoProviders()
    {
        assertTrue(fromConfig(Map.of()).isEmpty());
        assertTrue(new LoginProviders(fromConfig(Map.of())).isEmpty());
    }

    /** Google's existing secrets still mean Google: its issuer, both forms of it in tokens, its endpoints and addresses */
    @Test
    public void testGooglePreset()
    {
        LoginProvider google = fromConfig(google()).get(0);

        assertEquals("google", google.getName());
        assertEquals("Google", google.getLabel());
        assertEquals(URI.create("https://accounts.google.com"), google.getIssuer());
        assertTrue(google.isIssuer("https://accounts.google.com"));
        assertTrue(google.isIssuer("accounts.google.com"));
        assertFalse(google.isIssuer("https://accounts.google.com/"));
        assertEquals("google-client", google.getClientID());
        assertEquals("google-secret", google.getClientSecret());
        assertEquals("openid email profile", google.getScope());
        assertEquals(Map.of("access_type", "offline"), google.getAuthorizeParameters());
        assertFalse(google.isTrustEmail());
        assertEquals(URI.create("https://accounts.google.com/o/oauth2/v2/auth"), google.getMetadata().getAuthorizationEndpoint());
        assertEquals(URI.create("https://oauth2.googleapis.com/token"), google.getMetadata().getTokenEndpoint());
        assertEquals(URI.create("https://www.googleapis.com/oauth2/v3/certs"), google.getMetadata().getJWKSURI());
        assertEquals(URI.create("https://localhost:4443/oauth2/authorize/google"), google.getAuthorizeURI(BASE));
        assertEquals(URI.create("https://localhost:4443/oauth2/login/google"), google.getLoginURI(BASE));
    }

    /** ORCID's existing secrets still mean ORCID on its production issuer, asked for the openid scope, endpoints under the issuer */
    @Test
    public void testOrcidPreset()
    {
        LoginProvider orcid = fromConfig(orcid()).get(0);

        assertEquals("orcid", orcid.getName());
        assertEquals("ORCID", orcid.getLabel());
        assertEquals(URI.create("https://orcid.org"), orcid.getIssuer());
        assertEquals(List.of("https://orcid.org"), orcid.getIssuers());
        assertEquals("openid", orcid.getScope());
        assertTrue(orcid.getAuthorizeParameters().isEmpty());
        assertEquals(URI.create("https://orcid.org/oauth/authorize"), orcid.getMetadata().getAuthorizationEndpoint());
        assertEquals(URI.create("https://orcid.org/oauth/token"), orcid.getMetadata().getTokenEndpoint());
        assertEquals(URI.create("https://orcid.org/oauth/userinfo"), orcid.getMetadata().getUserInfoEndpoint());
        assertEquals(URI.create("https://orcid.org/oauth/jwks"), orcid.getMetadata().getJWKSURI());
        assertEquals(URI.create("https://localhost:4443/oauth2/authorize/orcid"), orcid.getAuthorizeURI(BASE));
        assertEquals(URI.create("https://localhost:4443/oauth2/login/orcid"), orcid.getLoginURI(BASE));
    }

    /** ORCID_ISSUER moves ORCID to its sandbox, endpoints and accepted issuer with it */
    @Test
    public void testOrcidSandbox()
    {
        Map<String, String> config = orcid();
        config.put(ORCID.issuer.getURI(), "https://sandbox.orcid.org");
        LoginProvider orcid = fromConfig(config).get(0);

        assertEquals(List.of("https://sandbox.orcid.org"), orcid.getIssuers());
        assertFalse(orcid.isIssuer("https://orcid.org"));
        assertEquals(URI.create("https://sandbox.orcid.org/oauth/jwks"), orcid.getMetadata().getJWKSURI());
    }

    /** A client ID without its secret configures no provider, as before */
    @Test
    public void testPresetWithoutSecretNotConfigured()
    {
        assertTrue(fromConfig(Map.of(Google.clientID.getURI(), "google-client", ORCID.clientID.getURI(), "orcid-client")).isEmpty());
    }

    /** Google and ORCID first, then the listed providers in the listed order */
    @Test
    public void testOrder()
    {
        Map<String, String> config = new HashMap<>();
        config.putAll(orcid());
        config.putAll(google());
        config.putAll(provider("okta", "https://example.okta.com"));
        config.putAll(provider("microsoft", "https://login.microsoftonline.com/tenant/v2.0"));
        config.put(LDHC.loginProviders.getURI(), " okta\tmicrosoft ");

        assertEquals(List.of("google", "orcid", "okta", "microsoft"), fromConfig(config).stream().map(LoginProvider::getName).toList());
        assertEquals(List.of("google", "orcid", "okta", "microsoft"), new LoginProviders(fromConfig(config)).list().stream().map(LoginProvider::getName).toList());
    }

    /** A listed provider: its issuer, its endpoints left to discovery, its label and scope defaulted, its email not trusted */
    @Test
    public void testListedProviderDefaults()
    {
        Map<String, String> config = provider("okta", "https://example.okta.com");
        config.put(LDHC.loginProviders.getURI(), "okta");
        LoginProvider okta = fromConfig(config).get(0);

        assertEquals("okta", okta.getName());
        assertEquals("okta", okta.getLabel());
        assertEquals(URI.create("https://example.okta.com"), okta.getIssuer());
        assertEquals(List.of("https://example.okta.com"), okta.getIssuers());
        assertEquals(LoginProvider.DEFAULT_SCOPE, okta.getScope());
        assertFalse(okta.isTrustEmail());
        assertNull(okta.getMetadata());
        assertTrue(okta.getAuthorizeParameters().isEmpty());
        assertEquals(URI.create("https://localhost:4443/oauth2/authorize/okta"), okta.getAuthorizeURI(BASE));
        assertEquals(URI.create("https://localhost:4443/oauth2/login/okta"), okta.getLoginURI(BASE));
    }

    @Test
    public void testListedProviderSettings()
    {
        Map<String, String> config = provider("microsoft", "https://login.microsoftonline.com/tenant/v2.0");
        config.put(LDHC.loginProviders.getURI(), "microsoft");
        config.put(LoginProviders.parameter("microsoft", LoginProviders.LABEL), "Microsoft");
        config.put(LoginProviders.parameter("microsoft", LoginProviders.SCOPE), "openid email");
        config.put(LoginProviders.parameter("microsoft", LoginProviders.TRUST_EMAIL), "true");
        LoginProvider microsoft = fromConfig(config).get(0);

        assertEquals("Microsoft", microsoft.getLabel());
        assertEquals("openid email", microsoft.getScope());
        assertTrue(microsoft.isTrustEmail());
        assertEquals("microsoft-client", microsoft.getClientID());
        assertEquals("microsoft-secret", microsoft.getClientSecret());
    }

    /** TRUST_EMAIL is on only when it says true */
    @Test
    public void testTrustEmailOnlyWhenTrue()
    {
        Map<String, String> config = provider("okta", "https://example.okta.com");
        config.put(LDHC.loginProviders.getURI(), "okta");
        config.put(LoginProviders.parameter("okta", LoginProviders.TRUST_EMAIL), "yes");

        assertFalse(fromConfig(config).get(0).isTrustEmail());
    }

    @Test
    public void testReservedNamesRefused()
    {
        for (String name : new String[] { "google", "orcid" })
        {
            Map<String, String> config = provider(name, "https://example.okta.com");
            config.put(LDHC.loginProviders.getURI(), name);
            assertThrows(IllegalArgumentException.class, () -> fromConfig(config), name);
        }
    }

    /** A name is a path segment and part of variable and secret names: a-z, 0-9 and - only */
    @Test
    public void testInvalidNamesRefused()
    {
        for (String name : new String[] { "Okta", "ok.ta", "ok_ta", "ok/ta", "ok%20ta" })
        {
            Map<String, String> config = provider(name, "https://example.okta.com");
            config.put(LDHC.loginProviders.getURI(), name);
            assertThrows(IllegalArgumentException.class, () -> fromConfig(config), name);
        }
    }

    @Test
    public void testHyphenatedNameAllowed()
    {
        Map<String, String> config = provider("my-idp-2", "https://idp.example.com/realms/staff");
        config.put(LDHC.loginProviders.getURI(), "my-idp-2");

        assertEquals(URI.create("https://localhost:4443/oauth2/login/my-idp-2"), fromConfig(config).get(0).getLoginURI(BASE));
    }

    /** A listed provider without its issuer or either half of its client is a configuration error, not a provider that fails later */
    @Test
    public void testIncompleteProviderRefused()
    {
        for (String setting : new String[] { LoginProviders.ISSUER, LoginProviders.CLIENT_ID, LoginProviders.CLIENT_SECRET })
        {
            Map<String, String> config = provider("okta", "https://example.okta.com");
            config.put(LDHC.loginProviders.getURI(), "okta");
            config.remove(LoginProviders.parameter("okta", setting));
            assertThrows(IllegalArgumentException.class, () -> fromConfig(config), setting);
        }
    }

    @Test
    public void testRelativeIssuerRefused()
    {
        Map<String, String> config = provider("okta", "example.okta.com");
        config.put(LDHC.loginProviders.getURI(), "okta");

        assertThrows(IllegalArgumentException.class, () -> fromConfig(config));
    }

    @Test
    public void testDuplicateRefused()
    {
        Map<String, String> config = provider("okta", "https://example.okta.com");
        config.put(LDHC.loginProviders.getURI(), "okta okta");

        assertThrows(IllegalArgumentException.class, () -> new LoginProviders(fromConfig(config)));
    }

    /** A token is matched to the provider whose issuer it names, exactly */
    @Test
    public void testProviderByIssuer()
    {
        Map<String, String> config = new HashMap<>();
        config.putAll(google());
        config.putAll(provider("okta", "https://example.okta.com"));
        config.putAll(provider("keycloak", "https://idp.example.com/realms/staff"));
        config.put(LDHC.loginProviders.getURI(), "okta keycloak");
        LoginProviders providers = new LoginProviders(fromConfig(config));

        assertEquals("okta", providers.getByIssuer("https://example.okta.com").orElseThrow().getName());
        assertEquals("keycloak", providers.getByIssuer("https://idp.example.com/realms/staff").orElseThrow().getName());
        assertEquals("google", providers.getByIssuer("accounts.google.com").orElseThrow().getName());
        assertTrue(providers.getByIssuer("https://example.okta.com/").isEmpty());
        assertTrue(providers.getByIssuer("https://idp.example.com/realms/other").isEmpty());
        assertTrue(providers.getByIssuer(null).isEmpty());
        assertEquals("keycloak", providers.get("keycloak").orElseThrow().getName());
        assertTrue(providers.get("unknown").isEmpty());
        assertTrue(providers.get(null).isEmpty());
    }

    /** The discovery document is read once and kept */
    @Test
    public void testDiscoveryReadOnce()
    {
        LoginProvider okta = new LoginProvider("okta", "Okta", URI.create("https://example.okta.com"), null, false, "client", "secret");
        LoginProviders providers = new LoginProviders(List.of(okta));
        AtomicInteger reads = new AtomicInteger();

        LoginProviderMetadata first = providers.getMetadata(okta, uri ->
        {
            reads.incrementAndGet();
            assertEquals(URI.create("https://example.okta.com/.well-known/openid-configuration"), uri);
            return discovery("https://example.okta.com");
        });
        LoginProviderMetadata second = providers.getMetadata(okta, uri -> { reads.incrementAndGet(); return discovery("https://example.okta.com"); });

        assertSame(first, second);
        assertEquals(1, reads.get());
        assertEquals(URI.create("https://example.okta.com/oauth2/v1/keys"), first.getJWKSURI());
    }

    /** A document that cannot be read, or names another issuer, is not kept: the next login asks again */
    @Test
    public void testFailedDiscoveryNotKept()
    {
        LoginProvider okta = new LoginProvider("okta", "Okta", URI.create("https://example.okta.com"), null, false, "client", "secret");
        LoginProviders providers = new LoginProviders(List.of(okta));

        assertThrows(IllegalStateException.class, () -> providers.getMetadata(okta, uri -> { throw new IllegalStateException("down"); }));
        assertThrows(IllegalStateException.class, () -> providers.getMetadata(okta, uri -> discovery("https://evil.example")));
        assertEquals(URI.create("https://example.okta.com/oauth2/v1/keys"), providers.getMetadata(okta, uri -> discovery("https://example.okta.com")).getJWKSURI());
    }

    /** The endpoints of a provider known in advance are never discovered */
    @Test
    public void testPresetNotDiscovered()
    {
        LoginProvider google = LoginProvider.google("client", "secret");

        assertSame(LoginProvider.GOOGLE_METADATA, new LoginProviders(List.of(google)).getMetadata(google, uri -> { throw new AssertionError("discovered"); }));
    }

    /** A provider's description in logs never carries its secret */
    @Test
    public void testSecretNotInToString()
    {
        assertFalse(LoginProvider.google("client", "very-secret").toString().contains("very-secret"));
    }

    private static JsonObject discovery(String issuer)
    {
        return Json.createObjectBuilder().
            add("issuer", issuer).
            add("authorization_endpoint", issuer + "/oauth2/v1/authorize").
            add("token_endpoint", issuer + "/oauth2/v1/token").
            add("jwks_uri", issuer + "/oauth2/v1/keys").
            build();
    }

}
