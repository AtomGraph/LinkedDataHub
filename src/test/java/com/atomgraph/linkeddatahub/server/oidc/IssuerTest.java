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
package com.atomgraph.linkeddatahub.server.oidc;

import com.atomgraph.linkeddatahub.server.util.Sessions;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.jwk.Curve;
import com.nimbusds.jose.jwk.ECKey;
import com.nimbusds.jose.jwk.JWKSet;
import com.nimbusds.jose.jwk.gen.ECKeyGenerator;
import com.nimbusds.jwt.SignedJWT;
import com.nimbusds.oauth2.sdk.dpop.DefaultDPoPProofFactory;
import com.nimbusds.oauth2.sdk.dpop.JWKThumbprintConfirmation;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DPoPIssuer;
import com.nimbusds.oauth2.sdk.dpop.verifiers.InvalidDPoPProofException;
import com.nimbusds.oauth2.sdk.pkce.CodeChallenge;
import com.nimbusds.oauth2.sdk.pkce.CodeChallengeMethod;
import com.nimbusds.oauth2.sdk.pkce.CodeVerifier;
import com.nimbusds.oauth2.sdk.token.DPoPAccessToken;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Duration;
import java.util.Set;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.*;

/**
 * The Solid-OIDC provider's grants and tokens, and their verification by a resource server.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class IssuerTest
{

    private static final URI ISSUER = URI.create("https://localhost:4443/");
    private static final String WEBID = "https://admin.localhost:4443/acl/agents/owner/#this";
    private static final String CLIENT = "https://other.localhost:4443/oidc/client";
    private static final URI REDIRECT = URI.create("https://other.localhost:4443/static/com/atomgraph/linkeddatahub/oidc/callback.html");
    private static final URI DOCUMENT = URI.create("https://remote.localhost:4443/some/document/");
    private static final Set<String> SCOPE = Set.of("openid", "webid", "offline_access");

    @TempDir Path dir;

    private Sessions sessions;
    private Issuer issuer;
    private ECKey pageKey;
    private DefaultDPoPProofFactory proofs;

    @BeforeEach
    public void setUp() throws Exception
    {
        sessions = new Sessions(null, Duration.ofDays(7), Clock.systemUTC());
        issuer = new Issuer(ISSUER, dir.resolve("key.json"), dir.resolve("consents"), sessions, Clock.systemUTC());
        pageKey = new ECKeyGenerator(Curve.P_256).generate();
        proofs = new DefaultDPoPProofFactory(pageKey, JWSAlgorithm.ES256);
    }

    /** A verifier that reads the issuer's keys from it, not over HTTP */
    private TokenVerifier verifier(JWKSet keys)
    {
        return new TokenVerifier(null, null, Clock.systemUTC())
        {
            @Override
            protected JWKSet readKeys(String issuerString)
            {
                return keys;
            }
        };
    }

    private String jkt() throws Exception
    {
        return JWKThumbprintConfirmation.of(pageKey.toPublicJWK()).getValue().toString();
    }

    @Test
    public void testCodeIsSpentByItsFirstRedemption()
    {
        String code = issuer.issueCode(new Issuer.Grant(WEBID, CLIENT, REDIRECT, "challenge", "nonce", SCOPE, null));

        assertNotNull(issuer.redeemCode(code));
        assertNull(issuer.redeemCode(code));
        assertNull(issuer.redeemCode("not-a-code"));
    }

    @Test
    public void testCodeVerifierMatchesItsChallengeOnly()
    {
        CodeVerifier verifier = new CodeVerifier();
        String challenge = CodeChallenge.compute(CodeChallengeMethod.S256, verifier).getValue();

        assertTrue(Issuer.isCodeVerifier(challenge, verifier.getValue()));
        assertFalse(Issuer.isCodeVerifier(challenge, new CodeVerifier().getValue()));
        assertFalse(Issuer.isCodeVerifier(challenge, "short"));
        assertFalse(Issuer.isCodeVerifier(challenge, null));
    }

    @Test
    public void testScopeMustIncludeOpenIDAndWebID()
    {
        assertTrue(Issuer.isAcceptableScope(Set.of("openid", "webid")));
        assertTrue(Issuer.isAcceptableScope(SCOPE));
        assertFalse(Issuer.isAcceptableScope(Set.of("openid")));
        assertFalse(Issuer.isAcceptableScope(Set.of("openid", "webid", "email")));
    }

    @Test
    public void testTokenEndpointProofNamesTheEndpoint() throws Exception
    {
        SignedJWT proof = proofs.createDPoPJWT("POST", issuer.getTokenEndpoint());
        assertEquals(jkt(), issuer.getDPoPVerifier().verify(new DPoPIssuer(CLIENT), proof).getValue().toString());

        SignedJWT elsewhere = proofs.createDPoPJWT("POST", URI.create("https://evil.example/token"));
        assertThrows(InvalidDPoPProofException.class, () -> issuer.getDPoPVerifier().verify(new DPoPIssuer(CLIENT), elsewhere));
        // and a proof is used once
        assertThrows(InvalidDPoPProofException.class, () -> issuer.getDPoPVerifier().verify(new DPoPIssuer(CLIENT), proof));
    }

    @Test
    public void testAccessTokenAuthenticatesItsWebIDWithItsKey() throws Exception
    {
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        SignedJWT proof = proofs.createDPoPJWT("PATCH", DOCUMENT, new DPoPAccessToken(tokens.accessToken()));

        TokenVerifier.Verified verified = verifier(issuer.getPublicJWKSet()).verify("PATCH", DOCUMENT, tokens.accessToken(), proof.serialize());
        assertEquals(WEBID, verified.webid());
        assertEquals(ISSUER.toString(), verified.issuer());
        assertEquals(CLIENT, verified.clientId());
    }

    @Test
    public void testAccessTokenIsRefusedWithAnotherKeysProof() throws Exception
    {
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        DefaultDPoPProofFactory other = new DefaultDPoPProofFactory(new ECKeyGenerator(Curve.P_256).generate(), JWSAlgorithm.ES256);
        SignedJWT proof = other.createDPoPJWT("GET", DOCUMENT, new DPoPAccessToken(tokens.accessToken()));

        assertThrows(TokenVerifier.InvalidTokenException.class, () -> verifier(issuer.getPublicJWKSet()).verify("GET", DOCUMENT, tokens.accessToken(), proof.serialize()));
    }

    @Test
    public void testAccessTokenIsRefusedForAnotherRequest() throws Exception
    {
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        SignedJWT proof = proofs.createDPoPJWT("GET", DOCUMENT, new DPoPAccessToken(tokens.accessToken()));
        TokenVerifier verifier = verifier(issuer.getPublicJWKSet());

        assertThrows(TokenVerifier.InvalidTokenException.class, () -> verifier.verify("DELETE", DOCUMENT, tokens.accessToken(), proof.serialize()));
        assertThrows(TokenVerifier.InvalidTokenException.class, () -> verifier.verify("GET", URI.create("https://remote.localhost:4443/other/"), tokens.accessToken(), proof.serialize()));
    }

    @Test
    public void testReplayedProofIsRefused() throws Exception
    {
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        SignedJWT proof = proofs.createDPoPJWT("GET", DOCUMENT, new DPoPAccessToken(tokens.accessToken()));
        TokenVerifier verifier = verifier(issuer.getPublicJWKSet());

        verifier.verify("GET", DOCUMENT, tokens.accessToken(), proof.serialize());
        assertThrows(TokenVerifier.InvalidTokenException.class, () -> verifier.verify("GET", DOCUMENT, tokens.accessToken(), proof.serialize()));
    }

    @Test
    public void testTokenOfAnotherIssuersKeyIsRefused() throws Exception
    {
        Issuer impostor = new Issuer(ISSUER, null, null, sessions, Clock.systemUTC()); // same issuer name, another key
        Issuer.Tokens tokens = impostor.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        SignedJWT proof = proofs.createDPoPJWT("GET", DOCUMENT, new DPoPAccessToken(tokens.accessToken()));

        assertThrows(TokenVerifier.InvalidTokenException.class, () -> verifier(issuer.getPublicJWKSet()).verify("GET", DOCUMENT, tokens.accessToken(), proof.serialize()));
    }

    @Test
    public void testRefreshTokenIsBoundToClientAndKeyAndRotates() throws Exception
    {
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        assertNotNull(tokens.refreshToken());

        assertNull(issuer.redeemRefreshToken(tokens.refreshToken(), "https://evil.example/oidc/client", jkt())); // spent by the attempt
        Issuer.Tokens second = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        assertNull(issuer.redeemRefreshToken(second.refreshToken(), CLIENT, "another-key"));
        Issuer.Tokens third = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);
        assertNotNull(issuer.redeemRefreshToken(third.refreshToken(), CLIENT, jkt()));
        assertNull(issuer.redeemRefreshToken(third.refreshToken(), CLIENT, jkt()));
    }

    @Test
    public void testNoRefreshTokenWithoutOfflineAccess() throws Exception
    {
        assertNull(issuer.issueTokens(WEBID, CLIENT, "nonce", Set.of("openid", "webid"), jkt(), null).refreshToken());
    }

    @Test
    public void testGrantEndsWithItsLoginSession() throws Exception
    {
        String loginToken = "header.payload.signature";
        sessions.start(loginToken);
        String session = sessions.session(loginToken);
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), session);
        assertTrue(issuer.isLive(session));

        sessions.end(loginToken);
        assertFalse(issuer.isLive(session));
        assertNull(issuer.redeemRefreshToken(tokens.refreshToken(), CLIENT, jkt()));
    }

    @Test
    public void testInteractionIsTheSameAgentsOnce()
    {
        String id = issuer.startInteraction(new Issuer.Interaction(WEBID, CLIENT, REDIRECT, "challenge", "nonce", SCOPE, "state", null, issuer.interactionExpiry()));

        assertNull(issuer.takeInteraction(id, "https://evil.example/#me"));
        assertNotNull(issuer.takeInteraction(id, WEBID)); // another agent's attempt left it to its own agent
        assertNull(issuer.takeInteraction(id, WEBID));
    }

    @Test
    public void testKeyAndConsentsOutliveARestart() throws Exception
    {
        issuer.consent(WEBID, CLIENT);
        Issuer.Tokens tokens = issuer.issueTokens(WEBID, CLIENT, "nonce", SCOPE, jkt(), null);

        Issuer restarted = new Issuer(ISSUER, dir.resolve("key.json"), dir.resolve("consents"), sessions, Clock.systemUTC());
        assertTrue(restarted.hasConsent(WEBID, CLIENT));
        assertFalse(restarted.hasConsent(WEBID, "https://evil.example/oidc/client"));
        SignedJWT proof = proofs.createDPoPJWT("GET", DOCUMENT, new DPoPAccessToken(tokens.accessToken()));
        assertEquals(WEBID, verifier(restarted.getPublicJWKSet()).verify("GET", DOCUMENT, tokens.accessToken(), proof.serialize()).webid());
        assertFalse(Files.readString(dir.resolve("key.json")).isEmpty());
        assertFalse(restarted.getPublicJWKSet().getKeys().get(0).isPrivate());
    }

}
