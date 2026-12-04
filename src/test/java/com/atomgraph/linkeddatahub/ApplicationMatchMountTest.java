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
package com.atomgraph.linkeddatahub;

import com.atomgraph.linkeddatahub.vocabulary.LDS;
import java.net.URI;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

/**
 * Which mount a request URI matches: an exact mount point its own URI, a subtree one what lies beneath it, and of several,
 * the longest mount point.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class ApplicationMatchMountTest
{

    private static Resource mount(Model model, String uri, String mountPoint, String target)
    {
        return model.createResource(uri).
            addProperty(RDF.type, LDS.Mount).
            addProperty(LDS.mountPoint, model.createResource(mountPoint)).
            addProperty(LDS.target, model.createResource(target));
    }

    @Test
    public void anExactMountPointMatchesItsURIQueryStringAside()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource exact = mount(model, "urn:test:exact", "https://ops.example.com/endpoints/1/sparql", "http://ontop:8080/sparql");
        assertEquals(exact, Application.matchMount(model, URI.create("https://ops.example.com/endpoints/1/sparql")));
        assertEquals(exact, Application.matchMount(model, URI.create("https://ops.example.com/endpoints/1/sparql?query=ASK%7B%7D")));
        assertNull(Application.matchMount(model, URI.create("https://ops.example.com/endpoints/1/sparql/x")));
        assertNull(Application.matchMount(model, URI.create("https://ops.example.com/endpoints/1/")));
    }

    @Test
    public void aSubtreeMountPointMatchesWhatLiesBeneathIt()
    {
        Model model = ModelFactory.createDefaultModel();
        Resource subtree = mount(model, "urn:test:subtree", "https://ops.example.com/archive/", "http://archive:8080/");
        assertEquals(subtree, Application.matchMount(model, URI.create("https://ops.example.com/archive/")));
        assertEquals(subtree, Application.matchMount(model, URI.create("https://ops.example.com/archive/2026/o-1")));
        assertNull(Application.matchMount(model, URI.create("https://ops.example.com/archive")));
    }

    @Test
    public void theLongestMountPointWins()
    {
        Model model = ModelFactory.createDefaultModel();
        mount(model, "urn:test:outer", "https://ops.example.com/archive/", "http://archive:8080/");
        Resource inner = mount(model, "urn:test:inner", "https://ops.example.com/archive/2026/", "http://archive-2026:8080/");
        Resource exact = mount(model, "urn:test:exact", "https://ops.example.com/archive/2026/sparql", "http://archive-2026:8080/sparql");
        assertEquals(inner, Application.matchMount(model, URI.create("https://ops.example.com/archive/2026/o-1")));
        assertEquals(exact, Application.matchMount(model, URI.create("https://ops.example.com/archive/2026/sparql")));
    }

    @Test
    public void noMountNoMatch()
    {
        Model model = ModelFactory.createDefaultModel();
        assertNull(Application.matchMount(model, URI.create("https://ops.example.com/")));
    }

    @Test
    public void aMountWithoutAMountPointIsAnError()
    {
        Model model = ModelFactory.createDefaultModel();
        model.createResource("urn:test:broken").addProperty(RDF.type, LDS.Mount);
        assertThrows(jakarta.ws.rs.InternalServerErrorException.class, () -> Application.matchMount(model, URI.create("https://ops.example.com/")));
    }

    @Test
    public void underAMountPoint()
    {
        Model model = ModelFactory.createDefaultModel();
        mount(model, "urn:test:exact", "https://ops.example.com/endpoints/1/sparql", "http://ontop:8080/sparql");
        assertTrue(Application.isUnderMountPoint(model, URI.create("https://ops.example.com/endpoints/1/sparql/")));
        assertFalse(Application.isUnderMountPoint(model, URI.create("https://ops.example.com/endpoints/1/")));
    }

}
