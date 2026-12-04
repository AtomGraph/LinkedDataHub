/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.atomgraph.linkeddatahub.rdf;

import com.atomgraph.linkeddatahub.rdf.vocabulary.LDH;
import java.net.URI;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Resource;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * A service description says {@code ldh:dereferenceable false} only when asked to, and nothing otherwise.
 */
public class ServicesTest
{

    private static final URI TARGET = URI.create("https://localhost:4443/some/");
    private static final URI ENDPOINT = URI.create("https://sparql.example/sparql");

    @Test
    public void aServiceStatesNothingAboutDereferencingByDefault()
    {
        Model model = Services.service(TARGET, "#service", "A service", ENDPOINT, null, null, null, null);

        assertFalse(model.contains(null, LDH.dereferenceable, (org.apache.jena.rdf.model.RDFNode)null));
    }

    @Test
    public void aServiceWhoseResourcesHaveNoDocumentsSaysSo()
    {
        Model model = Services.service(TARGET, "#service", "A service", ENDPOINT, null, null, null, null, false);
        Resource service = model.createResource(TARGET.resolve("#service").toString());

        assertTrue(model.contains(service, LDH.dereferenceable, model.createTypedLiteral(false)));
    }

}
