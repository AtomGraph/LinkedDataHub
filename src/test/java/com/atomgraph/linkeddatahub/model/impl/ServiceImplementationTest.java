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
package com.atomgraph.linkeddatahub.model.impl;

import com.atomgraph.core.vocabulary.SD;
import com.atomgraph.linkeddatahub.model.Service;
import java.util.List;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.enhanced.EnhGraph;
import org.apache.jena.enhanced.EnhNode;
import org.apache.jena.enhanced.Implementation;
import org.apache.jena.graph.Node;
import org.apache.jena.ontology.ConversionException;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.sys.JenaSystem;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * A description is a {@link Service} when it is typed {@code sd:Service} or when an extension's implementation wraps it,
 * and it is then of the extension's kind.
 */
public class ServiceImplementationTest
{

    private static final Resource EXTENSION_SERVICE = ResourceFactory.createResource("urn:test:ExtensionService");

    /** An extension's kind of service */
    static class ExtensionServiceImpl extends ServiceImpl
    {
        ExtensionServiceImpl(Node n, EnhGraph g)
        {
            super(n, g);
        }
    }

    static class ExtensionServiceImplementation extends Implementation
    {

        @Override
        public EnhNode wrap(Node node, EnhGraph eg)
        {
            return new ExtensionServiceImpl(node, eg);
        }

        @Override
        public boolean canWrap(Node node, EnhGraph eg)
        {
            return eg.asGraph().contains(node, RDF.type.asNode(), EXTENSION_SERVICE.asNode());
        }

    }

    @BeforeAll
    public static void register()
    {
        JenaSystem.init();
        BuiltinPersonalities.model.add(Service.class, new ServiceImplementation(List.of(new ExtensionServiceImplementation())));
    }

    @AfterAll
    public static void restore()
    {
        BuiltinPersonalities.model.add(Service.class, new ServiceImplementation());
    }

    private static Resource described(Resource... types)
    {
        Model model = ModelFactory.createDefaultModel();
        Resource service = model.createResource("urn:test:service");
        for (Resource type : types) service.addProperty(RDF.type, type);
        return service;
    }

    @Test
    public void testSPARQLServiceIsPlain()
    {
        Service service = described(SD.Service).as(Service.class);

        assertEquals(ServiceImpl.class, service.getClass());
    }

    /** Typed with the extension's class alone, as a form instantiates it: a Service, of the extension's kind */
    @Test
    public void testExtensionClassAloneIsItsKind()
    {
        Resource resource = described(EXTENSION_SERVICE);

        assertTrue(resource.canAs(Service.class));
        assertInstanceOf(ExtensionServiceImpl.class, resource.as(Service.class));
    }

    /** The extension's kind wins over the plain one when a description is typed with both */
    @Test
    public void testExtensionWinsOverSPARQLService()
    {
        assertInstanceOf(ExtensionServiceImpl.class, described(SD.Service, EXTENSION_SERVICE).as(Service.class));
    }

    @Test
    public void testOtherIsNotAService()
    {
        Resource resource = described(ResourceFactory.createResource("urn:test:Other"));

        assertFalse(resource.canAs(Service.class));
        assertThrows(ConversionException.class, () -> resource.as(Service.class));
    }

    /** Without extensions, only sd:Service: the extension's class is unknown */
    @Test
    public void testNoExtensionNoKind()
    {
        ServiceImplementation plain = new ServiceImplementation();
        Resource resource = described(EXTENSION_SERVICE);

        assertFalse(plain.canWrap(resource.asNode(), (EnhGraph)resource.getModel()));
    }

}
