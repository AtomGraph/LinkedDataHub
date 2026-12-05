/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.server.util;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Property;
import org.apache.jena.rdf.model.RDFNode;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.rdf.model.Statement;
import org.apache.jena.vocabulary.OWL;
import org.apache.jena.vocabulary.OWL2;
import org.apache.jena.vocabulary.RDF;
import org.apache.jena.vocabulary.RDFS;

/**
 * What a package ontology may say about terms that are not its own, checked before it is imported into an application's.
 *
 * An application's ontology is the union of its own and its packages' (<code>owl:imports</code>), and a union takes
 * nothing back: whatever a package asserts holds for everything the application has, the other packages' data
 * included. A package therefore defines its own terms and only attaches to the others'. It may place its own class or
 * property under one of theirs, and attach to theirs what the platform reads off a class or a property (an action, a
 * constructor, a view, a constraint). It does not say what another vocabulary's term means: no axiom that gives it
 * a superclass or superproperty, a domain or range, an equivalent, an inverse, a disjoint or a characteristic.
 * Such an axiom changes what holds for every resource of that term, in every package that uses it.
 *
 * A term is the ontology's own if it says so (<code>rdfs:isDefinedBy</code> the ontology), or if it is a fragment of
 * the ontology's document, which is what a hash namespace means. A blank node is the ontology's own expression.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see PackageContract
 */
public class PackageOntologyContract
{

    /** Properties whose statement says what its subject means */
    public static final Set<Property> SUBJECT_AXIOMS = Set.of(
        RDFS.subClassOf, RDFS.subPropertyOf, RDFS.domain, RDFS.range,
        OWL2.propertyChainAxiom, OWL2.hasKey, OWL.unionOf, OWL.intersectionOf, OWL.complementOf, OWL2.disjointUnionOf);

    /** Properties whose statement says what both its subject and its object mean */
    public static final Set<Property> SYMMETRIC_AXIOMS = Set.of(
        OWL.equivalentClass, OWL.equivalentProperty, OWL.sameAs, OWL.inverseOf, OWL.disjointWith, OWL2.propertyDisjointWith);

    /** Classes a property is declared in to give it a characteristic */
    public static final Set<Resource> CHARACTERISTICS = Set.of(
        OWL.FunctionalProperty, OWL.InverseFunctionalProperty, OWL.TransitiveProperty, OWL.SymmetricProperty,
        OWL2.AsymmetricProperty, OWL2.ReflexiveProperty, OWL2.IrreflexiveProperty);

    /**
     * An axiom about a term the ontology does not define.
     *
     * @param term the term
     * @param statement the axiom, as Turtle would write it with full URIs
     */
    public record Violation(String term, String statement)
    {
        @Override
        public String toString()
        {
            return "locality: " + statement + " says what <" + term + "> means, which is not this ontology's to say";
        }
    }

    /**
     * Checks a package ontology.
     *
     * @param model the ontology's statements
     * @param ontologyURI the ontology's URI
     * @return violations, empty if the ontology says nothing about what another's terms mean
     */
    public static List<Violation> check(Model model, String ontologyURI)
    {
        List<Violation> violations = new ArrayList<>();
        Resource ontology = model.createResource(ontologyURI);

        model.listStatements().forEachRemaining(stmt ->
        {
            Resource subject = stmt.getSubject();
            RDFNode object = stmt.getObject();

            if (SUBJECT_AXIOMS.contains(stmt.getPredicate()) || (stmt.getPredicate().equals(RDF.type) && CHARACTERISTICS.contains(object)))
            {
                if (!own(subject, ontology)) violations.add(new Violation(subject.getURI(), turtle(stmt)));
            }
            else if (SYMMETRIC_AXIOMS.contains(stmt.getPredicate()))
            {
                if (!own(subject, ontology)) violations.add(new Violation(subject.getURI(), turtle(stmt)));
                else if (object.isURIResource() && !own(object.asResource(), ontology)) violations.add(new Violation(object.asResource().getURI(), turtle(stmt)));
            }
        });

        violations.sort(java.util.Comparator.comparing(Violation::statement));
        return violations;
    }

    /**
     * Returns true if a term is the ontology's own.
     *
     * @param term term
     * @param ontology the ontology
     * @return true if the ontology defines it
     */
    public static boolean own(Resource term, Resource ontology)
    {
        if (term.isAnon() || term.equals(ontology)) return true;
        if (term.hasProperty(RDFS.isDefinedBy, ontology)) return true;

        return document(term.getURI()).equals(document(ontology.getURI())) && term.getURI().indexOf('#') >= 0;
    }

    private static String document(String uri)
    {
        int hash = uri.indexOf('#');
        return hash < 0 ? uri : uri.substring(0, hash);
    }

    private static String turtle(Statement stmt)
    {
        return node(stmt.getSubject()) + " " + node(stmt.getPredicate()) + " " + node(stmt.getObject());
    }

    private static String node(RDFNode node)
    {
        if (node.isURIResource()) return "<" + node.asResource().getURI() + ">";
        return node.isAnon() ? "[]" : "\"" + node.asLiteral().getLexicalForm() + "\"";
    }

}
