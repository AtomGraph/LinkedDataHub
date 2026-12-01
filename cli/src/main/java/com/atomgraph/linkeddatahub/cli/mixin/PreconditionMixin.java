/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.atomgraph.linkeddatahub.cli.mixin;

import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.MultivaluedMap;
import picocli.CommandLine.Option;

/**
 * The state a write is made against. By default it is the document's current state: the client reads its entity tag
 * just before writing (<code>LDHClient.ifMatch</code>). <code>--if-match</code> names a state read earlier - the tag
 * <code>ldh get --head</code> printed - so that a change made since fails the write (412) instead of being overwritten,
 * as a Web-Algebra plan's write is conditional on the state the plan read.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class PreconditionMixin
{

    @Option(names = "--if-match", paramLabel = "ETAG", description = "Write only if the document is still in the state with this entity tag, as `ldh get --head` printed it (read with the type the write accepts, text/turtle)")
    private String ifMatch;

    /**
     * The entity tag given, quoted as HTTP has it.
     *
     * @return the tag, or null when none was given
     */
    public String getIfMatch()
    {
        if (ifMatch == null || ifMatch.isBlank()) return null;
        String tag = ifMatch.strip();
        return tag.startsWith("\"") || tag.startsWith("W/") ? tag : "\"" + tag + "\"";
    }

    /**
     * The request headers the precondition adds: <code>If-Match</code> with the tag given, none otherwise (the client
     * then reads the current one).
     *
     * @return headers to send
     */
    public MultivaluedMap<String, Object> headers()
    {
        MultivaluedMap<String, Object> headers = new MultivaluedHashMap<>();
        if (getIfMatch() != null) headers.putSingle(HttpHeaders.IF_MATCH, getIfMatch());
        return headers;
    }

}
