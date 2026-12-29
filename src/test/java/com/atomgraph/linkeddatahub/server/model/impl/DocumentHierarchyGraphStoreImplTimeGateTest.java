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
import com.atomgraph.linkeddatahub.client.GitRepositoryClient;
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
import jakarta.ws.rs.ext.Providers;
import java.net.URI;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import org.apache.jena.ontapi.OntModelFactory;
import org.apache.jena.ontapi.OntSpecification;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * The TimeGate of a document asked for its most recent Memento: it tells a commit on its way from one that failed.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class DocumentHierarchyGraphStoreImplTimeGateTest
{

    private static final String APP = "urn:linkeddatahub:apps/end-user";
    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final URI DOC = URI.create("https://localhost:4443/doc/");

    private GraphVersioningService versioning;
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
        params.putSingle(DocumentHierarchyGraphStoreImpl.TIMEGATE_PARAM_NAME, "");
        when(uriInfo.getQueryParameters()).thenReturn(params);

        gs = new DocumentHierarchyGraphStoreImpl(mock(Request.class), uriInfo, new MediaTypes(), dataspace,
            Optional.of(OntModelFactory.createModel(OntSpecification.OWL2_FULL_MEM)), Optional.of(service),
            mock(SecurityContext.class), Optional.empty(), mock(Providers.class), system, mock(HttpHeaders.class));
    }

    /** A commit on its way: come back (503 with Retry-After). */
    @Test
    public void testPendingCommitAsksToComeBack()
    {
        when(versioning.isCommitPending(DOC)).thenReturn(true);
        when(versioning.getCommitBacklog(APP)).thenReturn(3);

        Response response = gs.get();

        assertEquals(503, response.getStatus());
        assertEquals("3", response.getHeaderString(HttpHeaders.RETRY_AFTER));
        assertTrue(response.getHeaderString(HttpHeaders.CACHE_CONTROL).contains("no-store"));
    }

    /** A failed commit: waiting will not help, so 500, saying why, with no Retry-After. */
    @Test
    public void testFailedCommitIsSaidWithoutRetryAfter()
    {
        when(versioning.isCommitFailed(DOC)).thenReturn(true);

        Response response = gs.get();

        assertEquals(500, response.getStatus());
        assertNull(response.getHeaderString(HttpHeaders.RETRY_AFTER));
        assertTrue(response.getHeaderString(HttpHeaders.CACHE_CONTROL).contains("no-store"));
        assertNotNull(response.getEntity());
        assertTrue(response.getEntity().toString().contains("could not be recorded"));
    }

    /** Otherwise the most recent Memento is the one the service selects without a datetime. */
    @Test
    public void testRedirectsToTheMostRecentMemento()
    {
        when(versioning.getMemento(APP, BASE, DOC, null)).thenReturn(Optional.of(new GitRepositoryClient.CommitInfo("abc123", Instant.parse("2026-12-10T10:00:00Z"), "agent")));

        Response response = gs.get();

        assertEquals(302, response.getStatus());
        assertEquals(URI.create(DOC + "?version=abc123"), response.getLocation());
    }

}
