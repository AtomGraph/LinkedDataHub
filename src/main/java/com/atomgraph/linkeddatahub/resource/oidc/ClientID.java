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
import com.atomgraph.linkeddatahub.server.oidc.Clients;
import com.atomgraph.linkeddatahub.server.oidc.Issuer;
import jakarta.inject.Inject;
import jakarta.json.Json;
import jakarta.json.JsonArrayBuilder;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.core.CacheControl;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

/**
 * The client ID document of a dataspace's page: what any Solid-OIDC provider reads to learn where it may send the
 * browser back to with a code. Every dataspace has one, since every dataspace's page signs in on its own origin.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see <a href="https://solidproject.org/TR/solid-oidc#clientids-document">Client ID document</a>
 */
public class ClientID
{

    /** The context Solid-OIDC client ID documents use */
    public static final String CONTEXT = "https://www.w3.org/ns/solid/oidc-context.jsonld";
    /** The media type of the document */
    public static final MediaType JSON_LD = MediaType.valueOf("application/ld+json");

    private final Dataspace dataspace;

    /**
     * Constructs the document.
     *
     * @param dataspace the dataspace the request is for
     */
    @Inject
    public ClientID(Dataspace dataspace)
    {
        this.dataspace = dataspace;
    }

    /**
     * Returns the document.
     *
     * @return JSON-LD response
     */
    @GET
    public Response get()
    {
        Clients.Registration client = Clients.of(dataspace);
        JsonArrayBuilder redirectUris = Json.createArrayBuilder();
        client.redirectUris().forEach(uri -> redirectUris.add(uri.toString()));
        CacheControl cacheControl = new CacheControl();
        cacheControl.setMaxAge(3600);

        String json = Json.createObjectBuilder().
            add("@context", Json.createArrayBuilder().add(CONTEXT)).
            add("client_id", client.clientId()).
            add("client_name", client.name()).
            add("client_uri", dataspace.getBaseURI().toString()).
            add("redirect_uris", redirectUris).
            add("post_logout_redirect_uris", Json.createArrayBuilder().add(dataspace.getBaseURI().toString())).
            add("scope", String.join(" ", Issuer.SCOPES.stream().sorted().toList())).
            add("grant_types", Json.createArrayBuilder().add("authorization_code").add("refresh_token")).
            add("response_types", Json.createArrayBuilder().add("code")).
            add("token_endpoint_auth_method", "none").
            add("application_type", "web").
            build().toString();

        return Response.ok(json, JSON_LD).cacheControl(cacheControl).build();
    }

}
