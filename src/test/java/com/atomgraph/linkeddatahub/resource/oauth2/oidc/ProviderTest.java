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

import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit tests for the OpenID Connect providers a deployment lists.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ProviderTest
{

    @TempDir
    Path secrets;

    private void secret(String name) throws IOException
    {
        Files.writeString(secrets.resolve("oidc_" + name + "_client_id"), name + "-client-id\n");
        Files.writeString(secrets.resolve("oidc_" + name + "_client_secret"), name + "-client-secret\n");
    }

    @Test
    public void testNoneListed()
    {
        assertTrue(Provider.fromEnvironment(Map.of(), secrets).isEmpty());
        assertTrue(Provider.fromEnvironment(Map.of("OIDC_PROVIDERS", " "), secrets).isEmpty());
    }

    @Test
    public void testListedInOrder() throws IOException
    {
        secret("microsoft");
        secret("my-idp");
        List<Provider> providers = Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "microsoft  my-idp",
            "OIDC_MICROSOFT_ISSUER", "https://login.example.com/tenant-1/v2.0",
            "OIDC_MICROSOFT_LABEL", "Microsoft",
            "OIDC_MICROSOFT_TRUST_EMAIL", "true",
            "OIDC_MY_IDP_ISSUER", "https://idp.example.com/realms/staff",
            "OIDC_MY_IDP_SCOPE", "openid email"), secrets);

        assertEquals(List.of("microsoft", "my-idp"), providers.stream().map(Provider::getName).toList());

        Provider microsoft = providers.get(0);
        assertEquals(URI.create("https://login.example.com/tenant-1/v2.0"), microsoft.getIssuer());
        assertEquals("Microsoft", microsoft.getLabel());
        assertEquals("microsoft-client-id", microsoft.getClientID()); // the file's line end is not part of it
        assertEquals("microsoft-client-secret", microsoft.getClientSecret());
        assertTrue(microsoft.isTrustEmail());

        Provider idp = providers.get(1);
        assertEquals("my-idp", idp.getLabel()); // the name when no label is given
        assertFalse(idp.isTrustEmail());
        assertEquals("openid email", idp.getScope(metadata()));
        assertEquals("openid email profile", microsoft.getScope(metadata()));
    }

    @Test
    public void testIssuerRequired() throws IOException
    {
        secret("okta");
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of("OIDC_PROVIDERS", "okta"), secrets));
    }

    @Test
    public void testSecretsRequired()
    {
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "okta",
            "OIDC_OKTA_ISSUER", "https://example.okta.com"), secrets));
    }

    @Test
    public void testNamesChecked() throws IOException
    {
        secret("google");
        secret("okta");
        // the built-in logins' addresses
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "google",
            "OIDC_GOOGLE_ISSUER", "https://accounts.google.com"), secrets));
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "okta okta",
            "OIDC_OKTA_ISSUER", "https://example.okta.com"), secrets));
        // a name is a path segment and part of a secret's file name
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "../okta",
            "OIDC_.._OKTA_ISSUER", "https://example.okta.com"), secrets));
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "Okta",
            "OIDC_OKTA_ISSUER", "https://example.okta.com"), secrets));
    }

    @Test
    public void testRelativeIssuerRefused() throws IOException
    {
        secret("okta");
        assertThrows(IllegalStateException.class, () -> Provider.fromEnvironment(Map.of(
            "OIDC_PROVIDERS", "okta",
            "OIDC_OKTA_ISSUER", "example.okta.com"), secrets));
    }

    /** A first login takes the address only when it is verified, unless the provider is trusted with its addresses */
    @Test
    public void testEmail()
    {
        Provider verifying = new Provider("okta", URI.create("https://example.okta.com"), null, "id", "secret", Optional.empty(), false);
        Provider trusted = new Provider("microsoft", URI.create("https://login.example.com/tenant-1/v2.0"), null, "id", "secret", Optional.empty(), true);

        assertEquals(Optional.of("a@example.org"), verifying.getEmail(Map.of("email", "a@example.org", "email_verified", "true")));
        assertEquals(Optional.empty(), verifying.getEmail(Map.of("email", "a@example.org")));
        assertEquals(Optional.empty(), verifying.getEmail(Map.of("email", "a@example.org", "email_verified", "false")));
        assertEquals(Optional.of("a@example.org"), trusted.getEmail(Map.of("email", "a@example.org")));
        assertEquals(Optional.empty(), trusted.getEmail(Map.of("email", " ")));
        assertEquals(Optional.empty(), trusted.getEmail(Map.of()));
    }

    @Test
    public void testSecretNotShown()
    {
        Provider provider = new Provider("okta", URI.create("https://example.okta.com"), null, "id", "s3cr3t", Optional.empty(), false);
        assertFalse(provider.toString().contains("s3cr3t"));
    }

    private static ProviderMetadata metadata()
    {
        return new ProviderMetadata("https://issuer.example.com", URI.create("https://issuer.example.com/authorize"), URI.create("https://issuer.example.com/token"),
            URI.create("https://issuer.example.com/keys"), Optional.empty(), List.of());
    }

}
