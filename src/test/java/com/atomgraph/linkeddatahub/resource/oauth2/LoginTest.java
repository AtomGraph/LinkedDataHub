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
package com.atomgraph.linkeddatahub.resource.oauth2;

import com.auth0.jwt.JWT;
import com.auth0.jwt.algorithms.Algorithm;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

/**
 * Unit tests for the claims a Google ID token gives the first login: <code>email_verified</code> is a boolean claim,
 * and the login reads it, so it has to survive with the string ones.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LoginTest
{

    @Test
    public void testBooleanClaimsKept()
    {
        String token = JWT.create().withSubject("subject").withClaim("email", "owner@example.org").withClaim("email_verified", true).sign(Algorithm.none());
        Map<String, String> claims = Login.claims(JWT.decode(token));

        assertEquals("subject", claims.get("sub"));
        assertEquals("owner@example.org", claims.get("email"));
        assertEquals("true", claims.get("email_verified"));
    }

    @Test
    public void testUnverifiedClaimKept()
    {
        String token = JWT.create().withClaim("email", "owner@example.org").withClaim("email_verified", false).sign(Algorithm.none());

        assertEquals("false", Login.claims(JWT.decode(token)).get("email_verified"));
    }

    /** The UserInfo response fills the claims the ID token lacks; the token's own stand */
    @Test
    public void testUserInfoFillsMissingClaims()
    {
        Map<String, String> merged = Login.merge(Map.of("sub", "subject", "name", "Token Name"),
            Map.of("sub", "subject", "name", "UserInfo Name", "email", "owner@example.org", "email_verified", "true"));

        assertEquals("Token Name", merged.get("name"));
        assertEquals("owner@example.org", merged.get("email"));
        assertEquals("true", merged.get("email_verified"));
    }

    /** A UserInfo response about another subject describes another person, and is not used */
    @Test
    public void testUserInfoOfOtherSubjectIgnored()
    {
        Map<String, String> claims = Map.of("sub", "subject");

        assertEquals(claims, Login.merge(claims, Map.of("sub", "another", "email", "other@example.org", "email_verified", "true")));
        assertEquals(claims, Login.merge(claims, Map.of("email", "other@example.org", "email_verified", "true")));
    }

    /** The address and its verification come from one source: the token's verification never vouches for the UserInfo address */
    @Test
    public void testEmailVerificationFromTheSameSource()
    {
        Map<String, String> merged = Login.merge(Map.of("sub", "subject", "email_verified", "true"),
            Map.of("sub", "subject", "email", "owner@example.org"));

        assertEquals("owner@example.org", merged.get("email"));
        assertNull(merged.get("email_verified"));

        Map<String, String> fromToken = Login.merge(Map.of("sub", "subject", "email", "owner@example.org", "email_verified", "false"),
            Map.of("sub", "subject", "email", "other@example.org", "email_verified", "true"));

        assertEquals("owner@example.org", fromToken.get("email"));
        assertEquals("false", fromToken.get("email_verified"));
    }

    /** UserInfo members that are not strings, numbers or booleans are left out */
    @Test
    public void testUserInfoMembers()
    {
        Map<String, String> userInfo = Login.userInfo(jakarta.json.Json.createObjectBuilder().
            add("sub", "subject").
            add("email_verified", true).
            add("updated_at", 1700000000).
            add("address", jakarta.json.Json.createObjectBuilder().add("country", "LT")).
            addNull("picture").
            build());

        assertEquals(Map.of("sub", "subject", "email_verified", "true", "updated_at", "1700000000"), userInfo);
    }

}
