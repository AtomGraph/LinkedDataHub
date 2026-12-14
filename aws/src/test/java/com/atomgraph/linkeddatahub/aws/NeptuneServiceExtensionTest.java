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
package com.atomgraph.linkeddatahub.aws;

import com.atomgraph.core.vocabulary.SD;
import com.atomgraph.linkeddatahub.aws.client.SigV4RequestFilter;
import com.atomgraph.linkeddatahub.aws.client.SigV4WriterInterceptor;
import com.atomgraph.linkeddatahub.aws.model.NeptuneService;
import com.atomgraph.linkeddatahub.aws.model.impl.NeptuneServiceImplementation;
import com.atomgraph.linkeddatahub.aws.vocabulary.AWS;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.model.ServiceExtension;
import com.atomgraph.linkeddatahub.model.impl.ServiceImpl;
import com.atomgraph.linkeddatahub.model.impl.ServiceImplementation;
import jakarta.servlet.ServletContext;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.jena.enhanced.BuiltinPersonalities;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.sys.JenaSystem;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import software.amazon.awssdk.auth.credentials.AnonymousCredentialsProvider;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * What the extension makes a Neptune service of, which services it signs for and in which region, and when it is on.
 */
public class NeptuneServiceExtensionTest
{

    @BeforeAll
    public static void registerService()
    {
        JenaSystem.init(); // before BuiltinPersonalities, whose class initialization otherwise starts Jena halfway
        // as the platform registers it with this extension enabled
        BuiltinPersonalities.model.add(Service.class, new ServiceImplementation(List.of(new NeptuneServiceImplementation())));
    }

    @AfterAll
    public static void restore()
    {
        BuiltinPersonalities.model.add(Service.class, new ServiceImplementation());
    }

    private static Service service(Resource type, String region)
    {
        Model model = ModelFactory.createDefaultModel();
        Resource service = model.createResource("urn:test:service").addProperty(RDF.type, type);
        if (region != null) service.addProperty(AWS.region, region);
        return service.as(Service.class);
    }

    /** A servlet context whose init parameters are the given ones */
    private static ServletContext servletContext(Map<String, String> params)
    {
        return (ServletContext)Proxy.newProxyInstance(ServletContext.class.getClassLoader(), new Class<?>[]{ ServletContext.class },
            (proxy, method, args) -> method.getName().equals("getInitParameter") ? params.get((String)args[0]) : null);
    }

    /** Typed aws:NeptuneService alone, as the UI's form makes it: a Service, and a Neptune one */
    @Test
    public void testNeptuneClassAloneIsNeptuneService()
    {
        Service service = service(AWS.NeptuneService, "eu-west-1");

        NeptuneService neptune = assertInstanceOf(NeptuneService.class, service);
        assertEquals("eu-west-1", neptune.getRegion());
    }

    @Test
    public void testSPARQLServiceIsNotNeptune()
    {
        assertEquals(ServiceImpl.class, service(SD.Service, null).getClass());
    }

    @Test
    public void testOtherServicesGetNothing()
    {
        AtomicInteger regionLookups = new AtomicInteger();
        NeptuneServiceExtension extension = new NeptuneServiceExtension(AnonymousCredentialsProvider.create(), () -> { regionLookups.incrementAndGet(); return "eu-west-1"; });

        assertTrue(extension.getClientComponents(service(SD.Service, null)).isEmpty());
        assertEquals(0, regionLookups.get(), "the environment's region is not looked up for a service that is not Neptune");
    }

    @Test
    public void testNeptuneServiceIsSigned()
    {
        List<Object> components = new NeptuneServiceExtension(AnonymousCredentialsProvider.create(), () -> "eu-west-1").getClientComponents(service(AWS.NeptuneService, null));

        assertEquals(2, components.size());
        SigV4RequestFilter filter = assertInstanceOf(SigV4RequestFilter.class, components.get(0));
        SigV4WriterInterceptor interceptor = assertInstanceOf(SigV4WriterInterceptor.class, components.get(1));
        assertEquals("neptune-db", filter.getSigner().getServiceName());
        assertEquals("eu-west-1", filter.getSigner().getRegion());
        assertSame(filter.getSigner(), interceptor.getSigner());
    }

    @Test
    public void testTheServicesRegionWins()
    {
        AtomicInteger regionLookups = new AtomicInteger();
        List<Object> components = new NeptuneServiceExtension(AnonymousCredentialsProvider.create(), () -> { regionLookups.incrementAndGet(); return "eu-west-1"; }).
            getClientComponents(service(AWS.NeptuneService, "us-east-2"));

        assertEquals("us-east-2", ((SigV4RequestFilter)components.get(0)).getSigner().getRegion());
        assertEquals(0, regionLookups.get());
    }

    @Test
    public void testNoRegionInTheDescription()
    {
        assertNull(((NeptuneService)service(AWS.NeptuneService, null)).getRegion());
    }

    /** Off unless the deployment turns it on */
    @Test
    public void testDisabledByDefault()
    {
        NeptuneServiceExtension extension = new NeptuneServiceExtension(AnonymousCredentialsProvider.create(), () -> "eu-west-1");

        assertFalse(extension.isEnabled(servletContext(Map.of())));
        assertFalse(extension.isEnabled(servletContext(Map.of(AWS.enabled.getURI(), "false"))));
        assertTrue(extension.isEnabled(servletContext(Map.of(AWS.enabled.getURI(), "true"))));
    }

    /** ServiceLoader finds the extension through its META-INF/services entry */
    @Test
    public void testServiceLoaderFindsIt()
    {
        assertTrue(java.util.ServiceLoader.load(ServiceExtension.class).stream().anyMatch(p -> p.type() == NeptuneServiceExtension.class));
    }

}
