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
package com.atomgraph.linkeddatahub.resource;

import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.StreamingOutput;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * What a mounted URI answers: the target's status and end-to-end headers, and its body copied as it arrives, the
 * target's response closed once copied, or once the reader hangs up.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class MountTest
{

    private static final String BODY = "<sparql xmlns=\"http://www.w3.org/2005/sparql-results#\"><boolean>true</boolean></sparql>";

    private Response upstream;
    private MultivaluedMap<String, String> headers;
    private InputStream entity;
    private boolean closed;

    @BeforeEach
    public void setUp()
    {
        headers = new MultivaluedHashMap<>();
        headers.add(HttpHeaders.CONTENT_TYPE, "application/sparql-results+xml; charset=utf-8");
        headers.add(HttpHeaders.ETAG, "\"abc\"");
        headers.add(HttpHeaders.SET_COOKIE, "session=1");
        headers.add("Connection", "keep-alive");
        closed = false;
        entity = new ByteArrayInputStream(BODY.getBytes(StandardCharsets.UTF_8))
        {
            @Override
            public void close() throws IOException
            {
                closed = true;
                super.close();
            }
        };

        upstream = mock(Response.class);
        when(upstream.getStatus()).thenReturn(200);
        when(upstream.getStringHeaders()).thenReturn(headers);
        when(upstream.hasEntity()).thenReturn(true);
        when(upstream.readEntity(InputStream.class)).thenReturn(entity);
    }

    @Test
    public void theTargetsStatusAndEndToEndHeadersPass()
    {
        Response response = Mount.getResponse(upstream, false);

        assertEquals(200, response.getStatus());
        assertEquals("application/sparql-results+xml; charset=utf-8", response.getHeaderString(HttpHeaders.CONTENT_TYPE));
        assertEquals("\"abc\"", response.getHeaderString(HttpHeaders.ETAG), "the target's entity tag, not the platform's");
        assertNull(response.getHeaderString(HttpHeaders.SET_COOKIE));
        assertNull(response.getHeaderString("Connection"));
        assertEquals(Mount.SANDBOX_POLICY, response.getHeaderString("Content-Security-Policy"));
    }

    @Test
    public void theBodyIsCopiedUntouchedThenTheTargetClosed() throws IOException
    {
        Response response = Mount.getResponse(upstream, false);
        verify(upstream, never()).close();

        ByteArrayOutputStream out = new ByteArrayOutputStream();
        ((StreamingOutput)response.getEntity()).write(out);

        assertEquals(BODY, out.toString(StandardCharsets.UTF_8));
        assertTrue(closed);
        verify(upstream).close();
    }

    @Test
    public void aReaderHangingUpClosesTheTarget()
    {
        Response response = Mount.getResponse(upstream, false);
        OutputStream hungUp = new OutputStream()
        {
            @Override
            public void write(int b) throws IOException
            {
                throw new IOException("Broken pipe");
            }

            @Override
            public void write(byte[] b, int off, int len) throws IOException
            {
                throw new IOException("Broken pipe");
            }
        };

        assertThrows(IOException.class, () -> ((StreamingOutput)response.getEntity()).write(hungUp));
        assertTrue(closed);
        verify(upstream).close();
    }

    @Test
    public void aHeadAnswersWithNoBody()
    {
        Response response = Mount.getResponse(upstream, true);

        assertFalse(response.hasEntity());
        assertEquals("\"abc\"", response.getHeaderString(HttpHeaders.ETAG));
        verify(upstream).close();
    }

}
