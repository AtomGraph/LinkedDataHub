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
import com.atomgraph.linkeddatahub.server.oidc.Issuer;
import jakarta.json.Json;
import jakarta.json.JsonObjectBuilder;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.core.CacheControl;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

/**
 * An endpoint of this deployment's Solid-OIDC provider, which only the root dataspace serves: its base is the issuer.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public abstract class ProviderResource
{

    private final Dataspace dataspace;
    private final com.atomgraph.linkeddatahub.Application system;

    /**
     * Constructs the endpoint.
     *
     * @param dataspace the dataspace the request is for
     * @param system the system application
     */
    protected ProviderResource(Dataspace dataspace, com.atomgraph.linkeddatahub.Application system)
    {
        this.dataspace = dataspace;
        this.system = system;
    }

    /**
     * Returns the provider, if the request is on the root dataspace, and answers 404 otherwise.
     *
     * @return provider
     */
    protected Issuer getIssuer()
    {
        if (!getDataspace().getBaseURI().equals(getSystem().getIssuer().getIssuer())) throw new NotFoundException();
        return getSystem().getIssuer();
    }

    /**
     * Returns a JSON response that no cache keeps.
     *
     * @param status status
     * @param json body
     * @return response
     */
    public static Response json(Response.Status status, JsonObjectBuilder json)
    {
        return Response.status(status).
            type(MediaType.APPLICATION_JSON_TYPE).
            cacheControl(noStore()).
            header("Pragma", "no-cache").
            entity(json.build().toString()).
            build();
    }

    /**
     * Returns an OAuth error response.
     *
     * @param error error code
     * @param description what went wrong
     * @return response
     */
    public static Response error(String error, String description)
    {
        return json(Response.Status.BAD_REQUEST, Json.createObjectBuilder().add("error", error).add("error_description", description));
    }

    /**
     * Returns the cache control that keeps responses out of every cache.
     *
     * @return cache control
     */
    public static CacheControl noStore()
    {
        CacheControl cacheControl = new CacheControl();
        cacheControl.setNoStore(true);
        return cacheControl;
    }

    /**
     * Returns the dataspace the request is for.
     *
     * @return dataspace
     */
    public Dataspace getDataspace()
    {
        return dataspace;
    }

    /**
     * Returns the system application.
     *
     * @return application
     */
    public com.atomgraph.linkeddatahub.Application getSystem()
    {
        return system;
    }

}
