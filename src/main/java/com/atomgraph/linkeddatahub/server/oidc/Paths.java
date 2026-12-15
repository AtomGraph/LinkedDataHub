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

/**
 * The paths of the Solid-OIDC endpoints, relative to a dataspace's base. The provider's are on the root dataspace only;
 * the client's, every dataspace has.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class Paths
{

    private Paths() { }

    /** OpenID provider configuration (provider) */
    public static final String CONFIGURATION = ".well-known/openid-configuration";
    /** The signing keys (provider) */
    public static final String JWKS = "oidc/jwks";
    /** The authorization endpoint (provider) */
    public static final String AUTHORIZE = "oidc/authorize";
    /** The token endpoint (provider) */
    public static final String TOKEN = "oidc/token";
    /** Who the browser is logged in as at the provider, for this deployment's own pages (provider) */
    public static final String SESSION = "oidc/session";
    /** The client ID document of the dataspace's page (client) */
    public static final String CLIENT = "oidc/client";
    /** Where the provider sends the browser back to, with the code (client): a static page that redeems it */
    public static final String CALLBACK = "static/com/atomgraph/linkeddatahub/oidc/callback.html";

}
