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

import jakarta.json.Json;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit tests for the UserInfo claims of the OpenID Connect login.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LoginTest
{

    @Test
    public void testClaimsOfTheSubjectRead()
    {
        Map<String, String> claims = Login.userInfo(Json.createObjectBuilder().
            add("sub", "subject").
            add("email", "owner@example.org").
            add("email_verified", true).
            add("groups", Json.createArrayBuilder().add("staff")).build(), "subject");

        assertEquals("owner@example.org", claims.get("email"));
        assertEquals("true", claims.get("email_verified"));
        assertTrue(!claims.containsKey("groups"));
    }

    /** A UserInfo response of another subject is not used (OpenID Connect Core 1.0, 5.3.2) */
    @Test
    public void testOtherSubjectIgnored()
    {
        assertTrue(Login.userInfo(Json.createObjectBuilder().add("sub", "someone-else").add("email", "x@example.org").build(), "subject").isEmpty());
        assertTrue(Login.userInfo(Json.createObjectBuilder().add("email", "x@example.org").build(), "subject").isEmpty());
    }

}
