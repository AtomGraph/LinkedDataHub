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
package com.atomgraph.linkeddatahub.server.filter.request.auth;

import com.auth0.jwt.JWT;
import com.auth0.jwt.algorithms.Algorithm;
import com.atomgraph.linkeddatahub.dataspaces.model.AdminDataspace;
import com.atomgraph.linkeddatahub.model.auth.Agent;
import com.atomgraph.linkeddatahub.model.auth.impl.AgentImpl;
import com.atomgraph.linkeddatahub.server.security.IDTokenSecurityContext;
import com.atomgraph.linkeddatahub.server.login.LoginProvider;
import com.atomgraph.linkeddatahub.server.login.LoginProviderMetadata;
import com.atomgraph.linkeddatahub.server.login.LoginTokenExpiredException;
import com.atomgraph.linkeddatahub.server.util.Sessions;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.sys.JenaSystem;
import com.atomgraph.linkeddatahub.vocabulary.FOAF;
import com.atomgraph.linkeddatahub.vocabulary.SIOC;
import com.auth0.jwt.exceptions.TokenExpiredException;
import com.auth0.jwt.interfaces.DecodedJWT;
import jakarta.ws.rs.core.SecurityContext;
import org.apache.jena.query.ParameterizedSparqlString;
import org.apache.jena.query.QuerySolutionMap;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import jakarta.json.Json;
import jakarta.json.JsonObject;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.core.Cookie;
import java.math.BigInteger;
import java.net.URI;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.NoSuchAlgorithmException;
import java.security.interfaces.RSAPrivateKey;
import java.security.interfaces.RSAPublicKey;
import java.io.IOException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import net.jodah.expiringmap.ExpiringMap;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit tests for the ID token authentication of {@link IDTokenFilterBase}: no claim of a token is acted upon, the
 * expiry included, before its signature verifies, and the account a token is cached with is its own dataspace's.
 * The JWKS is supplied through the cache so verification runs offline.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@ExtendWith(MockitoExtension.class)
public class IDTokenFilterBaseTest
{

    private static final String ISSUER = "https://accounts.example.com";
    private static final String CLIENT_ID = "client-abc";
    private static final String KID = "test-key-1";
    private static final String SUBJECT = "registered-user-123";
    private static final URI JWKS_ENDPOINT = URI.create("https://accounts.example.com/jwks");
    private static final URI ADMIN_BASE = URI.create("https://admin.localhost:4443/");
    private static final URI OTHER_ADMIN_BASE = URI.create("https://admin.other.localhost:4443/");
    private static final String ROOT_AGENT = "https://admin.localhost:4443/acl/agents/root/#this";
    private static final String LEGACY_AGENT = "https://admin.other.localhost:4443/acl/agents/legacy/#this";
    /** The provider of the tokens, whose endpoints are fixed; the token endpoint is never reachable */
    private static final LoginProvider PROVIDER = new LoginProvider("example", "Example", URI.create(ISSUER), null, false, CLIENT_ID, "secret",
        List.of(ISSUER), Map.of(), new LoginProviderMetadata(URI.create("https://accounts.example.com/authorize"), URI.create("https://accounts.example.com/token"), null, JWKS_ENDPOINT));

    private static KeyPair keyPair; // published in the JWKS
    private static KeyPair otherKeyPair; // not published

    @Mock private com.atomgraph.linkeddatahub.Application system;
    @Mock private ContainerRequestContext request;
    @Mock private AdminDataspace adminDataspace;

    private IDTokenFilterBase filter;
    private Sessions sessions;
    private Instant now; // what the sessions' clock reads

    @BeforeAll
    public static void initKeys() throws NoSuchAlgorithmException
    {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        keyPair = generator.generateKeyPair();
        otherKeyPair = generator.generateKeyPair();

        JenaSystem.init(); // before BuiltinPersonalities, which otherwise initializes Jena out of order
        BuiltinPersonalities.model.add(Agent.class, AgentImpl.factory); // as Application does
    }

    @BeforeEach
    public void setUp() throws IOException
    {
        JsonObject jwk = Json.createObjectBuilder().
            add("kty", "RSA").
            add("alg", "RS256").
            add("kid", KID).
            add("n", base64Url(((RSAPublicKey) keyPair.getPublic()).getModulus())).
            add("e", base64Url(((RSAPublicKey) keyPair.getPublic()).getPublicExponent())).
            build();
        ExpiringMap<String, JsonObject> jwksCache = ExpiringMap.builder().build();
        jwksCache.put(JWKS_ENDPOINT.toString(), Json.createObjectBuilder().add("keys", Json.createArrayBuilder().add(jwk)).build());
        lenient().when(system.getJWKSCache()).thenReturn(jwksCache);
        // a refresh token is stored for every subject
        lenient().when(system.getRefreshToken(anyString(), anyString())).thenReturn("stored-refresh-token");
        lenient().when(adminDataspace.getBaseURI()).thenReturn(ADMIN_BASE);
        now = Instant.now();
        Clock clock = new Clock()
        {
            @Override public ZoneId getZone() { return ZoneOffset.UTC; }
            @Override public Clock withZone(ZoneId zone) { return this; }
            @Override public Instant instant() { return now; }
        };
        sessions = new Sessions(null, Duration.ofDays(7), clock);
        lenient().when(system.getSessions()).thenReturn(sessions);

        filter = new TestIDTokenFilter(system, adminDataspace);
    }

    /** An unsigned expired token is not authenticated and no refresh token is read */
    @Test
    public void testUnsignedExpiredTokenNotAuthenticated()
    {
        sendCookie(createToken(Instant.now().minusSeconds(3600), Algorithm.none()));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** A token signed with an unpublished key is not authenticated and no refresh token is read */
    @Test
    public void testWrongKeyExpiredTokenNotAuthenticated()
    {
        sendCookie(createToken(Instant.now().minusSeconds(3600), rsa(otherKeyPair)));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    @Test
    public void testWrongKeyValidTokenNotAuthenticated()
    {
        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(otherKeyPair)));

        assertNull(filter.authenticate(request));
    }

    /** An HS256 token is not authenticated and no refresh token is read */
    @Test
    public void testHmacExpiredTokenNotAuthenticated()
    {
        byte[] secret = ((RSAPublicKey) keyPair.getPublic()).getModulus().toByteArray();
        sendCookie(createToken(Instant.now().minusSeconds(3600), Algorithm.HMAC256(secret)));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    @Test
    public void testMalformedTokenNotAuthenticated()
    {
        sendCookie("not-a-jwt");

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** An expired token with a valid signature reaches the refresh; with no refresh token stored, the expiry is reported */
    @Test
    public void testGenuineExpiredTokenIsRefreshable()
    {
        when(system.getRefreshToken(ISSUER, SUBJECT)).thenReturn(null);
        sendCookie(createToken(Instant.now().minusSeconds(3600), rsa(keyPair)));

        assertThrows(TokenExpiredException.class, () -> filter.authenticate(request));
        verify(system).getRefreshToken(ISSUER, SUBJECT);
    }

    /** After a refresh, the security context carries the refreshed token */
    @Test
    public void testRefreshedTokenInSecurityContext()
    {
        String refreshed = createToken(Instant.now().plusSeconds(3600), rsa(keyPair));
        ((TestIDTokenFilter) filter).refreshedToken = refreshed;

        cacheAccount(ADMIN_BASE);

        sendCookie(createToken(Instant.now().minusSeconds(3600), rsa(keyPair)));

        SecurityContext context = filter.authenticate(request);
        assertEquals(refreshed, ((IDTokenSecurityContext) context).getJWTToken());
    }

    /** The control for the session tests: a verified token of a login in force is authenticated */
    @Test
    public void testTokenOfSessionInForceAuthenticated()
    {
        cacheAccount(ADMIN_BASE);
        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNotNull(filter.authenticate(request));
    }

    /** A token no login was made with here is no credential, however well the provider signed it */
    @Test
    public void testTokenWithoutSessionNotAuthenticated()
    {
        sendCookieOfNoSession(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
    }

    /** After logging out, the token authenticates nothing, in the browser that logged out or in a copy */
    @Test
    public void testTokenOfEndedSessionNotAuthenticated() throws IOException
    {
        String token = createToken(Instant.now().plusSeconds(3600), rsa(keyPair));
        sendCookie(token);
        sessions.end(token);

        assertNull(filter.authenticate(request));
    }

    /** An expired token of an ended session is not refreshed: the refresh token stored for its subject is not read */
    @Test
    public void testExpiredTokenOfEndedSessionNotRefreshed() throws IOException
    {
        String token = createToken(Instant.now().minusSeconds(3600), rsa(keyPair));
        sendCookie(token);
        sessions.end(token);

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** A session is in force for a limited time after its login, whether or not the provider would go on refreshing it */
    @Test
    public void testTokenOfSessionPastTheLimitNotRefreshed()
    {
        sendCookie(createToken(Instant.now().minusSeconds(3600), rsa(keyPair)));
        now = now.plus(Duration.ofDays(7));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** The token a refresh returns is its session's: in force with it, and ended with it */
    @Test
    public void testRefreshedTokenIsItsSessions() throws IOException
    {
        String refreshed = createToken(Instant.now().plusSeconds(7200), rsa(keyPair));
        ((TestIDTokenFilter) filter).refreshedToken = refreshed;
        cacheAccount(ADMIN_BASE);
        String token = createToken(Instant.now().minusSeconds(3600), rsa(keyPair));
        sendCookie(token);

        assertNotNull(filter.authenticate(request));
        assertTrue(sessions.isLive(refreshed));

        sessions.end(token);
        assertFalse(sessions.isLive(refreshed));
    }

    /** An account cached for a token on another dataspace is not this one's: neither its admin dataset nor the root's has one, and the token is not authenticated */
    @Test
    public void testAccountCachedOnOtherDataspaceNotAuthenticated()
    {
        cacheAccount(OTHER_ADMIN_BASE);

        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
        assertEquals(2, ((TestIDTokenFilter) filter).accountQueries);
    }

    /** An account in the root admin dataset authenticates the token on another dataspace, as the root's agent, described there */
    @Test
    public void testRootAccountAuthenticatesOnOtherDataspace()
    {
        TestIDTokenFilter testFilter = (TestIDTokenFilter) filter;
        testFilter.stores.put(testFilter.rootService, accountModel(ROOT_AGENT, "Root Agent"));
        noCachedAccount();

        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        IDTokenSecurityContext context = (IDTokenSecurityContext) filter.authenticate(request);
        assertEquals(ROOT_AGENT, context.getAgent().getURI());
        assertEquals("Root Agent", context.getAgent().getProperty(FOAF.name).getString());
        assertEquals(2, testFilter.accountQueries);
    }

    /** An account the dataspace made before accounts moved to root stands: its agent wins, and the root is not asked */
    @Test
    public void testLegacyAccountWinsOverRoot()
    {
        TestIDTokenFilter testFilter = (TestIDTokenFilter) filter;
        testFilter.stores.put(testFilter.localService, accountModel(LEGACY_AGENT, "Legacy Agent"));
        testFilter.stores.put(testFilter.rootService, accountModel(ROOT_AGENT, "Root Agent"));
        noCachedAccount();

        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        IDTokenSecurityContext context = (IDTokenSecurityContext) filter.authenticate(request);
        assertEquals(LEGACY_AGENT, context.getAgent().getURI());
        assertEquals(1, testFilter.accountQueries);
    }

    /** An account in another dataspace's admin dataset is never read: only this dataspace's and the root's are */
    @Test
    public void testOtherDataspaceAccountIgnored()
    {
        TestIDTokenFilter testFilter = (TestIDTokenFilter) filter;
        testFilter.stores.put(mock(com.atomgraph.linkeddatahub.model.Service.class), accountModel(LEGACY_AGENT, "Other Agent"));
        noCachedAccount();

        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
    }

    /** On the root dataspace its admin dataset is the root's, and it is asked once */
    @Test
    public void testRootDataspaceAskedOnce()
    {
        TestIDTokenFilter testFilter = (TestIDTokenFilter) filter;
        testFilter.rootService = testFilter.localService;
        noCachedAccount();

        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
        assertEquals(1, testFilter.accountQueries);
    }

    /** A token signed with a published key, of an issuer no provider is configured with, is no credential */
    @Test
    public void testTokenOfUnconfiguredIssuerNotAuthenticated()
    {
        sendCookie(createToken("https://other.example.com", SUBJECT, Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** A token of a provider whose keys cannot be read leaves the request anonymous instead of failing it */
    @Test
    public void testTokenOfUnreachableProviderNotAuthenticated()
    {
        ((TestIDTokenFilter) filter).unreachable = true;
        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
        verify(system, never()).getRefreshToken(anyString(), anyString());
    }

    /** The account is looked up by the token's issuer and subject together */
    @Test
    public void testAccountLookedUpByIssuerAndSubject()
    {
        noCachedAccount();
        sendCookie(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
        QuerySolutionMap qsm = ((TestIDTokenFilter) filter).lastBindings;
        assertEquals(SUBJECT, qsm.get(SIOC.ID.getLocalName()).asLiteral().getString());
        assertEquals(ISSUER, qsm.get(com.atomgraph.linkeddatahub.vocabulary.LACL.issuer.getLocalName()).asLiteral().getString());
    }

    /** An expired token that cannot be refreshed names the provider that issued it, which the agent signs in with again */
    @Test
    public void testExpiredTokenNamesItsProvider()
    {
        when(system.getRefreshToken(ISSUER, SUBJECT)).thenReturn(null);
        sendCookie(createToken(Instant.now().minusSeconds(3600), rsa(keyPair)));

        LoginTokenExpiredException ex = assertThrows(LoginTokenExpiredException.class, () -> filter.authenticate(request));
        assertEquals("example", ex.getProviderName());
    }

    /** A refresh that answers with a token about another subject does not authenticate */
    @Test
    public void testRefreshedTokenOfOtherSubjectNotAuthenticated()
    {
        ((TestIDTokenFilter) filter).refreshedToken = createToken(ISSUER, "another-subject", Instant.now().plusSeconds(3600), rsa(keyPair));
        sendCookie(createToken(Instant.now().minusSeconds(3600), rsa(keyPair)));

        assertNull(filter.authenticate(request));
    }

    @Test
    public void testCacheKeyPerDataspace()
    {
        DecodedJWT token = JWT.decode(createToken(Instant.now().plusSeconds(3600), rsa(keyPair)));

        assertEquals(IDTokenFilterBase.cacheKey(ADMIN_BASE, token), IDTokenFilterBase.cacheKey(ADMIN_BASE, JWT.decode(token.getToken())));
        assertNotEquals(IDTokenFilterBase.cacheKey(ADMIN_BASE, token), IDTokenFilterBase.cacheKey(OTHER_ADMIN_BASE, token));
    }

    /** The issuer and the subject are separate parts of the key: one cannot run into the other */
    @Test
    public void testCacheKeyIssuerAndSubjectSeparate()
    {
        DecodedJWT token = JWT.decode(JWT.create().withIssuer("https://accounts.example.co").withSubject("m" + SUBJECT).sign(Algorithm.none()));

        assertNotEquals(List.of(ADMIN_BASE.toString(), ISSUER, SUBJECT), IDTokenFilterBase.cacheKey(ADMIN_BASE, token));
    }

    /** The token cache holds the subject's account, of an agent, as the dataspace whose admin base is given read it */
    private void cacheAccount(URI adminBase)
    {
        Model agentModel = ModelFactory.createDefaultModel();
        agentModel.createResource("https://admin.localhost:4443/acl/users/account/#this").
            addLiteral(SIOC.ID, SUBJECT).
            addProperty(SIOC.ACCOUNT_OF, agentModel.createResource("https://admin.localhost:4443/acl/agents/agent/#this"));
        ExpiringMap<List<String>, Model> oidcModelCache = ExpiringMap.builder().variableExpiration().build();
        oidcModelCache.put(List.of(adminBase.toString(), ISSUER, SUBJECT), agentModel);
        when(system.getOIDCModelCache()).thenReturn(oidcModelCache);
    }

    /** The token cache holds nothing, so the account is looked up in the admin datasets */
    private void noCachedAccount()
    {
        when(system.getOIDCModelCache()).thenReturn(ExpiringMap.builder().variableExpiration().build());
    }

    /** What userAccountQuery describes for the subject in an admin dataset: its account, of the given agent with a name */
    private static Model accountModel(String agentURI, String name)
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource(agentURI + "-account").
            addLiteral(SIOC.ID, SUBJECT).
            addProperty(SIOC.ACCOUNT_OF, model.createResource(agentURI).addLiteral(FOAF.name, name));
        return model;
    }

    /** Sends the token as the cookie of a login in force */
    private void sendCookie(String token)
    {
        try
        {
            sessions.start(token);
        }
        catch (IOException ex)
        {
            throw new IllegalStateException(ex);
        }
        sendCookieOfNoSession(token);
    }

    /** Sends the token as a cookie, without a login having been made with it */
    private void sendCookieOfNoSession(String token)
    {
        when(request.getCookies()).thenReturn(Map.of(IDTokenFilterBase.COOKIE_NAME, new Cookie.Builder(IDTokenFilterBase.COOKIE_NAME).value(token).build()));
    }

    private static Algorithm rsa(KeyPair signingKeyPair)
    {
        return Algorithm.RSA256((RSAPublicKey) signingKeyPair.getPublic(), (RSAPrivateKey) signingKeyPair.getPrivate());
    }

    private static String createToken(Instant expiresAt, Algorithm algorithm)
    {
        return createToken(ISSUER, SUBJECT, expiresAt, algorithm);
    }

    private static String createToken(String issuer, String subject, Instant expiresAt, Algorithm algorithm)
    {
        return JWT.create().
            withKeyId(KID).
            withIssuer(issuer).
            withAudience(CLIENT_ID).
            withSubject(subject).
            withExpiresAt(expiresAt).
            sign(algorithm);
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

    /** A provider whose endpoints are fixed and whose system is the mock; the token endpoint is never reachable, and
     * each admin dataset holds what {@link #stores} gives it, none by default */
    private static class TestIDTokenFilter extends IDTokenFilterBase
    {

        private final com.atomgraph.linkeddatahub.Application system;
        private final AdminDataspace adminDataspace;
        private String refreshedToken;
        private boolean unreachable; // the provider's discovery document cannot be read
        private int accountQueries;
        private QuerySolutionMap lastBindings;
        private final com.atomgraph.linkeddatahub.model.Service localService = mock(com.atomgraph.linkeddatahub.model.Service.class);
        private com.atomgraph.linkeddatahub.model.Service rootService = mock(com.atomgraph.linkeddatahub.model.Service.class);
        private final Map<com.atomgraph.linkeddatahub.model.Service, Model> stores = new HashMap<>();

        TestIDTokenFilter(com.atomgraph.linkeddatahub.Application system, AdminDataspace adminDataspace)
        {
            this.system = system;
            this.adminDataspace = adminDataspace;
        }

        @Override
        public com.atomgraph.linkeddatahub.Application getSystem()
        {
            return system;
        }

        @Override
        public AdminDataspace getAdminDataspace()
        {
            return adminDataspace;
        }

        @Override
        protected com.atomgraph.linkeddatahub.model.Service getAgentService()
        {
            return localService;
        }

        @Override
        protected com.atomgraph.linkeddatahub.model.Service getRootAgentService()
        {
            return rootService;
        }

        @Override
        public ParameterizedSparqlString getUserAccountQuery()
        {
            return null;
        }

        @Override
        protected Model loadModel(ParameterizedSparqlString pss, QuerySolutionMap qsm, com.atomgraph.linkeddatahub.model.Service service)
        {
            accountQueries++;
            lastBindings = qsm;
            return stores.getOrDefault(service, ModelFactory.createDefaultModel());
        }

        @Override
        public DecodedJWT refreshIDToken(LoginProvider provider, String refreshToken)
        {
            if (refreshedToken == null) throw new IllegalStateException("No refresh expected");
            return JWT.decode(refreshedToken);
        }

        @Override
        protected LoginProviderMetadata getMetadata(LoginProvider provider)
        {
            if (unreachable) throw new IllegalStateException("The discovery document cannot be read");
            return super.getMetadata(provider);
        }

        @Override
        protected Optional<LoginProvider> getProvider(String issuer)
        {
            return Optional.of(PROVIDER).filter(provider -> provider.isIssuer(issuer));
        }

    }

}
