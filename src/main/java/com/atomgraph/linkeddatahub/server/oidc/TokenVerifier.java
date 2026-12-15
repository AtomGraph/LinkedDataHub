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

import com.atomgraph.linkeddatahub.server.util.URLValidator;
import com.nimbusds.jose.JOSEException;
import com.nimbusds.jose.JWSVerifier;
import com.nimbusds.jose.crypto.factories.DefaultJWSVerifierFactory;
import com.nimbusds.jose.jwk.AsymmetricJWK;
import com.nimbusds.jose.jwk.JWK;
import com.nimbusds.jose.jwk.JWKSet;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import com.nimbusds.oauth2.sdk.dpop.JWKThumbprintConfirmation;
import com.nimbusds.oauth2.sdk.dpop.verifiers.AccessTokenValidationException;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DPoPIssuer;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DPoPProtectedResourceRequestVerifier;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DefaultDPoPSingleUseChecker;
import com.nimbusds.oauth2.sdk.dpop.verifiers.InvalidDPoPProofException;
import com.nimbusds.oauth2.sdk.token.DPoPAccessToken;
import jakarta.json.JsonObject;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.text.ParseException;
import java.time.Clock;
import java.util.Date;
import java.util.List;
import java.util.concurrent.TimeUnit;
import net.jodah.expiringmap.ExpiringMap;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Verifies a Solid-OIDC access token and the DPoP proof that comes with it, whichever provider issued it: this
 * deployment's, another instance's, or any Solid provider's. The provider is found from the token's issuer by OpenID
 * discovery, and its keys are cached. Whether the agent trusts that provider is not decided here: the WebID profile says
 * so, which the authentication filter reads.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class TokenVerifier
{

    private static final Logger log = LoggerFactory.getLogger(TokenVerifier.class);

    /** The issuer's verified claims a request is authenticated by */
    public record Verified(String webid, String issuer, String clientId) { }

    /** A token or proof that does not verify */
    public static class InvalidTokenException extends Exception
    {
        /**
         * Constructs the exception.
         *
         * @param message what failed
         */
        public InvalidTokenException(String message)
        {
            super(message);
        }

        /**
         * Constructs the exception.
         *
         * @param message what failed
         * @param cause the cause
         */
        public InvalidTokenException(String message, Throwable cause)
        {
            super(message, cause);
        }
    }

    private final Client client;
    private final URLValidator urlValidator;
    private final Clock clock;
    private final ExpiringMap<String, JWKSet> keys = ExpiringMap.builder().expiration(1, TimeUnit.HOURS).maxSize(1000).build();
    private final DefaultDPoPSingleUseChecker singleUseChecker = new DefaultDPoPSingleUseChecker(Issuer.MAX_CLOCK_SKEW * 2, Issuer.MAX_CLOCK_SKEW * 2);
    private final DPoPProtectedResourceRequestVerifier dpopVerifier = new DPoPProtectedResourceRequestVerifier(Issuer.DPOP_ALGORITHMS, Issuer.MAX_CLOCK_SKEW, singleUseChecker);

    /**
     * Constructs the verifier.
     *
     * @param client HTTP client without a client certificate, which reads the providers' configurations and keys
     * @param urlValidator validator of every URL the verifier reads, which a token names
     * @param clock clock
     */
    public TokenVerifier(Client client, URLValidator urlValidator, Clock clock)
    {
        this.client = client;
        this.urlValidator = urlValidator;
        this.clock = clock;
    }

    /**
     * Verifies an access token and its proof for a request.
     *
     * @param method the request method
     * @param uri the request URI as the client addressed it, without query and fragment
     * @param accessToken the access token
     * @param proof the DPoP proof
     * @return the verified claims
     * @throws InvalidTokenException if anything does not verify
     */
    public Verified verify(String method, URI uri, String accessToken, String proof) throws InvalidTokenException
    {
        if (accessToken == null || proof == null) throw new InvalidTokenException("A DPoP-bound access token comes with a DPoP proof");

        try
        {
            SignedJWT token = SignedJWT.parse(accessToken);
            JWTClaimsSet claims = token.getJWTClaimsSet();

            String issuer = claims.getIssuer();
            if (issuer == null) throw new InvalidTokenException("The access token names no issuer");
            Object webid = claims.getClaim("webid");
            if (!(webid instanceof String)) throw new InvalidTokenException("The access token names no WebID");
            if (claims.getAudience() == null || !claims.getAudience().contains(Issuer.AUDIENCE)) throw new InvalidTokenException("The access token is not for Solid resource servers");
            Date now = Date.from(clock.instant());
            if (claims.getExpirationTime() == null || !now.before(new Date(claims.getExpirationTime().getTime() + Issuer.MAX_CLOCK_SKEW * 1000)))
                throw new InvalidTokenException("The access token has expired");

            if (!isSignedByIssuer(token, issuer)) throw new InvalidTokenException("The access token is not signed by its issuer");

            JWKThumbprintConfirmation cnf = JWKThumbprintConfirmation.parse(claims);
            if (cnf == null) throw new InvalidTokenException("The access token is not bound to a key");
            dpopVerifier.verify(method, uri, new DPoPIssuer(issuer), SignedJWT.parse(proof), new DPoPAccessToken(accessToken), cnf);

            Object clientId = claims.getClaim("client_id");
            return new Verified((String)webid, issuer, clientId instanceof String ? (String)clientId : null);
        }
        catch (ParseException ex)
        {
            throw new InvalidTokenException("The access token or the proof is not a signed JWT", ex);
        }
        catch (InvalidDPoPProofException | AccessTokenValidationException ex)
        {
            throw new InvalidTokenException("The DPoP proof does not verify: " + ex.getMessage(), ex);
        }
        catch (JOSEException ex)
        {
            throw new InvalidTokenException("The access token or the proof cannot be verified", ex);
        }
    }

    /**
     * Tells whether the token is signed by a key of the issuer. The keys are read again once if none matches, as a
     * provider may have rotated them.
     *
     * @param token the token
     * @param issuer the issuer the token names
     * @return true if signed by one of its keys
     * @throws InvalidTokenException if the issuer's keys cannot be read
     * @throws JOSEException if the signature cannot be checked
     */
    protected boolean isSignedByIssuer(SignedJWT token, String issuer) throws InvalidTokenException, JOSEException
    {
        JWKSet cached = keys.get(issuer);
        if (cached != null && isSignedBy(token, cached)) return true;

        JWKSet fresh = readKeys(issuer);
        keys.put(issuer, fresh);
        return isSignedBy(token, fresh);
    }

    private static boolean isSignedBy(SignedJWT token, JWKSet keys) throws JOSEException
    {
        String keyID = token.getHeader().getKeyID();
        List<JWK> candidates = keyID != null && keys.getKeyByKeyId(keyID) != null ? List.of(keys.getKeyByKeyId(keyID)) : keys.getKeys();
        DefaultJWSVerifierFactory factory = new DefaultJWSVerifierFactory();

        for (JWK key : candidates)
            if (key instanceof AsymmetricJWK asymmetric)
            {
                try
                {
                    JWSVerifier verifier = factory.createJWSVerifier(token.getHeader(), asymmetric.toPublicKey());
                    if (token.verify(verifier)) return true;
                }
                catch (JOSEException ex)
                {
                    // the key is not one for the token's algorithm
                }
            }

        return false;
    }

    /**
     * Reads an issuer's keys, from the JWKS its OpenID configuration names.
     *
     * @param issuer the issuer
     * @return its keys
     * @throws InvalidTokenException if they cannot be read
     */
    protected JWKSet readKeys(String issuer) throws InvalidTokenException
    {
        try
        {
            URI issuerURI = URI.create(issuer);
            if (!"https".equalsIgnoreCase(issuerURI.getScheme())) throw new InvalidTokenException("The issuer <" + issuer + "> is not an https URI");
            URI configurationURI = URI.create(issuer.endsWith("/") ? issuer + Paths.CONFIGURATION : issuer + "/" + Paths.CONFIGURATION);
            urlValidator.validate(configurationURI);

            final JsonObject configuration;
            try (Response cr = client.target(configurationURI).request(MediaType.APPLICATION_JSON_TYPE).get())
            {
                if (!cr.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL)) throw new InvalidTokenException("The configuration of the issuer <" + issuer + "> cannot be read");
                configuration = cr.readEntity(JsonObject.class);
            }
            if (!issuer.equals(configuration.getString("issuer", null))) throw new InvalidTokenException("The configuration at <" + configurationURI + "> is not of the issuer <" + issuer + ">");

            URI jwksURI = URI.create(configuration.getString("jwks_uri"));
            urlValidator.validate(jwksURI);
            try (Response cr = client.target(jwksURI).request(MediaType.APPLICATION_JSON_TYPE).get())
            {
                if (!cr.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL)) throw new InvalidTokenException("The keys of the issuer <" + issuer + "> cannot be read");
                return JWKSet.parse(cr.readEntity(String.class));
            }
        }
        catch (ProcessingException | IllegalArgumentException | ClassCastException | NullPointerException | ParseException ex)
        {
            if (log.isDebugEnabled()) log.debug("The keys of the issuer <{}> cannot be read", issuer, ex);
            throw new InvalidTokenException("The keys of the issuer <" + issuer + "> cannot be read", ex);
        }
    }

}
