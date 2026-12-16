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
import com.nimbusds.jose.JOSEException;
import com.nimbusds.jose.JOSEObjectType;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.ECDSASigner;
import com.nimbusds.jose.jwk.Curve;
import com.nimbusds.jose.jwk.ECKey;
import com.nimbusds.jose.jwk.JWKSet;
import com.nimbusds.jose.jwk.KeyUse;
import com.nimbusds.jose.jwk.gen.ECKeyGenerator;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DPoPTokenRequestVerifier;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DefaultDPoPSingleUseChecker;
import com.nimbusds.oauth2.sdk.pkce.CodeChallenge;
import com.nimbusds.oauth2.sdk.pkce.CodeChallengeMethod;
import com.nimbusds.oauth2.sdk.pkce.CodeVerifier;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.math.BigInteger;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.text.ParseException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The Solid-OIDC provider of this deployment: it issues tokens for the agents whose WebID names it as their
 * <code>solid:oidcIssuer</code>, which are the agents this deployment's root admin dataspace holds.
 * <p>
 * It authenticates nobody itself: the authorization endpoint finds the agent the request is already authenticated as,
 * by a client certificate or by a Google or ORCID login's session. What it adds is that the agent can then present
 * itself on any origin, as its own WebID, by a token a page holds: on this deployment's other dataspaces, whose cookies
 * the login did not set, and on other instances and Solid servers, which share nothing with this one.
 * <p>
 * Every token is sender-constrained (DPoP): an access token names the key whose proofs must come with it, and so does
 * a refresh token, so a copy of either is useless without the key, which the page cannot export. A grant made in a
 * login's session lasts only as long as that session: logging out of it ends every page's refresh too.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://solidproject.org/TR/solid-oidc">Solid-OIDC</a>
 */
public class Issuer
{

    private static final Logger log = LoggerFactory.getLogger(Issuer.class);

    /** How long an authorization code can be redeemed */
    public static final Duration CODE_TTL = Duration.ofSeconds(60);
    /** How long a consent screen waits for its answer */
    public static final Duration INTERACTION_TTL = Duration.ofMinutes(10);
    /** How long an access token and an ID token are valid */
    public static final Duration TOKEN_TTL = Duration.ofMinutes(10);
    /** How far a DPoP proof's issue time may be from the clock, in seconds */
    public static final long MAX_CLOCK_SKEW = 60;
    /** The JWS algorithms a DPoP proof may be signed with */
    public static final Set<JWSAlgorithm> DPOP_ALGORITHMS = Set.of(JWSAlgorithm.ES256, JWSAlgorithm.ES384, JWSAlgorithm.PS256, JWSAlgorithm.RS256);
    /** The audience every access token carries, as Solid-OIDC requires */
    public static final String AUDIENCE = "solid";
    /** The scopes this provider grants */
    public static final Set<String> SCOPES = Set.of("openid", "webid", "offline_access");

    /** What an authorization code was issued for */
    public record Grant(String webid, String clientId, URI redirectUri, String codeChallenge, String nonce, Set<String> scope, String session) { }
    /** What a refresh token was issued for, bound to the key of the page it was issued to */
    public record RefreshGrant(String webid, String clientId, String jkt, Set<String> scope, String session, Instant expires) { }
    /** An authorization request waiting for the agent's consent */
    public record Interaction(String webid, String clientId, URI redirectUri, String codeChallenge, String nonce, Set<String> scope, String state, String session, Instant expires) { }
    /** The tokens a token request is answered with */
    public record Tokens(String accessToken, String idToken, String refreshToken, Set<String> scope) { }

    private record Code(Grant grant, Instant expires) { }

    private final URI issuer;
    private final ECKey key;
    private final Sessions sessions;
    private final Duration refreshMaxAge;
    private final Clock clock;
    private final Path consentsFile;
    private final SecureRandom random = new SecureRandom();
    private final Map<String, Code> codes = new ConcurrentHashMap<>();
    private final Map<String, Interaction> interactions = new ConcurrentHashMap<>();
    private final Map<String, RefreshGrant> refreshTokens = new ConcurrentHashMap<>();
    private final Map<String, Instant> consents = new ConcurrentHashMap<>();
    private final DefaultDPoPSingleUseChecker singleUseChecker = new DefaultDPoPSingleUseChecker(MAX_CLOCK_SKEW * 2, MAX_CLOCK_SKEW * 2);
    private final DPoPTokenRequestVerifier dpopVerifier;

    /**
     * Constructs the provider.
     *
     * @param issuer the issuer identifier: the root dataspace's base URI
     * @param keyFile file that holds the signing key, generated there if absent; null keeps a key for this run only
     * @param consentsFile file that keeps the consents agents gave, so they outlive a restart; null keeps them for this run only
     * @param sessions the logins in force, which the grants made in them last only as long as
     * @param clock clock
     * @throws IOException if the key or the consents cannot be read or stored
     */
    public Issuer(URI issuer, Path keyFile, Path consentsFile, Sessions sessions, Clock clock) throws IOException
    {
        if (issuer == null) throw new IllegalArgumentException("Issuer URI cannot be null");
        if (sessions == null) throw new IllegalArgumentException("Sessions cannot be null");
        if (clock == null) throw new IllegalArgumentException("Clock cannot be null");

        this.issuer = issuer;
        this.sessions = sessions;
        this.refreshMaxAge = sessions.getMaxAge();
        this.clock = clock;
        this.consentsFile = consentsFile;
        this.key = loadKey(keyFile);
        this.dpopVerifier = new DPoPTokenRequestVerifier(DPOP_ALGORITHMS, getTokenEndpoint(), MAX_CLOCK_SKEW, singleUseChecker);

        if (consentsFile != null && Files.exists(consentsFile))
        {
            Properties stored = new Properties();
            try (InputStream in = Files.newInputStream(consentsFile))
            {
                stored.load(in);
            }
            stored.forEach((digest, given) -> consents.put((String)digest, Instant.ofEpochSecond(Long.parseLong((String)given))));
        }
    }

    /**
     * Reads the signing key from its file, or generates one and stores it there.
     *
     * @param keyFile key file or null
     * @return EC P-256 key
     * @throws IOException if the file cannot be read or written
     */
    private static ECKey loadKey(Path keyFile) throws IOException
    {
        try
        {
            if (keyFile != null && Files.exists(keyFile)) return ECKey.parse(Files.readString(keyFile, StandardCharsets.UTF_8));

            ECKey generated = new ECKeyGenerator(Curve.P_256).
                keyID(UUID.randomUUID().toString()).
                keyUse(KeyUse.SIGNATURE).
                algorithm(JWSAlgorithm.ES256).
                generate();
            if (keyFile != null)
            {
                Path temp = Files.createTempFile(keyFile.toAbsolutePath().getParent(), keyFile.getFileName().toString(), null);
                try
                {
                    Files.setPosixFilePermissions(temp, PosixFilePermissions.fromString("rw-------"));
                }
                catch (UnsupportedOperationException ex)
                {
                    // not a POSIX file system
                }
                Files.writeString(temp, generated.toJSONString(), StandardCharsets.UTF_8);
                Files.move(temp, keyFile, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            }
            else if (log.isWarnEnabled()) log.warn("No file configured for the Solid-OIDC signing key: tokens issued now will not verify after a restart");

            return generated;
        }
        catch (ParseException | JOSEException ex)
        {
            throw new IOException("Could not read or generate the Solid-OIDC signing key", ex);
        }
    }

    /**
     * Returns the issuer identifier.
     *
     * @return issuer URI
     */
    public URI getIssuer()
    {
        return issuer;
    }

    /**
     * Returns the authorization endpoint.
     *
     * @return endpoint URI
     */
    public URI getAuthorizationEndpoint()
    {
        return issuer.resolve(Paths.AUTHORIZE);
    }

    /**
     * Returns the token endpoint, which DPoP proofs sent to it must name.
     *
     * @return endpoint URI
     */
    public URI getTokenEndpoint()
    {
        return issuer.resolve(Paths.TOKEN);
    }

    /**
     * Returns the JWKS endpoint.
     *
     * @return endpoint URI
     */
    public URI getJWKSEndpoint()
    {
        return issuer.resolve(Paths.JWKS);
    }

    /**
     * Returns the keys the tokens can be verified with.
     *
     * @return the public key set
     */
    public JWKSet getPublicJWKSet()
    {
        return new JWKSet(key.toPublicJWK());
    }

    /**
     * Returns the verifier of the DPoP proofs the token endpoint receives.
     *
     * @return verifier
     */
    public DPoPTokenRequestVerifier getDPoPVerifier()
    {
        return dpopVerifier;
    }

    /**
     * Tells whether every scope requested is one this provider grants, and the ones Solid-OIDC requires are there.
     *
     * @param scope requested scope
     * @return true if acceptable
     */
    public static boolean isAcceptableScope(Set<String> scope)
    {
        return scope.contains("openid") && scope.contains("webid") && SCOPES.containsAll(scope);
    }

    /**
     * Issues an authorization code. It is redeemed once, within {@link #CODE_TTL}.
     *
     * @param grant what the code grants
     * @return the code
     */
    public String issueCode(Grant grant)
    {
        Instant now = clock.instant();
        codes.values().removeIf(code -> !now.isBefore(code.expires())); // codes never redeemed

        String code = randomString();
        codes.put(code, new Code(grant, now.plus(CODE_TTL)));
        return code;
    }

    /**
     * Redeems an authorization code: the grant it was issued for, if it is known, not redeemed yet and not expired.
     * A code is spent by the attempt, whether or not the rest of the request checks out.
     *
     * @param code the code
     * @return the grant, or null
     */
    public Grant redeemCode(String code)
    {
        if (code == null) return null;

        Code issued = codes.remove(code);
        if (issued == null || !clock.instant().isBefore(issued.expires())) return null;
        return issued.grant();
    }

    /**
     * Tells whether a PKCE code verifier is the one the challenge was computed from (S256 only).
     *
     * @param challenge the challenge the authorization request carried
     * @param verifier the verifier the token request carries
     * @return true if it matches
     */
    public static boolean isCodeVerifier(String challenge, String verifier)
    {
        if (challenge == null || verifier == null) return false;

        try
        {
            CodeChallenge computed = CodeChallenge.compute(CodeChallengeMethod.S256, new CodeVerifier(verifier));
            return MessageDigest.isEqual(computed.getValue().getBytes(StandardCharsets.US_ASCII), challenge.getBytes(StandardCharsets.US_ASCII));
        }
        catch (IllegalArgumentException ex) // a verifier of the wrong length or alphabet
        {
            return false;
        }
    }

    /**
     * Remembers an authorization request that waits for the agent's consent.
     *
     * @param interaction the request
     * @return the identifier the consent screen answers with
     */
    public String startInteraction(Interaction interaction)
    {
        Instant now = clock.instant();
        interactions.values().removeIf(waiting -> !now.isBefore(waiting.expires()));

        String id = randomString();
        interactions.put(id, interaction);
        return id;
    }

    /**
     * Takes the authorization request a consent screen answers, if the same agent answers it in time.
     *
     * @param id the identifier the screen was given
     * @param webid the agent who answers
     * @return the request, or null
     */
    public Interaction takeInteraction(String id, String webid)
    {
        if (id == null || webid == null) return null;

        Interaction interaction = interactions.get(id);
        if (interaction == null || !webid.equals(interaction.webid())) return null; // another agent's screen is left alone
        if (!interactions.remove(id, interaction) || !clock.instant().isBefore(interaction.expires())) return null;
        return interaction;
    }

    /**
     * Returns when a consent screen started now expires.
     *
     * @return instant
     */
    public Instant interactionExpiry()
    {
        return clock.instant().plus(INTERACTION_TTL);
    }

    /**
     * Tells whether the agent has let the client act for it.
     *
     * @param webid the agent
     * @param clientId the client
     * @return true if consented
     */
    public boolean hasConsent(String webid, String clientId)
    {
        return consents.containsKey(consentKey(webid, clientId));
    }

    /**
     * Records that the agent lets the client act for it.
     *
     * @param webid the agent
     * @param clientId the client
     * @throws IOException if the consents cannot be stored
     */
    public void consent(String webid, String clientId) throws IOException
    {
        consents.put(consentKey(webid, clientId), clock.instant());
        storeConsents();
    }

    private static String consentKey(String webid, String clientId)
    {
        return Sessions.digest(webid + "\n" + clientId);
    }

    private synchronized void storeConsents() throws IOException
    {
        if (consentsFile == null) return;

        Properties stored = new Properties();
        consents.forEach((digest, given) -> stored.setProperty(digest, Long.toString(given.getEpochSecond())));
        Path temp = Files.createTempFile(consentsFile.toAbsolutePath().getParent(), consentsFile.getFileName().toString(), null);
        try (OutputStream out = Files.newOutputStream(temp))
        {
            stored.store(out, null);
        }
        Files.move(temp, consentsFile, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    }

    /**
     * Tells whether a grant is still in force: one made in a login's session lasts as long as the session.
     * A grant made for an agent authenticated by its certificate has no session to end, and lasts until it expires.
     *
     * @param session the session the grant was made in, or null
     * @return true if in force
     */
    public boolean isLive(String session)
    {
        return session == null || sessions.isLiveSession(session);
    }

    /**
     * Issues the tokens for a grant.
     *
     * @param webid the agent
     * @param clientId the client
     * @param nonce the nonce of the authorization request, or null on a refresh
     * @param scope the scope granted
     * @param jkt the thumbprint of the key the client's DPoP proofs are signed with
     * @param session the session the grant was made in, or null
     * @return the tokens
     * @throws JOSEException if a token cannot be signed
     */
    public Tokens issueTokens(String webid, String clientId, String nonce, Set<String> scope, String jkt, String session) throws JOSEException
    {
        Instant now = clock.instant();
        String refreshToken = null;
        if (scope.contains("offline_access"))
        {
            refreshTokens.values().removeIf(grant -> !now.isBefore(grant.expires()));
            refreshToken = randomString();
            refreshTokens.put(Sessions.digest(refreshToken), new RefreshGrant(webid, clientId, jkt, scope, session, now.plus(refreshMaxAge)));
        }

        return new Tokens(accessToken(webid, clientId, jkt, scope, now), idToken(webid, clientId, nonce, now), refreshToken, scope);
    }

    /**
     * Redeems a refresh token: the grant it was issued for, if it is known, not expired, still in force, and presented
     * by the client it was issued to with a proof of the same key. The token is spent: a refresh issues a new one.
     *
     * @param refreshToken the token
     * @param clientId the client that presents it
     * @param jkt the thumbprint of the key the request's DPoP proof is signed with
     * @return the grant, or null
     */
    public RefreshGrant redeemRefreshToken(String refreshToken, String clientId, String jkt)
    {
        if (refreshToken == null) return null;

        RefreshGrant grant = refreshTokens.remove(Sessions.digest(refreshToken));
        if (grant == null || !clock.instant().isBefore(grant.expires()) || !isLive(grant.session())) return null;
        if (!grant.clientId().equals(clientId) || !grant.jkt().equals(jkt)) return null;
        return grant;
    }

    private String accessToken(String webid, String clientId, String jkt, Set<String> scope, Instant now) throws JOSEException
    {
        JWTClaimsSet claims = new JWTClaimsSet.Builder().
            issuer(issuerString()).
            subject(webid).
            audience(List.of(AUDIENCE, clientId)).
            issueTime(Date.from(now)).
            expirationTime(Date.from(now.plus(TOKEN_TTL))).
            jwtID(UUID.randomUUID().toString()).
            claim("webid", webid).
            claim("client_id", clientId).
            claim("azp", clientId).
            claim("scope", String.join(" ", scope)).
            claim("cnf", Map.of("jkt", jkt)).
            build();

        return sign(claims, new JOSEObjectType("at+jwt"));
    }

    private String idToken(String webid, String clientId, String nonce, Instant now) throws JOSEException
    {
        JWTClaimsSet.Builder claims = new JWTClaimsSet.Builder().
            issuer(issuerString()).
            subject(webid).
            audience(clientId).
            issueTime(Date.from(now)).
            expirationTime(Date.from(now.plus(TOKEN_TTL))).
            jwtID(UUID.randomUUID().toString()).
            claim("webid", webid).
            claim("azp", clientId);
        if (nonce != null) claims.claim("nonce", nonce);

        return sign(claims.build(), JOSEObjectType.JWT);
    }

    private String sign(JWTClaimsSet claims, JOSEObjectType type) throws JOSEException
    {
        SignedJWT jwt = new SignedJWT(new JWSHeader.Builder(JWSAlgorithm.ES256).keyID(key.getKeyID()).type(type).build(), claims);
        jwt.sign(new ECDSASigner(key));
        return jwt.serialize();
    }

    /**
     * Returns the issuer identifier as tokens carry it.
     *
     * @return issuer string
     */
    public String issuerString()
    {
        return issuer.toString();
    }

    private String randomString()
    {
        return new BigInteger(256, random).toString(32);
    }

}
