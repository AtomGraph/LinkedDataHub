/**
 *  Copyright 2019 Martynas Jusevičius <martynas@atomgraph.com>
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

import org.apache.jena.ontapi.OntModelFactory;
import org.apache.jena.ontapi.OntSpecification;
import org.apache.jena.ontapi.model.OntModel;
import org.apache.jena.rdf.model.Property;

import org.apache.jena.rdf.model.Resource;

/**
 * VoID vocabulary.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class VoID {

    static
    {
        org.apache.jena.sys.JenaSystem.init(); // ensure Jena (RDFS vocab) is initialized before ontapi touches it
    }
    
    /** The RDF model that holds the vocabulary terms */
    private static OntModel m_model = OntModelFactory.createModel(OntSpecification.OWL2_FULL_MEM);
    
    /** The namespace of the vocabulary as a string */
    public static final String NS = "http://rdfs.org/ns/void#";
    
    /**
     * The namespace of the vocabulary as a string
     * 
     * @return namespace URI
     * @see #NS
     */
    public static String getURI()
    {
        return NS;
    }
    
    /** The namespace of the vocabulary as a resource */
    public static final Resource NAMESPACE = m_model.createResource( NS );
    
    /** Dataset class */
    public static final Resource Dataset = m_model.createOntClass( NS + "Dataset" );

    /** Triples property */
    public static final Property triples = m_model.createDataProperty( NS + "triples" );
    
    /** Distinct subject property */
    public static final Property distinctSubjects = m_model.createDataProperty( NS + "distinctSubjects" );

    /** In dataset property */
    public static final Property inDataset = m_model.createObjectProperty( NS + "inDataset" );

    /** Class property */
    public static final Property _class = m_model.createObjectProperty( NS + "class" );

    /** Class partition property */
    public static final Property classPartition = m_model.createObjectProperty( NS + "classPartition" );

    /** Entities property */
    public static final Property entities = m_model.createDataProperty( NS + "entities" );

    /** SPARQL endpoint property */
    public static final Property sparqlEndpoint = m_model.createObjectProperty( NS + "sparqlEndpoint" );

}
