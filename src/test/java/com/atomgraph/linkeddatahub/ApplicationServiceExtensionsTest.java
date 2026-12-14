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

import com.atomgraph.core.vocabulary.SD;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.model.ServiceExtension;
import com.atomgraph.linkeddatahub.vocabulary.LDS;
import jakarta.servlet.ServletContext;
import java.net.URI;
import java.util.List;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Property;
import org.apache.jena.rdf.model.ResourceFactory;
import org.apache.jena.sys.JenaSystem;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.Mockito.mock;

/**
 * Which service extensions the platform uses (those that say they are enabled, in the order found), and which proxy
 * targets are the endpoints of services the deployment declares for them.
 */
public class ApplicationServiceExtensionsTest
{

    private static final String ENDPOINT = "http://10.0.1.5:8182/sparql";
    /** what the test extension signs: a service that carries it */
    private static final Property SIGNED = ResourceFactory.createProperty("urn:test:signed");
    private static final Object COMPONENT = new Object();

    @BeforeAll
    public static void init()
    {
        JenaSystem.init();
        // as the platform registers it at startup
        org.apache.jena.enhanced.BuiltinPersonalities.model.add(Service.class, new com.atomgraph.linkeddatahub.model.impl.ServiceImplementation());
    }

    /** An extension with a component for the services that carry urn:test:signed */
    private static final ServiceExtension SIGNING = new ServiceExtension()
    {

        @Override
        public List<Object> getClientComponents(Service service)
        {
            return service.hasProperty(SIGNED) ? List.of(COMPONENT) : List.of();
        }

    };

    /** The descriptions: a declared service at ENDPOINT, the extension's when signed, a dataspace's store when stored */
    private static Model context(boolean signed, boolean stored)
    {
        Model model = ModelFactory.createDefaultModel();
        var service = model.createResource("urn:linkeddatahub:services/neptune").
            addProperty(RDF.type, SD.Service).
            addProperty(SD.endpoint, model.createResource(ENDPOINT));
        if (signed) service.addLiteral(SIGNED, true);
        if (stored) model.createResource("urn:linkeddatahub:apps/end-user").addProperty(LDS.service, service);
        return model;
    }

    @Test
    public void testDeclaredServiceGetsTheComponents()
    {
        assertEquals(List.of(COMPONENT), Application.declaredServiceComponents(context(true, false), URI.create(ENDPOINT), List.of(SIGNING)));
    }

    /** A query is in the target's query string: the endpoint is the target without it */
    @Test
    public void testQueryStringIsNotPartOfTheEndpoint()
    {
        assertEquals(List.of(COMPONENT), Application.declaredServiceComponents(context(true, false), URI.create(ENDPOINT + "?query=ASK%20%7B%7D"), List.of(SIGNING)));
    }

    /** A dataspace's store is never a proxy target, whatever an extension would add to it */
    @Test
    public void testADataspacesStoreIsNot()
    {
        assertEquals(List.of(), Application.declaredServiceComponents(context(true, true), URI.create(ENDPOINT), List.of(SIGNING)));
    }

    /** A declared service no extension has anything for is not one either: the proxy treats it as any other target */
    @Test
    public void testAServiceNoExtensionServesIsNot()
    {
        assertEquals(List.of(), Application.declaredServiceComponents(context(false, false), URI.create(ENDPOINT), List.of(SIGNING)));
        assertEquals(List.of(), Application.declaredServiceComponents(context(true, false), URI.create(ENDPOINT), List.of()));
    }

    @Test
    public void testAnotherTargetIsNot()
    {
        assertEquals(List.of(), Application.declaredServiceComponents(context(true, false), URI.create("http://10.0.1.5:8182/status"), List.of(SIGNING)));
        assertEquals(List.of(), Application.declaredServiceComponents(context(true, false), URI.create("http://10.0.1.6:8182/sparql"), List.of(SIGNING)));
    }

    private static ServiceExtension extension(boolean enabled)
    {
        return new ServiceExtension()
        {

            @Override
            public boolean isEnabled(ServletContext servletContext)
            {
                return enabled;
            }

        };
    }

    @Test
    public void testOnlyEnabledInOrder()
    {
        ServiceExtension first = extension(true), disabled = extension(false), second = extension(true);

        assertEquals(List.of(first, second), Application.serviceExtensions(List.of(first, disabled, second), mock(ServletContext.class)));
    }

    @Test
    public void testEnabledByDefault()
    {
        ServiceExtension plain = new ServiceExtension() {};

        assertEquals(List.of(plain), Application.serviceExtensions(List.of(plain), mock(ServletContext.class)));
    }

}
