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
 * What a package ontology says about terms it does not define, read before it is imported into an application's.
 *
 * An application's ontology is the union of its own and its packages' (<code>owl:imports</code>), and a union takes
 * nothing back: whatever a package asserts holds for everything the application has, the other packages' data
 * included. An axiom that says what a term means - its superclass or superproperty, its domain or range, an
 * equivalent, an inverse, a disjoint, a characteristic - changes what holds for every resource of that term.
 *
 * A package may say that of its own terms freely. Of another vocabulary's term it may too, and that is a
 * <em>claim</em> on the term: the package speaks for it in the applications that import the package, which is what
 * importing a package for SKOS or ActivityStreams means. A claim has two limits. The platform's own terms and the
 * languages' (RDF, RDFS, OWL, XSD) are nobody's to claim: {@link #check}. And a term has one package speaking for it
 * in an application, since two would each change what the other's data means: {@link #conflicts}, over the
 * {@link #claims} of an import set, as {@link PackageContract#conflicts} compares what stylesheets claim.
 *
 * Attaching to a term what the platform reads off it (an action, a constructor, a view, a constraint, a label) is no
 * claim, and placing an own term under another's is an axiom about the own term.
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
     * The documents whose terms no package claims: the languages an ontology is written in and the platform's own
     * vocabularies. A term is one of theirs when it is a fragment of the document, as an ontology's own terms are told.
     */
    public static final Set<String> RESERVED = Set.of(
        document(RDF.uri), document(RDFS.uri), document(OWL.NS), document(org.apache.jena.vocabulary.XSD.NS),
        document(com.atomgraph.linkeddatahub.vocabulary.LDH.NS), document(com.atomgraph.linkeddatahub.vocabulary.LDS.NS),
        document(com.atomgraph.linkeddatahub.vocabulary.DH.NS), document(com.atomgraph.linkeddatahub.vocabulary.Default.NS),
        document(com.atomgraph.linkeddatahub.vocabulary.ACL.NS), document(PackageContract.AC_NS));

    /**
     * An axiom about a term the ontology does not define: the ontology claims the term.
     *
     * @param term the term
     * @param statement the axiom, as Turtle would write it with full URIs
     */
    public record Claim(String term, String statement)
    {
        @Override
        public String toString()
        {
            return statement + " says what <" + term + "> means";
        }
    }

    /**
     * Two packages that claim the same term: each says what it means, for the other's data too.
     *
     * @param term the term both claim
     * @param first one ontology, as the caller named it, and its axiom
     * @param second the other, and its axiom
     */
    public record Conflict(String term, String first, String second)
    {
        @Override
        public String toString()
        {
            return "claims (ontology): " + first + " and " + second + " both say what <" + term + "> means";
        }
    }

    /**
     * Returns what a package ontology claims: its axioms about terms it does not define.
     *
     * @param model the ontology's statements
     * @param ontologyURI the ontology's URI
     * @return claims, ordered by statement; empty if the ontology says what only its own terms mean
     */
    public static List<Claim> claims(Model model, String ontologyURI)
    {
        List<Claim> claims = new ArrayList<>();
        Resource ontology = model.createResource(ontologyURI);

        model.listStatements().forEachRemaining(stmt ->
        {
            Resource subject = stmt.getSubject();
            RDFNode object = stmt.getObject();

            if (SUBJECT_AXIOMS.contains(stmt.getPredicate()) || (stmt.getPredicate().equals(RDF.type) && CHARACTERISTICS.contains(object)))
            {
                if (!own(subject, ontology)) claims.add(new Claim(subject.getURI(), turtle(stmt)));
            }
            else if (SYMMETRIC_AXIOMS.contains(stmt.getPredicate()))
            {
                if (!own(subject, ontology)) claims.add(new Claim(subject.getURI(), turtle(stmt)));
                else if (object.isURIResource() && !own(object.asResource(), ontology)) claims.add(new Claim(object.asResource().getURI(), turtle(stmt)));
            }
        });

        claims.sort(java.util.Comparator.comparing(Claim::statement));
        return claims;
    }

    /**
     * Checks a package ontology alone: the claims it makes on terms no package may claim.
     *
     * @param model the ontology's statements
     * @param ontologyURI the ontology's URI
     * @return the claims on reserved terms, empty if there are none
     */
    public static List<Claim> check(Model model, String ontologyURI)
    {
        return claims(model, ontologyURI).stream().filter(claim -> reserved(claim.term())).collect(java.util.stream.Collectors.toList());
    }

    /**
     * Compares what the ontologies of one import set claim, pair by pair.
     *
     * @param claims what each ontology claims (see {@link #claims}), by a name for it, in a stable order
     * @return a conflict for every term two of them claim
     */
    public static List<Conflict> conflicts(java.util.Map<String, List<Claim>> claims)
    {
        List<Conflict> conflicts = new ArrayList<>();
        List<String> names = new ArrayList<>(claims.keySet());

        for (int i = 0; i < names.size(); i++)
            for (int j = i + 1; j < names.size(); j++)
            {
                java.util.Set<String> reported = new java.util.HashSet<>();
                for (Claim claim : claims.get(names.get(i)))
                    for (Claim other : claims.get(names.get(j)))
                        if (claim.term().equals(other.term()) && reported.add(claim.term()))
                            conflicts.add(new Conflict(claim.term(), names.get(i) + " (" + claim.statement() + ")", names.get(j) + " (" + other.statement() + ")"));
            }

        return conflicts;
    }

    /**
     * Returns true if a term is the platform's or the language's.
     *
     * @param term term URI
     * @return true if no package may claim it
     */
    public static boolean reserved(String term)
    {
        return term.indexOf('#') >= 0 && RESERVED.contains(document(term));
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
