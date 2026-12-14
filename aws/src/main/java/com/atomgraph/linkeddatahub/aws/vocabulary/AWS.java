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
package com.atomgraph.linkeddatahub.aws.vocabulary;

import org.apache.jena.rdf.model.Property;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.ResourceFactory;

/**
 * The AWS vocabulary: how a service description says that its store is an AWS one.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class AWS
{

    /** The namespace of the vocabulary as a string */
    public static final String NS = "https://w3id.org/atomgraph/linkeddatahub/aws#";

    /**
     * Returns the namespace of the vocabulary.
     *
     * @return namespace URI
     */
    public static String getURI()
    {
        return NS;
    }

    /** The namespace of the vocabulary as a resource */
    public static final Resource NAMESPACE = ResourceFactory.createResource(NS);

    /** A SPARQL service that is a Neptune cluster with IAM authentication: its requests are signed */
    public static final Resource NeptuneService = ResourceFactory.createResource(NS + "NeptuneService");

    /** The AWS region of the service, where it is not the one the platform itself runs in */
    public static final Property region = ResourceFactory.createProperty(NS, "region");

    /** The init parameter that enables the extension, set from <code>ENABLE_AWS</code> */
    public static final Property enabled = ResourceFactory.createProperty(NS, "enabled");

}
