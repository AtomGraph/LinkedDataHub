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
package com.atomgraph.linkeddatahub.server.model.impl;

import com.atomgraph.core.MediaTypes;
import com.atomgraph.linkeddatahub.Application;
import com.atomgraph.linkeddatahub.client.GraphStoreClient;
import com.atomgraph.linkeddatahub.dataspaces.model.Dataspace;
import com.atomgraph.linkeddatahub.model.Service;
import com.atomgraph.linkeddatahub.model.ServiceContext;
import com.atomgraph.linkeddatahub.server.util.GraphVersioningService;
import jakarta.ws.rs.core.HttpHeaders;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.Request;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.SecurityContext;
import jakarta.ws.rs.core.UriBuilder;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.core.Variant;
import jakarta.ws.rs.ext.Providers;
import java.net.URI;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import org.apache.jena.ontapi.OntModelFactory;
import org.apache.jena.ontapi.OntSpecification;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.vocabulary.DCTerms;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * A conditional request for a version of a document: one whose datetime the versioning service holds is answered
 * from its entity tag, which is derived from the commit SHA requested, without reading the version.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class DocumentHierarchyGraphStoreImplVersionTest
{

    private static final String APP = "urn:linkeddatahub:apps/end-user";
    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final URI DOC = URI.create("https://localhost:4443/doc/");

    private static final String SHA = "0123456789abcdef0123456789abcdef01234567";
    private static final Instant COMMITTED = Instant.parse("2026-12-10T10:00:00Z");

    private GraphVersioningService versioning;
    private HttpHeaders httpHeaders;
    private DocumentHierarchyGraphStoreImpl gs;

    @BeforeEach
    public void setUp()
    {
        ServiceContext serviceContext = mock(ServiceContext.class);
        GraphStoreClient store = mock(GraphStoreClient.class);
        when(serviceContext.getGraphStoreClient()).thenReturn(store);
        when(serviceContext.getUncachedGraphStoreClient()).thenReturn(store);
        Service service = mock(Service.class);

        versioning = mock(GraphVersioningService.class);
        Application system = mock(Application.class);
        when(system.getServiceContext(service)).thenReturn(serviceContext);
        when(system.getGraphVersioningService()).thenReturn(versioning);
        when(system.getSecretaryWebIDURI()).thenReturn(URI.create("https://localhost:4443/acl/agents/secretary/#this"));

        Dataspace dataspace = mock(Dataspace.class);
        when(dataspace.getURI()).thenReturn(APP);
        when(dataspace.getMaker()).thenReturn(org.apache.jena.rdf.model.ResourceFactory.createResource("https://localhost:4443/acl/agents/owner/#this"));
        when(dataspace.getBaseURI()).thenReturn(BASE);

        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getAbsolutePath()).thenReturn(DOC);
        when(uriInfo.getBaseUri()).thenReturn(BASE);
        when(uriInfo.getBaseUriBuilder()).thenAnswer(inv -> UriBuilder.fromUri(BASE));
        when(uriInfo.getAbsolutePathBuilder()).thenAnswer(inv -> UriBuilder.fromUri(DOC));
        MultivaluedHashMap<String, String> params = new MultivaluedHashMap<>();
        params.putSingle(DocumentHierarchyGraphStoreImpl.VERSION_PARAM_NAME, SHA);
        when(uriInfo.getQueryParameters()).thenReturn(params);

        // the request selects the first variant offered, whatever it accepts
        Request request = mock(Request.class);
        when(request.getMethod()).thenReturn("GET");
        when(request.selectVariant(any())).thenAnswer(inv -> inv.<List<Variant>>getArgument(0).get(0));
        httpHeaders = mock(HttpHeaders.class);
        when(httpHeaders.getAcceptableLanguages()).thenReturn(List.of());

        Model graph = ModelFactory.createDefaultModel();
        graph.add(graph.createResource(DOC.toString()), DCTerms.title, "Doc");
        when(versioning.getVersion(APP, BASE, DOC, SHA)).thenReturn(Optional.of(new GraphVersioningService.Version(graph, COMMITTED)));
        when(versioning.getKnownVersionDatetime(anyString(), any(), anyString())).thenReturn(Optional.empty());

        gs = new DocumentHierarchyGraphStoreImpl(request, uriInfo, new MediaTypes(), dataspace,
            Optional.of(OntModelFactory.createModel(OntSpecification.OWL2_FULL_MEM)), Optional.of(service),
            mock(SecurityContext.class), Optional.empty(), mock(Providers.class), system, httpHeaders);
    }

    /** The tag a version is served with. */
    private String tag()
    {
        Response response = gs.get();
        assertEquals(200, response.getStatus());
        return response.getEntityTag().toString();
    }

    /** Held: 304 with the headers of a version read, and the version is not read. */
    @Test
    public void testHeldVersionIsNotModifiedWithoutReadingIt()
    {
        String tag = tag();
        org.mockito.Mockito.clearInvocations(versioning);
        when(httpHeaders.getHeaderString(HttpHeaders.IF_NONE_MATCH)).thenReturn(tag);
        when(versioning.getKnownVersionDatetime(APP, DOC, SHA)).thenReturn(Optional.of(COMMITTED));

        Response response = gs.get();

        assertEquals(304, response.getStatus());
        assertEquals(tag, response.getEntityTag().toString());
        assertEquals("Thu, 10 Dec 2026 10:00:00 GMT", response.getHeaderString("Memento-Datetime"));
        assertTrue(response.getHeaderString(HttpHeaders.CACHE_CONTROL).contains("immutable"));
        assertTrue(response.getHeaderString(HttpHeaders.CACHE_CONTROL).contains("max-age=" + GraphVersioningService.IMMUTABLE_MAX_AGE));
        verify(versioning, never()).getVersion(anyString(), any(), any(), anyString());
    }

    /** The same answer as when the version is read, which is what happens when it is not held. */
    @Test
    public void testVersionNotHeldIsReadAndNotModified()
    {
        String tag = tag();
        org.mockito.Mockito.clearInvocations(versioning);
        when(httpHeaders.getHeaderString(HttpHeaders.IF_NONE_MATCH)).thenReturn(tag);

        Response response = gs.get();

        assertEquals(304, response.getStatus());
        assertEquals(tag, response.getEntityTag().toString());
        assertEquals("Thu, 10 Dec 2026 10:00:00 GMT", response.getHeaderString("Memento-Datetime"));
        assertTrue(response.getHeaderString(HttpHeaders.CACHE_CONTROL).contains("immutable"));
        verify(versioning).getVersion(APP, BASE, DOC, SHA);
    }

    /** A tag that is not the version's does not validate it: the version is read and served. */
    @Test
    public void testAnotherTagIsServedTheVersion()
    {
        String tag = tag();
        when(httpHeaders.getHeaderString(HttpHeaders.IF_NONE_MATCH)).thenReturn("\"" + SHA + "\"");
        when(versioning.getKnownVersionDatetime(APP, DOC, SHA)).thenReturn(Optional.of(COMMITTED));
        assertNotEquals("\"" + SHA + "\"", tag, "the tag is derived per variant, not the bare SHA");

        Response response = gs.get();

        assertEquals(200, response.getStatus());
        assertEquals(tag, response.getEntityTag().toString());
        assertNotNull(response.getEntity());
    }

    /** Without a precondition the service is not asked what it holds: the version is read. */
    @Test
    public void testUnconditionalRequestReadsTheVersion()
    {
        Response response = gs.get();

        assertEquals(200, response.getStatus());
        verify(versioning, never()).getKnownVersionDatetime(anyString(), any(), anyString());
        verify(versioning).getVersion(APP, BASE, DOC, SHA);
    }

}
