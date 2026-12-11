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
package com.atomgraph.linkeddatahub.resource;

import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.core.MultivaluedHashMap;
import jakarta.ws.rs.core.UriInfo;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.CALLS_REAL_METHODS;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * Tests that the namespace endpoint's 405 names the methods it allows, and that it has no versions.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class NamespaceTest
{

    @Test
    public void testUpdateNotAllowedCarriesAllow()
    {
        NotAllowedException ex = mock(Namespace.class, CALLS_REAL_METHODS).updateNotAllowed();

        assertEquals(405, ex.getResponse().getStatus());
        assertEquals(Set.of("GET", "HEAD", "OPTIONS", "POST"), ex.getResponse().getAllowedMethods());
    }

    private static UriInfo uriInfo(String param, String value)
    {
        MultivaluedHashMap<String, String> params = new MultivaluedHashMap<>();
        if (param != null) params.putSingle(param, value);
        UriInfo uriInfo = mock(UriInfo.class);
        when(uriInfo.getQueryParameters()).thenReturn(params);
        return uriInfo;
    }

    /**
     * The endpoint is not a document and has no versions: a Memento, TimeMap or TimeGate request is not found rather
     * than answered with the current ontology.
     *
     * @param param the Memento parameter
     */
    @ParameterizedTest
    @ValueSource(strings = { "version", "timemap", "timegate" })
    public void testMementoRequestIsNotFound(String param)
    {
        NotFoundException ex = assertThrows(NotFoundException.class, () -> Namespace.checkNotVersioned(uriInfo(param, "abc123")));

        assertEquals(404, ex.getResponse().getStatus());
    }

    @Test
    public void testQueryIsNotRefused()
    {
        assertDoesNotThrow(() -> Namespace.checkNotVersioned(uriInfo("query", "ASK {}")));
        assertDoesNotThrow(() -> Namespace.checkNotVersioned(uriInfo(null, null)));
    }

}
