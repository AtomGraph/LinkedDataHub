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

import jakarta.ws.rs.core.UriBuilder;
import java.net.URI;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.regex.Pattern;

/**
 * An OpenID Connect provider people sign in with: its name, which keys its settings and its addresses
 * (<code>oauth2/authorize/{name}</code> and <code>oauth2/login/{name}</code>), its issuer, the client registered with it,
 * and the words its sign-in button shows.
 * Google and ORCID are providers of the same kind, named <code>google</code> and <code>orcid</code>, with defaults of their own:
 * an issuer, a label and a scope, and their endpoints known in advance (see { #of}).
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class LoginProvider
{

    /** What a provider's name may be: it is a path segment and a part of environment variable and secret names */
    public static final Pattern NAME = Pattern.compile("[a-z0-9-]+");
    /** Scope asked for when none is configured */
    public static final String DEFAULT_SCOPE = "openid email profile";
    /** Path of the authorization redirects, followed by the provider's name */
    public static final String AUTHORIZE_PATH = "oauth2/authorize";
    /** Path of the login callbacks, the redirect URIs registered with the providers, followed by the provider's name */
    public static final String LOGIN_PATH = "oauth2/login";

    /** Name of Google's provider */
    public static final String GOOGLE = "google";
    /** Google's issuer */
    public static final URI GOOGLE_ISSUER = URI.create("https://accounts.google.com");
    /** Google's endpoints, as its discovery document gives them */
    public static final LoginProviderMetadata GOOGLE_METADATA = new LoginProviderMetadata(
        URI.create("https://accounts.google.com/o/oauth2/v2/auth"),
        URI.create("https://oauth2.googleapis.com/token"),
        URI.create("https://openidconnect.googleapis.com/v1/userinfo"),
        URI.create("https://www.googleapis.com/oauth2/v3/certs"));

    /** Name of ORCID's provider */
    public static final String ORCID = "orcid";
    /** ORCID's production issuer; a client registered on the sandbox configures <code>https://sandbox.orcid.org</code> */
    public static final URI ORCID_ISSUER = URI.create("https://orcid.org");
    /** ORCID's scope: <code>openid</code> is the one its OpenID Connect clients are given */
    public static final String ORCID_SCOPE = "openid";

    private final String name, label, scope, clientID, clientSecret;
    private final URI issuer;
    private final boolean trustEmail, scopeConfigured;
    private final List<String> issuers;
    private final Map<String, String> authorizeParameters;
    private final LoginProviderMetadata metadata;

    /**
     * Constructs a provider whose endpoints come from its issuer's discovery document.
     *
     * @param name name, matching {@link #NAME}
     * @param label the words of its sign-in button
     * @param issuer issuer, the only one whose ID tokens are accepted
     * @param scope scope asked for, {@link #defaultScope} if null
     * @param trustEmail true if a first login takes the provider's <code>email</code> without <code>email_verified</code>
     * @param clientID client ID
     * @param clientSecret client secret
     */
    public LoginProvider(String name, String label, URI issuer, String scope, boolean trustEmail, String clientID, String clientSecret)
    {
        this(name, label, issuer, scope, trustEmail, clientID, clientSecret, List.of(Objects.requireNonNull(issuer, "issuer is required").toString()), Map.of(), null);
    }

    /**
     * Constructs a provider.
     *
     * @param name name, matching {@link #NAME}
     * @param label the words of its sign-in button
     * @param issuer issuer
     * @param scope scope asked for, {@link #defaultScope} if null
     * @param trustEmail true if a first login takes the provider's <code>email</code> without <code>email_verified</code>
     * @param clientID client ID
     * @param clientSecret client secret
     * @param issuers the <code>iss</code> values of the ID tokens accepted
     * @param authorizeParameters query parameters the authorization redirect carries beside the standard ones
     * @param metadata the provider's endpoints, or null to read them from the discovery document
     */
    public LoginProvider(String name, String label, URI issuer, String scope, boolean trustEmail, String clientID, String clientSecret,
            List<String> issuers, Map<String, String> authorizeParameters, LoginProviderMetadata metadata)
    {
        if (name == null || !NAME.matcher(name).matches()) throw new IllegalArgumentException("Login provider name '" + name + "' does not match " + NAME);
        if (issuer == null || !issuer.isAbsolute()) throw new IllegalArgumentException("Login provider '" + name + "' has no absolute issuer URI");
        if (clientID == null || clientID.isBlank()) throw new IllegalArgumentException("Login provider '" + name + "' has no client ID");
        if (clientSecret == null || clientSecret.isBlank()) throw new IllegalArgumentException("Login provider '" + name + "' has no client secret");

        this.name = name;
        this.label = label != null && !label.isBlank() ? label : name;
        this.issuer = issuer;
        this.scopeConfigured = scope != null && !scope.isBlank();
        this.scope = scopeConfigured ? scope : defaultScope(name);
        this.trustEmail = trustEmail;
        this.clientID = clientID;
        this.clientSecret = clientSecret;
        this.issuers = List.copyOf(issuers);
        this.authorizeParameters = Map.copyOf(authorizeParameters);
        this.metadata = metadata;
    }

    /**
     * Returns the issuer a provider has when none is configured: Google's for <code>google</code>, ORCID's for
     * <code>orcid</code>, none for any other.
     *
     * @param name provider name
     * @return issuer, or null
     */
    public static URI defaultIssuer(String name)
    {
        if (GOOGLE.equals(name)) return GOOGLE_ISSUER;
        if (ORCID.equals(name)) return ORCID_ISSUER;
        return null;
    }

    /**
     * Returns the label a provider has when none is configured: "Google", "ORCID", or the name.
     *
     * @param name provider name
     * @return label
     */
    public static String defaultLabel(String name)
    {
        if (GOOGLE.equals(name)) return "Google";
        if (ORCID.equals(name)) return "ORCID";
        return name;
    }

    /**
     * Returns the scope a provider is asked for when none is configured: {@link #ORCID_SCOPE} for <code>orcid</code>,
     * {@link #DEFAULT_SCOPE} for any other.
     *
     * @param name provider name
     * @return scope
     */
    public static String defaultScope(String name)
    {
        return ORCID.equals(name) ? ORCID_SCOPE : DEFAULT_SCOPE;
    }

    /**
     * Returns a provider, with Google's and ORCID's particulars when it is named <code>google</code> or
     * <code>orcid</code>. Google's ID tokens name its issuer with or without the scheme (Google's documentation accepts
     * both), it is asked for a refresh token (<code>access_type=offline</code>), and on its own issuer its endpoints are
     * the ones its discovery document gives. ORCID's endpoints are under its issuer, the production one or the sandbox.
     * Any other provider's endpoints are read from its issuer's discovery document.
     *
     * @param name name, matching {@link #NAME}
     * @param label the words of its sign-in button, {@link #defaultLabel} if null
     * @param issuer issuer, {@link #defaultIssuer} if null
     * @param scope scope asked for, {@link #defaultScope} if null
     * @param trustEmail true if a first login takes the provider's <code>email</code> without <code>email_verified</code>
     * @param clientID client ID
     * @param clientSecret client secret
     * @return provider
     * @throws IllegalArgumentException if a setting is missing or invalid
     */
    public static LoginProvider of(String name, String label, URI issuer, String scope, boolean trustEmail, String clientID, String clientSecret)
    {
        if (name == null || !NAME.matcher(name).matches()) throw new IllegalArgumentException("Login provider name '" + name + "' does not match " + NAME);
        if (issuer == null) issuer = defaultIssuer(name);
        if (issuer == null) throw new IllegalArgumentException("Login provider '" + name + "' has no issuer");
        if (label == null || label.isBlank()) label = defaultLabel(name);

        if (GOOGLE.equals(name))
        {
            boolean own = GOOGLE_ISSUER.equals(issuer);
            return new LoginProvider(name, label, issuer, scope, trustEmail, clientID, clientSecret,
                own ? List.of(issuer.toString(), issuer.getHost()) : List.of(issuer.toString()),
                Map.of("access_type", "offline"), // Google gives a refresh token only to an offline request
                own ? GOOGLE_METADATA : null);
        }
        if (ORCID.equals(name))
            return new LoginProvider(name, label, issuer, scope, trustEmail, clientID, clientSecret,
                List.of(issuer.toString()),
                Map.of(),
                new LoginProviderMetadata(UriBuilder.fromUri(issuer).path("oauth/authorize").build(),
                    UriBuilder.fromUri(issuer).path("oauth/token").build(),
                    UriBuilder.fromUri(issuer).path("oauth/userinfo").build(),
                    UriBuilder.fromUri(issuer).path("oauth/jwks").build()));

        return new LoginProvider(name, label, issuer, scope, trustEmail, clientID, clientSecret);
    }

    /**
     * Returns the address of this provider's authorization redirect.
     *
     * @param base base URI of the root dataspace
     * @return URI
     */
    public URI getAuthorizeURI(URI base)
    {
        return UriBuilder.fromUri(base).path(AUTHORIZE_PATH).path(getName()).build();
    }

    /**
     * Returns the address of this provider's login callback, the redirect URI registered with the provider.
     *
     * @param base base URI of the root dataspace
     * @return URI
     */
    public URI getLoginURI(URI base)
    {
        return UriBuilder.fromUri(base).path(LOGIN_PATH).path(getName()).build();
    }

    /**
     * Tells whether ID tokens with this <code>iss</code> are this provider's.
     *
     * @param iss issuer claim
     * @return true if accepted
     */
    public boolean isIssuer(String iss)
    {
        return iss != null && getIssuers().contains(iss);
    }

    /**
     * Returns the name.
     *
     * @return name
     */
    public String getName()
    {
        return name;
    }

    /**
     * Returns the words of the provider's sign-in button.
     *
     * @return label
     */
    public String getLabel()
    {
        return label;
    }

    /**
     * Returns the configured issuer.
     *
     * @return issuer URI
     */
    public URI getIssuer()
    {
        return issuer;
    }

    /**
     * Returns the <code>iss</code> values of the ID tokens accepted: the issuer, and for Google also its host name.
     *
     * @return issuer strings
     */
    public List<String> getIssuers()
    {
        return issuers;
    }

    /**
     * Returns the scope asked for.
     *
     * @return scope
     */
    public String getScope()
    {
        return scope;
    }

    /**
     * Returns the scope a login asks for: the configured one as it is; otherwise the default, with
     * {@value LoginProviderMetadata#OFFLINE_ACCESS} added when the provider lists it, so that it issues a refresh token.
     *
     * @param metadata the provider's endpoints and scopes
     * @return space-separated scope
     */
    public String getScope(LoginProviderMetadata metadata)
    {
        if (!scopeConfigured && metadata.getScopesSupported().contains(LoginProviderMetadata.OFFLINE_ACCESS))
            return scope + " " + LoginProviderMetadata.OFFLINE_ACCESS;
        return scope;
    }

    /**
     * Tells whether a first login takes the provider's <code>email</code> without <code>email_verified</code>.
     *
     * @return true if the email address is trusted as it is
     */
    public boolean isTrustEmail()
    {
        return trustEmail;
    }

    /**
     * Returns the client ID.
     *
     * @return client ID
     */
    public String getClientID()
    {
        return clientID;
    }

    /**
     * Returns the client secret.
     *
     * @return client secret
     */
    public String getClientSecret()
    {
        return clientSecret;
    }

    /**
     * Returns the query parameters the authorization redirect carries beside the standard ones.
     *
     * @return parameter names to values
     */
    public Map<String, String> getAuthorizeParameters()
    {
        return authorizeParameters;
    }

    /**
     * Returns the provider's endpoints if they are known in advance.
     *
     * @return endpoints, or null if they are read from the discovery document
     */
    public LoginProviderMetadata getMetadata()
    {
        return metadata;
    }

    @Override
    public String toString()
    {
        return "LoginProvider[" + name + ", " + issuer + "]"; // never the secret
    }

}
