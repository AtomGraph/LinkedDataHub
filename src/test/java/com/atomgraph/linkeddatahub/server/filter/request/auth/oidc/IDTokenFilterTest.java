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
package com.atomgraph.linkeddatahub.server.filter.request.auth.oidc;

import com.atomgraph.linkeddatahub.resource.oauth2.oidc.Provider;
import com.atomgraph.linkeddatahub.server.filter.request.auth.IDTokenFilterBase;
import com.atomgraph.linkeddatahub.server.util.Sessions;
import com.auth0.jwt.JWT;
import com.auth0.jwt.algorithms.Algorithm;
import com.auth0.jwt.exceptions.TokenExpiredException;
import jakarta.json.Json;
import jakarta.json.JsonObject;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.core.Cookie;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.io.IOException;
import java.math.BigInteger;
import java.net.URI;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.NoSuchAlgorithmException;
import java.security.interfaces.RSAPrivateKey;
import java.security.interfaces.RSAPublicKey;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import net.jodah.expiringmap.ExpiringMap;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.RETURNS_DEEP_STUBS;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit tests for the filter that serves every OpenID Connect provider configured by its issuer: a token is checked with
 * the provider whose issuer it names, and a provider that cannot be reached leaves the request anonymous.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@ExtendWith(MockitoExtension.class)
public class IDTokenFilterTest
{

    private static final String KID = "test-key-1";
    private static final String SUBJECT = "subject-1";

    private static KeyPair keyPair;

    @Mock private com.atomgraph.linkeddatahub.Application system;
    @Mock private ContainerRequestContext request;

    private Client client;
    private Sessions sessions;
    private IDTokenFilter filter;

    @BeforeAll
    public static void initKeys() throws NoSuchAlgorithmException
    {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        keyPair = generator.generateKeyPair();
    }

    @BeforeEach
    public void setUp() throws IOException
    {
        Map<String, Provider> providers = new LinkedHashMap<>();
        providers.put("okta", new Provider("okta", URI.create("https://okta.example.com"), null, "okta-client", "okta-secret", Optional.empty(), false));
        providers.put("microsoft", new Provider("microsoft", URI.create("https://login.example.com/tenant-1/v2.0"), null, "microsoft-client", "microsoft-secret", Optional.empty(), false));
        lenient().when(system.getOIDCProviders()).thenReturn(providers);

        client = mock(Client.class, RETURNS_DEEP_STUBS);
        lenient().when(system.getClient()).thenReturn(client);

        JsonObject jwk = Json.createObjectBuilder().
            add("kty", "RSA").
            add("alg", "RS256").
            add("kid", KID).
            add("n", base64Url(((RSAPublicKey)keyPair.getPublic()).getModulus())).
            add("e", base64Url(((RSAPublicKey)keyPair.getPublic()).getPublicExponent())).
            build();
        ExpiringMap<String, JsonObject> jwksCache = ExpiringMap.builder().build();
        jwksCache.put("https://login.example.com/tenant-1/discovery/v2.0/keys", Json.createObjectBuilder().add("keys", Json.createArrayBuilder().add(jwk)).build());
        lenient().when(system.getJWKSCache()).thenReturn(jwksCache);

        sessions = new Sessions(null, Duration.ofDays(7), Clock.systemUTC());
        lenient().when(system.getSessions()).thenReturn(sessions);

        filter = new IDTokenFilter()
        {
            @Override
            public com.atomgraph.linkeddatahub.Application getSystem()
            {
                return system;
            }
        };
    }

    /** A token of an issuer no provider has is not this filter's: no provider is asked */
    @Test
    public void testOtherIssuerNotAuthenticated() throws IOException
    {
        sendCookie(token("https://accounts.google.com", "google-client", Instant.now().plusSeconds(3600)));

        assertNull(filter.authenticate(request));
        verify(client, never()).target(any(URI.class));
    }

    /** A provider whose discovery document cannot be read leaves the request anonymous instead of failing it */
    @Test
    public void testUnreachableProviderNotAuthenticated() throws IOException
    {
        when(client.target(any(URI.class)).request(any(MediaType.class)).get()).thenThrow(new ProcessingException("unknown host"));
        sendCookie(token("https://okta.example.com", "okta-client", Instant.now().plusSeconds(3600)));

        assertNull(filter.authenticate(request));
    }

    /** The token is verified with its own provider, the second listed here: an expired one is offered for refresh by its issuer and subject */
    @Test
    public void testTokenCheckedWithItsProvider() throws IOException
    {
        discovery("https://login.example.com/tenant-1/v2.0", "https://login.example.com/tenant-1/discovery/v2.0/keys");
        when(system.getRefreshToken(anyString(), anyString())).thenReturn(null);
        sendCookie(token("https://login.example.com/tenant-1/v2.0", "microsoft-client", Instant.now().minusSeconds(60)));

        assertThrows(TokenExpiredException.class, () -> filter.authenticate(request));
        verify(system).getRefreshToken("https://login.example.com/tenant-1/v2.0", SUBJECT);
    }

    /** A token for another client of the same provider is not accepted */
    @Test
    public void testOtherAudienceNotAuthenticated() throws IOException
    {
        discovery("https://login.example.com/tenant-1/v2.0", "https://login.example.com/tenant-1/discovery/v2.0/keys");
        sendCookie(token("https://login.example.com/tenant-1/v2.0", "okta-client", Instant.now().minusSeconds(60)));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** The provider is held only while a token is authenticated */
    @Test
    public void testProviderNotKeptAfterRequest() throws IOException
    {
        sendCookie(token("https://okta.example.com", "okta-client", Instant.now().plusSeconds(3600)));
        when(client.target(any(URI.class)).request(any(MediaType.class)).get()).thenThrow(new ProcessingException("unknown host"));
        filter.authenticate(request);

        assertThrows(IllegalStateException.class, () -> filter.getProvider());
    }

    private void discovery(String issuer, String jwksURI)
    {
        Response response = mock(Response.class);
        when(response.getStatusInfo()).thenReturn(Response.Status.OK);
        when(response.readEntity(JsonObject.class)).thenReturn(Json.createObjectBuilder().
            add("issuer", issuer).
            add("authorization_endpoint", issuer + "/authorize").
            add("token_endpoint", issuer + "/token").
            add("jwks_uri", jwksURI).
            build());
        when(client.target(any(URI.class)).request(any(MediaType.class)).get()).thenReturn(response);
    }

    private void sendCookie(String token) throws IOException
    {
        sessions.start(token);
        when(request.getCookies()).thenReturn(Map.of(IDTokenFilterBase.COOKIE_NAME, new Cookie.Builder(IDTokenFilterBase.COOKIE_NAME).value(token).build()));
    }

    private static String token(String issuer, String audience, Instant expiresAt)
    {
        return JWT.create().
            withKeyId(KID).
            withIssuer(issuer).
            withAudience(audience).
            withSubject(SUBJECT).
            withExpiresAt(expiresAt).
            sign(Algorithm.RSA256((RSAPublicKey)keyPair.getPublic(), (RSAPrivateKey)keyPair.getPrivate()));
    }

    private static String base64Url(BigInteger value)
    {
        byte[] bytes = value.toByteArray();
        if (bytes.length > 1 && bytes[0] == 0) // drop the sign byte so the magnitude round-trips
        {
            byte[] trimmed = new byte[bytes.length - 1];
            System.arraycopy(bytes, 1, trimmed, 0, trimmed.length);
            bytes = trimmed;
        }
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

}
