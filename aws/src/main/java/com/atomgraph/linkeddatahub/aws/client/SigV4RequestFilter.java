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
package com.atomgraph.linkeddatahub.aws.client;

import jakarta.annotation.Priority;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.client.ClientRequestContext;
import jakarta.ws.rs.client.ClientRequestFilter;
import java.io.IOException;

/**
 * Signs the requests that have no body, and hands those that have one to {@link SigV4WriterInterceptor}: the body
 * is part of what is signed, and it does not exist yet when the request filters run.
 * Runs after the other request filters, so that it signs the URI and the method they leave.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Priority(Priorities.USER + 1000)
public class SigV4RequestFilter implements ClientRequestFilter
{

    private static final byte[] NO_PAYLOAD = new byte[0];

    private final SigV4Signer signer;

    /**
     * Constructs the filter.
     *
     * @param signer the signer of the service's requests
     */
    public SigV4RequestFilter(SigV4Signer signer)
    {
        if (signer == null) throw new IllegalArgumentException("SigV4Signer cannot be null");
        this.signer = signer;
    }

    @Override
    public void filter(ClientRequestContext request) throws IOException
    {
        if (request.hasEntity())
        {
            request.setProperty(SigV4WriterInterceptor.METHOD, request.getMethod());
            request.setProperty(SigV4WriterInterceptor.URI, request.getUri());
        }
        else getSigner().sign(request.getMethod(), request.getUri(), NO_PAYLOAD, request.getHeaders());
    }

    /**
     * Returns the signer of the service's requests.
     *
     * @return signer
     */
    public SigV4Signer getSigner()
    {
        return signer;
    }

}
