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
package com.atomgraph.linkeddatahub.server.filter.request;

import jakarta.ws.rs.core.HttpHeaders;
import java.net.URI;
import org.glassfish.jersey.internal.MapPropertiesDelegate;
import org.glassfish.jersey.server.ContainerRequest;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Which <code>?uri=</code> requests naming another origin's document get the app shell: a browser's navigation, a
 * <code>GET</code> or <code>HEAD</code> whose top-ranked type is (X)HTML. Every other one is answered 404, as the server
 * serves nothing of another origin's document.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ApplicationFilterShellTest
{

    private static final URI BASE_URI = URI.create("https://localhost:4443/");

    private final ApplicationFilter filter = new ApplicationFilter();

    private ContainerRequest request(String method, String accept)
    {
        ContainerRequest request = new ContainerRequest(BASE_URI, BASE_URI, method, null, new MapPropertiesDelegate(), null);
        if (accept != null) request.header(HttpHeaders.ACCEPT, accept);
        return request;
    }

    @Test
    public void browserNavigationIsTheShell()
    {
        assertTrue(filter.isShellRequest(request("GET", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")));
        assertTrue(filter.isShellRequest(request("HEAD", "application/xhtml+xml")));
    }

    @Test
    public void rdfIsNotTheShell()
    {
        assertFalse(filter.isShellRequest(request("GET", "application/rdf+xml")));
        assertFalse(filter.isShellRequest(request("GET", "text/turtle, text/html;q=0.1")));
        // Saxon-JS's document() also accepts XHTML, at a lower quality
        assertFalse(filter.isShellRequest(request("GET", "application/xml, application/xhtml+xml;q=0.8")));
    }

    @Test
    public void anythingOrNothingIsNotTheShell()
    {
        assertFalse(filter.isShellRequest(request("GET", "*/*")));
        assertFalse(filter.isShellRequest(request("GET", null)));
    }

    @Test
    public void aWriteIsNeverTheShell()
    {
        for (String method : new String[] { "POST", "PUT", "PATCH", "DELETE" })
            assertFalse(filter.isShellRequest(request(method, "text/html")), method);
    }

}
