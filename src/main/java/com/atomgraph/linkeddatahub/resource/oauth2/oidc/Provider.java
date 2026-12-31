/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.resource.oauth2.oidc;

import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.ServiceUnavailableException;
import jakarta.ws.rs.client.Client;
import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * An OpenID Connect provider a deployment lets its agents log in with, configured by its issuer.
 * Its endpoints are read from the issuer's discovery document the first time they are needed.
 * <p>
 * A deployment lists its providers by short name in <code>OIDC_PROVIDERS</code>, separated by spaces, and configures each
 * with environment variables named after it (<code>microsoft</code> as <code>OIDC_MICROSOFT_…</code>, <code>my-idp</code> as
 * <code>OIDC_MY_IDP_…</code>) and two secrets:
 * <ul>
 * <li><code>OIDC_{NAME}_ISSUER</code>, required: the issuer identifier;</li>
 * <li><code>OIDC_{NAME}_LABEL</code>: the provider's name on the login button, the name itself by default;</li>
 * <li><code>OIDC_{NAME}_SCOPE</code>: the scope asked for, by default <code>openid email profile</code> and
 * <code>offline_access</code> where the provider lists it;</li>
 * <li><code>OIDC_{NAME}_TRUST_EMAIL</code>, <code>false</code> by default: <code>true</code> takes the <code>email</code> claim as the
 * agent's address without <code>email_verified</code>, and a first login joins an existing account with that address. Only
 * for a single organisation's tenant whose directory controls its email domain;</li>
 * <li>the secrets <code>oidc_{name}_client_id</code> and <code>oidc_{name}_client_secret</code>, required.</li>
 * </ul>
 * The login is at <code>oauth2/authorize/{name}</code>, and <code>oauth2/login/{name}</code> on the root dataspace is the
 * redirect URI to register with the provider. Both are open to every agent ({@link com.atomgraph.linkeddatahub.server.filter.request.AuthorizationFilter#isLoginAddress}).
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class Provider
{

    private static final Logger log = LoggerFactory.getLogger(Provider.class);

    /** Environment variable that lists the providers */
    public static final String PROVIDERS_VARIABLE = "OIDC_PROVIDERS";
    /** The form of a provider's name */
    public static final Pattern NAME = Pattern.compile("[a-z0-9-]+");
    /** Names that the built-in Google and ORCID logins already use */
    public static final Set<String> RESERVED_NAMES = Set.of("google", "orcid");

    private final String name, label, clientID, clientSecret;
    private final URI issuer;
    private final Optional<String> scope;
    private final boolean trustEmail;
    private ProviderMetadata metadata; // read on first use, guarded by this

    /**
     * Constructs a provider.
     *
     * @param name short name, which its settings and addresses are keyed by
     * @param issuer issuer identifier
     * @param label name on the login button
     * @param clientID client ID registered with the provider
     * @param clientSecret client secret registered with the provider
     * @param scope the scope to ask for, if not the default
     * @param trustEmail whether the <code>email</code> claim is taken without <code>email_verified</code>
     */
    public Provider(String name, URI issuer, String label, String clientID, String clientSecret, Optional<String> scope, boolean trustEmail)
    {
        if (name == null || !NAME.matcher(name).matches()) throw new IllegalArgumentException("OpenID Connect provider name '%s' is not of the form %s".formatted(name, NAME));
        if (issuer == null || !issuer.isAbsolute()) throw new IllegalArgumentException("OpenID Connect provider '%s' has no absolute issuer".formatted(name));
        if (clientID == null || clientID.isBlank() || clientSecret == null || clientSecret.isBlank())
            throw new IllegalArgumentException("OpenID Connect provider '%s' has no client ID or secret".formatted(name));

        this.name = name;
        this.issuer = issuer;
        this.label = label != null && !label.isBlank() ? label : name;
        this.clientID = clientID;
        this.clientSecret = clientSecret;
        this.scope = scope.filter(s -> !s.isBlank());
        this.trustEmail = trustEmail;
    }

    /**
     * Reads the providers a deployment lists, in the listed order.
     *
     * @param environment environment variables
     * @param secrets directory of the secret files
     * @return providers, none if <code>OIDC_PROVIDERS</code> is not set
     * @throws IllegalStateException if a listed provider is not fully configured
     */
    public static List<Provider> fromEnvironment(Map<String, String> environment, Path secrets)
    {
        String list = environment.get(PROVIDERS_VARIABLE);
        if (list == null || list.isBlank()) return List.of();

        List<Provider> providers = new ArrayList<>();
        for (String name : list.trim().split("\\s+"))
        {
            if (RESERVED_NAMES.contains(name)) throw new IllegalStateException("OpenID Connect provider name '%s' is the built-in login's; choose another".formatted(name));
            if (providers.stream().anyMatch(p -> p.getName().equals(name))) throw new IllegalStateException("OpenID Connect provider '%s' is listed twice".formatted(name));
            if (!NAME.matcher(name).matches()) throw new IllegalStateException("OpenID Connect provider name '%s' is not of the form %s".formatted(name, NAME));

            String issuer = environment.get(variable(name, "ISSUER"));
            if (issuer == null || issuer.isBlank()) throw new IllegalStateException("OpenID Connect provider '%s' has no %s".formatted(name, variable(name, "ISSUER")));

            try
            {
                providers.add(new Provider(name,
                    URI.create(issuer),
                    environment.get(variable(name, "LABEL")),
                    secret(secrets, name, "client_id"),
                    secret(secrets, name, "client_secret"),
                    Optional.ofNullable(environment.get(variable(name, "SCOPE"))),
                    Boolean.parseBoolean(environment.get(variable(name, "TRUST_EMAIL")))));
            }
            catch (IllegalArgumentException ex)
            {
                throw new IllegalStateException(ex.getMessage(), ex);
            }
        }
        return providers;
    }

    /**
     * Returns the name of a provider's environment variable: <code>OIDC_{NAME}_{setting}</code>, the name in upper case
     * with hyphens as underscores.
     *
     * @param name provider name
     * @param setting setting name
     * @return variable name
     */
    public static String variable(String name, String setting)
    {
        return "OIDC_" + name.toUpperCase(Locale.ROOT).replace('-', '_') + "_" + setting;
    }

    private static String secret(Path secrets, String name, String key)
    {
        Path file = secrets.resolve("oidc_" + name + "_" + key);
        try
        {
            return Files.readString(file).strip();
        }
        catch (IOException ex)
        {
            throw new IllegalStateException("OpenID Connect provider '%s' has no readable secret '%s'".formatted(name, file.getFileName()), ex);
        }
    }

    /**
     * Returns the provider's endpoints, read from its discovery document the first time. A failed read is not kept: the
     * next request tries again.
     *
     * @param client HTTP client
     * @return provider metadata
     * @throws ServiceUnavailableException if the discovery document cannot be read
     */
    public synchronized ProviderMetadata getMetadata(Client client)
    {
        if (metadata == null)
        {
            try
            {
                metadata = ProviderMetadata.fetch(client, getIssuer());
            }
            catch (IllegalStateException | ProcessingException ex)
            {
                if (log.isErrorEnabled()) log.error("Cannot read the discovery document of OpenID Connect provider '{}': {}", getName(), ex.getMessage());
                throw new ServiceUnavailableException(ex.getMessage());
            }
        }
        return metadata;
    }

    /**
     * Returns the scope a login asks for: the configured one, or else the default for the provider's metadata.
     *
     * @param metadata the provider's metadata
     * @return space-separated scope
     */
    public String getScope(ProviderMetadata metadata)
    {
        return scope.orElseGet(metadata::scope);
    }

    /**
     * Returns the agent's address from its claims: the <code>email</code> claim where <code>email_verified</code> is true,
     * or where the provider is trusted with its addresses.
     *
     * @param claims ID token and UserInfo claims
     * @return address, if there is one to take
     */
    public Optional<String> getEmail(Map<String, String> claims)
    {
        return Optional.ofNullable(claims.get("email")).
            filter(e -> !e.isBlank()).
            filter(e -> isTrustEmail() || Boolean.parseBoolean(claims.get("email_verified")));
    }

    /**
     * Returns the short name.
     *
     * @return name
     */
    public String getName()
    {
        return name;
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
     * Returns the name on the login button.
     *
     * @return label
     */
    public String getLabel()
    {
        return label;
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
     * Returns whether the <code>email</code> claim is taken without <code>email_verified</code>.
     *
     * @return true if trusted
     */
    public boolean isTrustEmail()
    {
        return trustEmail;
    }

    @Override
    public String toString()
    {
        return "OpenID Connect provider '" + name + "' (" + issuer + ")"; // never the client secret
    }

}
