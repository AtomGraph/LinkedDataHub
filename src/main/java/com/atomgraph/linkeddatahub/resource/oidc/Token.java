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
package com.atomgraph.linkeddatahub.resource.oidc;

import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.server.filter.request.auth.DPoPFilter;
import com.atomgraph.linkeddatahub.server.oidc.Issuer;
import com.nimbusds.jose.JOSEException;
import com.nimbusds.jwt.SignedJWT;
import com.nimbusds.oauth2.sdk.dpop.JWKThumbprintConfirmation;
import com.nimbusds.oauth2.sdk.dpop.verifiers.DPoPIssuer;
import com.nimbusds.oauth2.sdk.dpop.verifiers.InvalidDPoPProofException;
import jakarta.inject.Inject;
import jakarta.json.Json;
import jakarta.json.JsonObjectBuilder;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.HeaderParam;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import java.text.ParseException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The provider's token endpoint: a page redeems its code here, and later its refresh token, for tokens bound to the
 * key its DPoP proof is signed with. The page is a public client: it proves nothing but holding the PKCE verifier and
 * the key. It is called from any origin, without the browser's credentials.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://openid.net/specs/openid-connect-core-1_0.html#TokenEndpoint">Token Endpoint</a>
 */
public class Token extends ProviderResource
{

    private static final Logger log = LoggerFactory.getLogger(Token.class);

    /**
     * Constructs the endpoint.
     *
     * @param dataspace the dataspace the request is for
     * @param system the system application
     */
    @Inject
    public Token(Dataspace dataspace, com.atomgraph.linkeddatahub.Application system)
    {
        super(dataspace, system);
    }

    /**
     * Answers a token request.
     *
     * @param form the request's parameters
     * @param proof the DPoP proof
     * @return JSON response
     */
    @POST
    @Consumes(MediaType.APPLICATION_FORM_URLENCODED)
    public Response post(MultivaluedMap<String, String> form, @HeaderParam(DPoPFilter.DPOP_HEADER) String proof)
    {
        Issuer issuer = getIssuer();
        String clientId = form.getFirst("client_id");
        if (clientId == null) return error("invalid_request", "client_id is required");
        if (proof == null) return error("invalid_dpop_proof", "A DPoP proof is required");

        final String jkt;
        try
        {
            JWKThumbprintConfirmation cnf = issuer.getDPoPVerifier().verify(new DPoPIssuer(clientId), SignedJWT.parse(proof));
            jkt = cnf.getValue().toString();
        }
        catch (ParseException | InvalidDPoPProofException | JOSEException ex)
        {
            if (log.isDebugEnabled()) log.debug("DPoP proof refused at the token endpoint: {}", ex.getMessage());
            return error("invalid_dpop_proof", "The DPoP proof does not verify");
        }

        try
        {
            String grantType = form.getFirst("grant_type");
            if ("authorization_code".equals(grantType))
            {
                Issuer.Grant grant = issuer.redeemCode(form.getFirst("code"));
                if (grant == null) return error("invalid_grant", "The code is unknown, spent or expired");
                if (!grant.clientId().equals(clientId)) return error("invalid_grant", "The code was issued to another client");
                if (!grant.redirectUri().toString().equals(form.getFirst("redirect_uri"))) return error("invalid_grant", "The redirect URI is not the one the code was sent to");
                if (!Issuer.isCodeVerifier(grant.codeChallenge(), form.getFirst("code_verifier"))) return error("invalid_grant", "The PKCE verifier does not match");
                if (!issuer.isLive(grant.session())) return error("invalid_grant", "The login the code was issued in has ended");

                return tokens(issuer.issueTokens(grant.webid(), clientId, grant.nonce(), grant.scope(), jkt, grant.session()));
            }
            if ("refresh_token".equals(grantType))
            {
                Issuer.RefreshGrant grant = issuer.redeemRefreshToken(form.getFirst("refresh_token"), clientId, jkt);
                if (grant == null) return error("invalid_grant", "The refresh token is unknown, spent, expired, or not this client's and key's");

                return tokens(issuer.issueTokens(grant.webid(), clientId, null, grant.scope(), jkt, grant.session()));
            }

            return error("unsupported_grant_type", "Only authorization_code and refresh_token are supported");
        }
        catch (JOSEException ex)
        {
            if (log.isErrorEnabled()) log.error("Could not sign a token", ex);
            return json(Response.Status.INTERNAL_SERVER_ERROR, Json.createObjectBuilder().add("error", "server_error"));
        }
    }

    private static Response tokens(Issuer.Tokens tokens)
    {
        JsonObjectBuilder json = Json.createObjectBuilder().
            add("access_token", tokens.accessToken()).
            add("token_type", DPoPFilter.AUTH_SCHEME).
            add("expires_in", Issuer.TOKEN_TTL.toSeconds()).
            add("id_token", tokens.idToken()).
            add("scope", String.join(" ", tokens.scope()));
        if (tokens.refreshToken() != null) json.add("refresh_token", tokens.refreshToken());
        return json(Response.Status.OK, json);
    }

}
