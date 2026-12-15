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

import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.server.util.URLValidator;
import jakarta.json.JsonArray;
import jakarta.json.JsonObject;
import jakarta.json.JsonString;
import jakarta.json.JsonValue;
import jakarta.ws.rs.ProcessingException;
import jakarta.ws.rs.client.Client;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.TimeUnit;
import java.util.function.Function;
import net.jodah.expiringmap.ExpiringMap;
import org.apache.jena.vocabulary.DCTerms;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The clients the provider answers. A Solid-OIDC client is identified by the URL of its client ID document, which lists
 * the URIs the provider may send the browser back to; no client is registered beforehand. A page of one of this
 * deployment's dataspaces is a client the provider knows without reading its document, and trusts: an agent of the
 * deployment moves between its dataspaces without being asked to consent.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://solidproject.org/TR/solid-oidc#clientids-document">Client ID document</a>
 */
public class Clients
{

    private static final Logger log = LoggerFactory.getLogger(Clients.class);

    /** The media types a client ID document is read as */
    public static final MediaType[] ACCEPT = { MediaType.valueOf("application/ld+json"), MediaType.APPLICATION_JSON_TYPE };

    /**
     * A client.
     *
     * @param clientId its identifier, the URL of its document
     * @param name its name, shown on the consent screen
     * @param redirectUris where the browser may be sent back to
     * @param trusted whether it is one of this deployment's pages
     */
    public record Registration(String clientId, String name, List<URI> redirectUris, boolean trusted) { }

    private final Function<URI, Optional<Dataspace>> dataspaces;
    private final Client client;
    private final URLValidator urlValidator;
    private final ExpiringMap<String, Registration> cache = ExpiringMap.builder().expiration(10, TimeUnit.MINUTES).maxSize(1000).build();

    /**
     * Constructs the registry.
     *
     * @param dataspaces finds the dataspace of this deployment a URI is on
     * @param client HTTP client without a client certificate, which reads the client ID documents
     * @param urlValidator validator of the documents' URLs
     */
    public Clients(Function<URI, Optional<Dataspace>> dataspaces, Client client, URLValidator urlValidator)
    {
        this.dataspaces = dataspaces;
        this.client = client;
        this.urlValidator = urlValidator;
    }

    /**
     * Returns the client a client ID identifies, or null if it identifies none.
     *
     * @param clientId the client ID
     * @return registration or null
     */
    public Registration resolve(String clientId)
    {
        if (clientId == null) return null;

        final URI uri;
        try
        {
            uri = new URI(clientId);
        }
        catch (java.net.URISyntaxException ex)
        {
            return null;
        }
        if (!"https".equalsIgnoreCase(uri.getScheme()) || uri.getHost() == null || uri.getRawUserInfo() != null || uri.getRawFragment() != null) return null;

        Optional<Registration> local = local(uri);
        if (local.isPresent()) return local.get();

        Registration cached = cache.get(clientId);
        if (cached != null) return cached;

        Registration remote = remote(uri);
        if (remote != null) cache.put(clientId, remote);
        return remote;
    }

    /**
     * Returns the client of a dataspace of this deployment, if the client ID is one of theirs.
     *
     * @param uri client ID
     * @return registration
     */
    protected Optional<Registration> local(URI uri)
    {
        return dataspaces.apply(uri).
            filter(dataspace -> dataspace.getBaseURI().resolve(Paths.CLIENT).equals(uri)).
            map(Clients::of);
    }

    /**
     * Returns the client a dataspace's page is.
     *
     * @param dataspace the dataspace
     * @return registration
     */
    public static Registration of(Dataspace dataspace)
    {
        String name = dataspace.hasProperty(DCTerms.title) ? dataspace.getProperty(DCTerms.title).getString() : dataspace.getBaseURI().getHost();
        return new Registration(dataspace.getBaseURI().resolve(Paths.CLIENT).toString(), name, List.of(dataspace.getBaseURI().resolve(Paths.CALLBACK)), true);
    }

    /**
     * Reads a client from its client ID document.
     *
     * @param uri client ID
     * @return registration or null if the document cannot be read or does not describe the client
     */
    protected Registration remote(URI uri)
    {
        try
        {
            urlValidator.validate(uri);
            final JsonObject document;
            try (Response cr = client.target(uri).request(ACCEPT).get())
            {
                if (!cr.getStatusInfo().getFamily().equals(Response.Status.Family.SUCCESSFUL)) return null;
                document = cr.readEntity(JsonObject.class);
            }

            if (!uri.toString().equals(document.getString("client_id", null))) return null; // the document must be its own client's
            JsonArray redirects = document.getJsonArray("redirect_uris");
            if (redirects == null) return null;

            List<URI> redirectUris = new ArrayList<>();
            for (JsonValue redirect : redirects)
                if (redirect instanceof JsonString string) redirectUris.add(URI.create(string.getString()));
            if (redirectUris.isEmpty()) return null;

            return new Registration(uri.toString(), document.getString("client_name", uri.getHost()), List.copyOf(redirectUris), false);
        }
        catch (ProcessingException | IllegalArgumentException | ClassCastException ex)
        {
            if (log.isDebugEnabled()) log.debug("Client ID document <{}> cannot be read", uri, ex);
            return null;
        }
    }

}
