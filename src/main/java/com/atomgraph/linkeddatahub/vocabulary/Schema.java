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
 * schema.org vocabulary: the action terms a client of the platform describes what it does with - an action, where it is
 * (its status), what it is about and what it results in, and a choice between options.
 * 
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class Schema
{

    static
    {
        org.apache.jena.sys.JenaSystem.init(); // ensure Jena (RDFS vocab) is initialized before ontapi touches it
    }

    /** The RDF model that holds the vocabulary terms */
    private static OntModel m_model = OntModelFactory.createModel(OntSpecification.OWL2_FULL_MEM);
    
    /** The namespace of the vocabulary as a string */
    public static final String NS = "https://schema.org/";
    
    /**
     * The namespace of the vocabulary as a string.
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

    /** Action class */
    public static final Resource Action = m_model.createOntClass( NS + "Action" );

    /** Choose action class */
    public static final Resource ChooseAction = m_model.createOntClass( NS + "ChooseAction" );

    /** Action status type class */
    public static final org.apache.jena.ontapi.model.OntClass ActionStatusType = m_model.createOntClass( NS + "ActionStatusType" );

    /** Potential action status: the action is described but not started */
    public static final Resource PotentialActionStatus = m_model.createIndividual( NS + "PotentialActionStatus", ActionStatusType );

    /** Active action status: the action is under way */
    public static final Resource ActiveActionStatus = m_model.createIndividual( NS + "ActiveActionStatus", ActionStatusType );

    /** Completed action status: the action ended as it should */
    public static final Resource CompletedActionStatus = m_model.createIndividual( NS + "CompletedActionStatus", ActionStatusType );

    /** Failed action status: the action ended without doing what it should */
    public static final Resource FailedActionStatus = m_model.createIndividual( NS + "FailedActionStatus", ActionStatusType );

    /** Action status property */
    public static final Property actionStatus = m_model.createObjectProperty( NS + "actionStatus" );

    /** Object property: what the action is about */
    public static final Property object = m_model.createObjectProperty( NS + "object" );

    /** Result property: what the action results in */
    public static final Property result = m_model.createObjectProperty( NS + "result" );

    /** Action option property: an option a choose action chooses between */
    public static final Property actionOption = m_model.createDataProperty( NS + "actionOption" );

}
