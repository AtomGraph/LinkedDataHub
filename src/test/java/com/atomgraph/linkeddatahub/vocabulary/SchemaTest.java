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
package com.atomgraph.linkeddatahub.vocabulary;

import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.OWL;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

/**
 * The schema.org action terms {@link Schema} holds: each its IRI in the namespace, the four statuses individuals of
 * schema:ActionStatusType.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class SchemaTest
{

    @Test
    public void termsAreTheirIris()
    {
        assertEquals("https://schema.org/Action", Schema.Action.getURI());
        assertEquals("https://schema.org/ChooseAction", Schema.ChooseAction.getURI());
        assertEquals("https://schema.org/actionStatus", Schema.actionStatus.getURI());
        assertEquals("https://schema.org/object", Schema.object.getURI());
        assertEquals("https://schema.org/result", Schema.result.getURI());
        assertEquals("https://schema.org/actionOption", Schema.actionOption.getURI());
        assertTrue(Schema.ChooseAction.hasProperty(RDF.type, OWL.Class));
        assertTrue(Schema.actionStatus.hasProperty(RDF.type, OWL.ObjectProperty));
    }

    @Test
    public void theStatusesAreActionStatusTypes()
    {
        for (Resource status : List.of(Schema.PotentialActionStatus, Schema.ActiveActionStatus, Schema.CompletedActionStatus, Schema.FailedActionStatus))
        {
            assertTrue(status.getURI().startsWith(Schema.NS), status.getURI());
            assertTrue(status.hasProperty(RDF.type, Schema.ActionStatusType), status + " is a schema:ActionStatusType");
        }
    }

}
