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
import com.atomgraph.core.exception.UpstreamResponseException;
import com.atomgraph.server.mapper.ExceptionMapperBase;
import jakarta.inject.Inject;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.ExceptionMapper;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.vocabulary.DCTerms;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * JAX-RS mapper for a SPARQL service's error answer to one of the platform's own queries.
 * The platform could not complete the request because its store failed, so it answers <code>502 Bad Gateway</code>,
 * whatever status the store answered with.
 * The exception's message names the store's internal endpoint URI, so it is logged and never sent to the caller.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class UpstreamResponseExceptionMapper extends ExceptionMapperBase implements ExceptionMapper<UpstreamResponseException>
{

    private static final Logger log = LoggerFactory.getLogger(UpstreamResponseExceptionMapper.class);

    /** The title the response carries in place of the exception's message. */
    public static final String TITLE = "The SPARQL service could not answer";

    /**
     * Constructs mapper from media type registry.
     * 
     * @param mediaTypes registry of readable/writable media types
     */
    @Inject
    public UpstreamResponseExceptionMapper(MediaTypes mediaTypes)
    {
        super(mediaTypes);
    }
    
    @Override
    public Response toResponse(UpstreamResponseException ex)
    {
        if (log.isErrorEnabled()) log.error(ex.getMessage());

        Resource resource = toResource(ex, Response.Status.BAD_GATEWAY,
            ResourceFactory.createResource("http://www.w3.org/2011/http-statusCodes#BadGateway"));
        resource.removeAll(DCTerms.title).addLiteral(DCTerms.title, TITLE);

        return getResponseBuilder(resource.getModel()).
            status(Response.Status.BAD_GATEWAY).
            build();
    }
    
}
