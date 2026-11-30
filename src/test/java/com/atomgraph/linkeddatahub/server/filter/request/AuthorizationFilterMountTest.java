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

import com.atomgraph.linkeddatahub.dataspaces.model.Mount;
import com.atomgraph.linkeddatahub.server.util.DocumentContext;
import com.atomgraph.linkeddatahub.vocabulary.ACL;
import jakarta.ws.rs.HttpMethod;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.core.UriInfo;
import java.net.URI;
import java.util.Optional;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.spy;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * A request for a mounted URI is authorized like any other, by its method, against the mount point: whatever it is
 * beneath a subtree mount point, and whether or not the store has a document there.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class AuthorizationFilterMountTest
{

    private static final URI MOUNT_POINT = URI.create("https://ops.example.com/archive/");
    private static final URI REQUESTED = URI.create("https://ops.example.com/archive/2026/o-1");

    private AuthorizationFilter filter;
    private ContainerRequestContext request;
    private DocumentContext context;
    private Model granted;

    @BeforeEach
    public void setUp()
    {
        Mount mount = mock(Mount.class);
        when(mount.getMountPoint()).thenReturn(MOUNT_POINT);

        filter = spy(new AuthorizationFilter());
        filter.mount = () -> Optional.of(mount);

        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getAbsolutePath()).thenReturn(REQUESTED);
        request = mock(ContainerRequestContext.class);
        when(request.getProperty(AuthorizationFilter.GROUP_MEMBERSHIPS)).thenReturn(new java.util.HashMap<>());
        when(request.getUriInfo()).thenReturn(uriInfo);
        when(request.getMethod()).thenReturn(HttpMethod.PUT);

        context = mock(DocumentContext.class);
        granted = ModelFactory.createDefaultModel();
        doReturn(context).when(filter).getDocumentContext(any(Resource.class));
        doReturn(granted).when(filter).authorize(any(Resource.class), any(DocumentContext.class), any(), any(Resource.class), any());
    }

    @Test
    public void aMountedRequestIsAuthorizedAsItsMountPoint()
    {
        Resource mountPoint = ResourceFactory.createResource(MOUNT_POINT.toString());

        assertSame(granted, filter.authorize(request, null, ACL.Write));

        verify(filter).getDocumentContext(mountPoint);
        verify(filter).authorize(eq(mountPoint), eq(context), any(), eq(ACL.Write), any());
        verify(filter, never()).getDocumentContext(ResourceFactory.createResource(REQUESTED.toString()));
    }

}
