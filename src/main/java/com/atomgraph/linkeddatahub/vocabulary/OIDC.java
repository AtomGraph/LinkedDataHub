package com.atomgraph.linkeddatahub.vocabulary;

import org.apache.jena.ontapi.OntModelFactory;
import org.apache.jena.ontapi.OntSpecification;
import org.apache.jena.ontapi.model.OntModel;
import org.apache.jena.rdf.model.Property;

import org.apache.jena.rdf.model.Resource;

/**
 * Vocabulary of the OpenID Connect logins configured by their issuers.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class OIDC
{

    static
    {
        org.apache.jena.sys.JenaSystem.init(); // ensure Jena (RDFS vocab) is initialized before ontapi touches it
    }

    /** The RDF model that holds the vocabulary terms */
    private static OntModel m_model = OntModelFactory.createModel(OntSpecification.OWL2_FULL_MEM);

    /** The namespace of the vocabulary as a string */
    public static final String NS = "https://w3id.org/atomgraph/linkeddatahub/services/oidc#";

    /**
     * The namespace of the vocabulary as a string
     *
     * @return URI string
     * @see #NS
     */
    public static String getURI()
    {
        return NS;
    }

    /** The namespace of the vocabulary as a resource */
    public static final Resource NAMESPACE = m_model.createResource( NS );

    /** The providers to log in with, in the order of their login buttons: a parameter of the stylesheets, each provider a map of
     * its <code>name</code> and <code>label</code> */
    public static final Property providers = m_model.createDataProperty( NS + "providers" );

}
