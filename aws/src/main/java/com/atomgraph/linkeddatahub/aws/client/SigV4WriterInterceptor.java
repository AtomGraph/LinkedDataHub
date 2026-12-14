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
import jakarta.ws.rs.client.ClientRequestContext;
import jakarta.ws.rs.ext.WriterInterceptor;
import jakarta.ws.rs.ext.WriterInterceptorContext;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;

/**
 * Signs the requests that have a body. The body is written to memory first, since its hash is part of what is
 * signed and the signature goes in the headers, which precede it.
 * Runs outside the other writer interceptors, so that it signs the bytes they leave: an encoded body as encoded.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
@Priority(0)
public class SigV4WriterInterceptor implements WriterInterceptor
{

    /** The request property under which {@link SigV4RequestFilter} leaves the method of a request to sign */
    public static final String METHOD = SigV4WriterInterceptor.class.getName() + ".method";
    /** The request property under which {@link SigV4RequestFilter} leaves the URI of a request to sign */
    public static final String URI = SigV4WriterInterceptor.class.getName() + ".uri";

    private final SigV4Signer signer;

    /**
     * Constructs the interceptor.
     *
     * @param signer the signer of the service's requests
     */
    public SigV4WriterInterceptor(SigV4Signer signer)
    {
        if (signer == null) throw new IllegalArgumentException("SigV4Signer cannot be null");
        this.signer = signer;
    }

    @Override
    public void aroundWriteTo(WriterInterceptorContext context) throws IOException
    {
        String method = (String)context.getProperty(METHOD);
        java.net.URI uri = (java.net.URI)context.getProperty(URI);
        // the filter and the interceptor are registered together: a body without them is not a request being sent
        if (method == null || uri == null) throw new IllegalStateException("Request body written without " + ClientRequestContext.class.getSimpleName() + " having passed " + SigV4RequestFilter.class.getSimpleName());

        OutputStream out = context.getOutputStream();
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        context.setOutputStream(buffer);
        try
        {
            context.proceed();
        }
        finally
        {
            context.setOutputStream(out);
        }

        byte[] payload = buffer.toByteArray();
        getSigner().sign(method, uri, payload, context.getHeaders());
        out.write(payload);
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
