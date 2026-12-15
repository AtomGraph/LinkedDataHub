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
import com.atomgraph.linkeddatahub.model.auth.Agent;
import jakarta.inject.Inject;
import jakarta.json.Json;
import jakarta.json.JsonObjectBuilder;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.SecurityContext;

/**
 * Who the browser is logged in as at the provider. A page of another of this deployment's dataspaces asks it, with the
 * browser's credentials, to learn whether a login to sign it in silently exists, which its own origin's cookies cannot
 * tell it. Only this deployment's dataspaces can read the answer: the credentialed response is not shared with any other
 * origin ({@link com.atomgraph.linkeddatahub.server.filter.request.CORSFilter}).
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class Session extends ProviderResource
{

    private final SecurityContext securityContext;

    /**
     * Constructs the endpoint.
     *
     * @param dataspace the dataspace the request is for
     * @param system the system application
     * @param securityContext the request's security context
     */
    @Inject
    public Session(Dataspace dataspace, com.atomgraph.linkeddatahub.Application system, @Context SecurityContext securityContext)
    {
        super(dataspace, system);
        this.securityContext = securityContext;
    }

    /**
     * Returns the agent's WebID, or nothing for an anonymous browser.
     *
     * @return JSON response
     */
    @GET
    public Response get()
    {
        getIssuer();

        JsonObjectBuilder json = Json.createObjectBuilder();
        if (securityContext.getUserPrincipal() instanceof Agent agent) json.add("webid", agent.getURI());
        return json(Response.Status.OK, json);
    }

}
