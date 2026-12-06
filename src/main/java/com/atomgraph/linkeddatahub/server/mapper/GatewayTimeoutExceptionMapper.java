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
 */
package com.atomgraph.linkeddatahub.server.mapper;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.server.mapper.ExceptionMapperBase;
import jakarta.inject.Inject;
import jakarta.ws.rs.ServerErrorException;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.ExceptionMapper;
import org.apache.jena.rdf.model.ResourceFactory;

/**
 * JAX-RS mapper that renders a <code>504 Gateway Timeout</code>, which Core's endpoint accessor raises as a plain
 * {@link ServerErrorException} when the SPARQL service does not answer in time.
 * Every other server error keeps the response it was raised with, as it would without a mapper: only the
 * timeout is rendered here, so that it reads like the platform's other errors.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class GatewayTimeoutExceptionMapper extends ExceptionMapperBase implements ExceptionMapper<ServerErrorException>
{

    /**
     * Constructs mapper from media type registry.
     * 
     * @param mediaTypes registry of readable/writable media types
     */
    @Inject
    public GatewayTimeoutExceptionMapper(MediaTypes mediaTypes)
    {
        super(mediaTypes);
    }
    
    @Override
    public Response toResponse(ServerErrorException ex)
    {
        if (ex.getResponse().getStatus() != Response.Status.GATEWAY_TIMEOUT.getStatusCode()) return ex.getResponse();

        return getResponseBuilder(toResource(ex, Response.Status.GATEWAY_TIMEOUT,
                    ResourceFactory.createResource("http://www.w3.org/2011/http-statusCodes#GatewayTimeout")).
                getModel()).
            status(Response.Status.GATEWAY_TIMEOUT).
            build();
    }
    
}
