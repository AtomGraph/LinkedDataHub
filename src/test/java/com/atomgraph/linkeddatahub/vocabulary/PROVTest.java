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

import org.apache.jena.rdf.model.Property;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.vocabulary.OWL;
import org.apache.jena.vocabulary.RDF;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/**
 * The PROV-O terms {@link PROV} holds: each its IRI in the namespace, typed as the class or the object property it is.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class PROVTest
{

    @Test
    public void classesAreTheirIrisTypedAsClasses()
    {
        Map<String, Resource> classes = Map.of("Entity", PROV.Entity, "Activity", PROV.Activity, "Agent", PROV.Agent,
            "SoftwareAgent", PROV.SoftwareAgent, "Person", PROV.Person, "Organization", PROV.Organization, "Plan", PROV.Plan);
        classes.forEach((name, term) -> {
            assertEquals(PROV.NS + name, term.getURI());
            assertTrue(term.hasProperty(RDF.type, OWL.Class), "PROV." + name + " is an owl:Class");
        });
    }

    @Test
    public void relationsAreTheirIrisTypedAsObjectProperties()
    {
        Map<String, Property> properties = Map.of("used", PROV.used, "wasAssociatedWith", PROV.wasAssociatedWith,
            "wasInformedBy", PROV.wasInformedBy, "actedOnBehalfOf", PROV.actedOnBehalfOf, "wasEndedBy", PROV.wasEndedBy,
            "wasGeneratedBy", PROV.wasGeneratedBy, "wasDerivedFrom", PROV.wasDerivedFrom, "wasAttributedTo", PROV.wasAttributedTo);
        properties.forEach((name, term) -> {
            assertEquals(PROV.NS + name, term.getURI());
            assertTrue(term.hasProperty(RDF.type, OWL.ObjectProperty), "PROV." + name + " is an owl:ObjectProperty");
        });
    }

}
