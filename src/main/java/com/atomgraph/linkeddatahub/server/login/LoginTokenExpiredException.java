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

import com.auth0.jwt.exceptions.TokenExpiredException;
import com.auth0.jwt.interfaces.DecodedJWT;

/**
 * An ID token has expired and cannot be refreshed: the agent signs in again, with the provider that issued it.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LoginTokenExpiredException extends TokenExpiredException
{

    private final String providerName;

    /**
     * Constructs the exception.
     *
     * @param providerName name of the login provider that issued the token
     * @param jwt the expired ID token
     */
    public LoginTokenExpiredException(String providerName, DecodedJWT jwt)
    {
        super("ID token for subject '%s' has expired at %s".formatted(jwt.getSubject(), jwt.getExpiresAt()), jwt.getExpiresAt().toInstant());
        this.providerName = providerName;
    }

    /**
     * Returns the name of the login provider that issued the token.
     *
     * @return provider name
     */
    public String getProviderName()
    {
        return providerName;
    }

}
