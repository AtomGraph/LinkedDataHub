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

import com.atomgraph.linkeddatahub.vocabulary.LDHC;
import jakarta.json.JsonObject;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The login providers of this deployment, in the order their sign-in buttons are shown, and their endpoints.
 * <p>
 * Read from the server's configuration, which the image's entrypoint writes from the environment and Docker secrets:
 * the providers <code>LOGIN_PROVIDERS</code> names, in its order, each a context parameter per setting (see {@link #parameter(String, String)}). An issuer's discovery document is read on the first
 * login with the provider, not at startup, and kept; one that cannot be read is asked for again next time.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class LoginProviders
{

    private static final Logger log = LoggerFactory.getLogger(LoginProviders.class);

    /** Setting of a provider's issuer */
    public static final String ISSUER = "issuer";
    /** Setting of a provider's button label */
    public static final String LABEL = "label";
    /** Setting of a provider's scope */
    public static final String SCOPE = "scope";
    /** Setting that trusts a provider's email addresses without <code>email_verified</code> */
    public static final String TRUST_EMAIL = "trustEmail";
    /** Setting of a provider's client ID */
    public static final String CLIENT_ID = "clientID";
    /** Setting of a provider's client secret */
    public static final String CLIENT_SECRET = "clientSecret";

    private final Map<String, LoginProvider> providers;
    private final Map<String, LoginProviderMetadata> metadata = new ConcurrentHashMap<>();

    /**
     * Constructs the registry.
     *
     * @param providers providers, in order
     * @throws IllegalArgumentException if two have the same name
     */
    public LoginProviders(List<LoginProvider> providers)
    {
        Map<String, LoginProvider> byName = new LinkedHashMap<>();
        for (LoginProvider provider : providers)
            if (byName.putIfAbsent(provider.getName(), provider) != null)
                throw new IllegalArgumentException("Login provider '" + provider.getName() + "' is configured twice");
        this.providers = byName;
    }

    /**
     * Returns the name of the configuration parameter of one setting of a provider.
     * Provider names cannot contain dots, so the name and the setting cannot run into each other.
     *
     * @param name provider name
     * @param setting setting, such as {@link #ISSUER}
     * @return parameter name
     */
    public static String parameter(String name, String setting)
    {
        return LDHC.NS + "loginProvider." + name + "." + setting;
    }

    /**
     * Reads the providers from configuration parameters: those {@link LDHC#loginProviders} lists, in its order. A provider
     * it does not list is not configured. <code>google</code> and <code>orcid</code> are names like any other, with
     * defaults of their own (see {@link LoginProvider#of}).
     *
     * @param parameters configuration parameter names to values, null where unset
     * @return providers, in order
     * @throws IllegalArgumentException if a listed provider is misconfigured
     */
    public static List<LoginProvider> fromConfig(Function<String, String> parameters)
    {
        List<LoginProvider> providers = new ArrayList<>();

        String names = parameters.apply(LDHC.loginProviders.getURI());
        if (names != null)
            for (String name : names.trim().split("\\s+"))
            {
                if (name.isEmpty()) continue;
                String issuer = parameters.apply(parameter(name, ISSUER));

                providers.add(LoginProvider.of(name,
                    parameters.apply(parameter(name, LABEL)),
                    issuer != null ? URI.create(issuer) : null,
                    parameters.apply(parameter(name, SCOPE)),
                    Boolean.parseBoolean(parameters.apply(parameter(name, TRUST_EMAIL))),
                    parameters.apply(parameter(name, CLIENT_ID)),
                    parameters.apply(parameter(name, CLIENT_SECRET))));
            }

        return providers;
    }

    /**
     * Returns the providers, in order.
     *
     * @return providers
     */
    public List<LoginProvider> list()
    {
        return List.copyOf(providers.values());
    }

    /**
     * Tells whether no provider is configured.
     *
     * @return true if there is none
     */
    public boolean isEmpty()
    {
        return providers.isEmpty();
    }

    /**
     * Returns the provider of a name.
     *
     * @param name name
     * @return provider, or empty
     */
    public Optional<LoginProvider> get(String name)
    {
        return Optional.ofNullable(name).map(providers::get);
    }

    /**
     * Returns the provider whose ID tokens carry an <code>iss</code>.
     *
     * @param iss issuer claim
     * @return provider, or empty
     */
    public Optional<LoginProvider> getByIssuer(String iss)
    {
        return providers.values().stream().filter(provider -> provider.isIssuer(iss)).findFirst();
    }

    /**
     * Returns a provider's endpoints: those known in advance, or those of its discovery document, read once.
     *
     * @param provider provider
     * @param fetch reads a discovery document from its URI; throws if it cannot
     * @return endpoints
     * @throws IllegalStateException if the discovery document cannot be read or describes another issuer
     */
    public LoginProviderMetadata getMetadata(LoginProvider provider, Function<URI, JsonObject> fetch)
    {
        if (provider.getMetadata() != null) return provider.getMetadata();

        // not cached when reading fails, so a provider that was down is asked again
        return metadata.computeIfAbsent(provider.getName(), name ->
        {
            URI discovery = LoginProviderMetadata.discoveryURI(provider.getIssuer());
            try
            {
                LoginProviderMetadata read = LoginProviderMetadata.parse(fetch.apply(discovery), provider.getIssuer());
                if (log.isDebugEnabled()) log.debug("Read the endpoints of login provider '{}' from <{}>", name, discovery);
                return read;
            }
            catch (IllegalArgumentException ex)
            {
                if (log.isErrorEnabled()) log.error("The discovery document <{}> of login provider '{}' is not usable: {}", discovery, name, ex.getMessage());
                throw new IllegalStateException(ex);
            }
        });
    }

    /**
     * Returns a provider's endpoints, reading its discovery document with an HTTP client.
     *
     * @param provider provider
     * @param client HTTP client
     * @return endpoints
     * @throws IllegalStateException if the discovery document cannot be read or describes another issuer
     */
    public LoginProviderMetadata getMetadata(LoginProvider provider, Client client)
    {
        return getMetadata(provider, uri -> fetch(client, uri));
    }

    /**
     * Reads a JSON document.
     *
     * @param client HTTP client
     * @param uri document URI
     * @return JSON object
     * @throws IllegalStateException if it cannot be read
     */
    public static JsonObject fetch(Client client, URI uri)
    {
        try (Response response = client.target(uri).request(MediaType.APPLICATION_JSON_TYPE).get())
        {
            if (!response.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL))
                throw new IllegalStateException("<" + uri + "> answered " + response.getStatus());
            return response.readEntity(JsonObject.class);
        }
        catch (ProcessingException ex)
        {
            throw new IllegalStateException("<" + uri + "> could not be read", ex);
        }
    }

}
