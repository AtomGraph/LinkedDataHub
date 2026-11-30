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
package com.atomgraph.linkeddatahub.dataspaces.model.impl;

import com.atomgraph.linkeddatahub.dataspaces.model.Mount;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import java.net.URI;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

/**
 * Where a mount forwards a URI: an exact mount point maps its own URI, a subtree one everything beneath it, and the rest
 * of the path and the query string reach the target.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class MountImplTest
{

    private static final URI EXACT = URI.create("https://ops.example.com/services/shop-db/endpoints/1/sparql");
    private static final URI EXACT_TARGET = URI.create("http://og-3f2a9c1b7d4e:8080/sparql");
    private static final URI SUBTREE = URI.create("https://ops.example.com/archive/");
    private static final URI SUBTREE_TARGET = URI.create("http://archive:8080/data/");

    static
    {
        org.apache.jena.sys.JenaSystem.init(); // before BuiltinPersonalities, whose static initializer otherwise starts Jena out of order
    }

    @BeforeAll
    public static void personality()
    {
        BuiltinPersonalities.model.add(Mount.class, new MountImplementation());
    }

    private static Mount mount(URI mountPoint, URI target)
    {
        Model model = ModelFactory.createDefaultModel();
        return model.createResource("urn:test:mount").
            addProperty(RDF.type, LDS.Mount).
            addProperty(LDS.mountPoint, model.createResource(mountPoint.toString())).
            addProperty(LDS.target, model.createResource(target.toString())).
            as(Mount.class);
    }

    @Test
    public void anExactMountPointMapsItsOwnURIOnly()
    {
        Mount mount = mount(EXACT, EXACT_TARGET);
        assertFalse(mount.isSubtree());
        assertTrue(mount.matches(EXACT));
        assertTrue(mount.matches(URI.create(EXACT + "?query=ASK%7B%7D")), "the query string is aside");
        assertFalse(mount.matches(URI.create(EXACT + "/")));
        assertFalse(mount.matches(URI.create(EXACT + "/x")));
        assertFalse(mount.matches(URI.create("https://ops.example.com/services/shop-db/endpoints/1/sparql2")));
        assertFalse(mount.matches(URI.create("https://other.example.com/services/shop-db/endpoints/1/sparql")));
    }

    @Test
    public void aSubtreeMountPointMapsEverythingBeneathIt()
    {
        Mount mount = mount(SUBTREE, SUBTREE_TARGET);
        assertTrue(mount.isSubtree());
        assertTrue(mount.matches(SUBTREE));
        assertTrue(mount.matches(URI.create(SUBTREE + "2026/orders/o-1")));
        assertFalse(mount.matches(URI.create("https://ops.example.com/archive")));
        assertFalse(mount.matches(URI.create("https://ops.example.com/archived/x")));
    }

    @Test
    public void theTargetOfAnExactMountKeepsTheQueryString()
    {
        Mount mount = mount(EXACT, EXACT_TARGET);
        assertEquals(EXACT_TARGET, mount.getTarget(EXACT));
        assertEquals(URI.create(EXACT_TARGET + "?query=DESCRIBE%20%3Chttps://shop.example/order/o-1001%3E"),
            mount.getTarget(URI.create(EXACT + "?query=DESCRIBE%20%3Chttps://shop.example/order/o-1001%3E")));
    }

    @Test
    public void theRestOfASubtreePathIsAppendedToTheTargetPath()
    {
        Mount mount = mount(SUBTREE, SUBTREE_TARGET);
        assertEquals(SUBTREE_TARGET, mount.getTarget(SUBTREE));
        assertEquals(URI.create("http://archive:8080/data/2026/orders/o%201?format=ttl"),
            mount.getTarget(URI.create(SUBTREE + "2026/orders/o%201?format=ttl")), "the rest is used as it was encoded");
    }

    @Test
    public void aTargetQueryStringIsKeptWithTheRequestsAppended()
    {
        assertEquals(URI.create("http://x:8080/sparql?default-graph-uri=urn:g&query=ASK%7B%7D"),
            MountImpl.getTarget(EXACT, URI.create("http://x:8080/sparql?default-graph-uri=urn:g"), URI.create(EXACT + "?query=ASK%7B%7D")));
    }

    @Test
    public void anUnmountedURIHasNoTarget()
    {
        assertThrows(IllegalArgumentException.class, () -> mount(EXACT, EXACT_TARGET).getTarget(URI.create(EXACT + "/x")));
    }

    @Test
    public void underAnExactMountPointIsItAndWhatLiesBeneathItsPath()
    {
        assertTrue(MountImpl.isUnder(EXACT, EXACT));
        assertTrue(MountImpl.isUnder(EXACT, URI.create(EXACT + "/")));
        assertTrue(MountImpl.isUnder(EXACT, URI.create(EXACT + "/x/")));
        assertFalse(MountImpl.isUnder(EXACT, URI.create("https://ops.example.com/services/shop-db/endpoints/1/")));
        assertFalse(MountImpl.isUnder(EXACT, URI.create(EXACT + "2/")));
    }

    @Test
    public void underASubtreeMountPointIsWhatItMaps()
    {
        assertTrue(MountImpl.isUnder(SUBTREE, SUBTREE));
        assertTrue(MountImpl.isUnder(SUBTREE, URI.create(SUBTREE + "x/")));
        assertFalse(MountImpl.isUnder(SUBTREE, URI.create("https://ops.example.com/")));
    }

    @Test
    public void aMountWithoutAMountPointIsAnError()
    {
        Model model = ModelFactory.createDefaultModel();
        Mount mount = model.createResource("urn:test:mount").addProperty(RDF.type, LDS.Mount).as(Mount.class);
        assertThrows(IllegalStateException.class, mount::getMountPoint);
        assertThrows(IllegalStateException.class, mount::getTarget);
    }

}
