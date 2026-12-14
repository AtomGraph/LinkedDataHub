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

import java.util.List;
import java.util.stream.Collectors;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFParser;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * What a package ontology claims: its axioms about another vocabulary's terms. Free on its own terms, a claim on
 * another's, refused on the platform's and the languages', and a conflict when two packages claim one term.
 */
public class PackageOntologyContractTest
{

    private static final String ONTOLOGY = "https://example.org/package/ns#";

    private static final String PREFIXES =
        "@prefix : <" + ONTOLOGY + "> .\n" +
        "@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .\n" +
        "@prefix owl: <http://www.w3.org/2002/07/owl#> .\n" +
        "@prefix skos: <http://www.w3.org/2004/02/skos/core#> .\n" +
        "@prefix ldh: <https://w3id.org/atomgraph/linkeddatahub#> .\n" +
        "@prefix spin: <http://spinrdf.org/spin#> .\n" +
        "@prefix ext: <https://example.org/slash/> .\n" +
        ": a owl:Ontology .\n";

    @Test
    public void testOwnTermsAndAttachmentsPass()
    {
        assertEquals(List.of(), terms(
            // its own terms, under another vocabulary's
            ":Inbox a owl:Class ; rdfs:subClassOf skos:Collection ; owl:disjointWith :Outbox .\n" +
            ":to a owl:ObjectProperty, owl:FunctionalProperty ; rdfs:subPropertyOf skos:related ; rdfs:domain :Inbox ; rdfs:range skos:Concept .\n" +
            // what the platform reads off another vocabulary's class or property
            "skos:Concept ldh:action :Delete ; spin:constraint :MissingLabel ; rdfs:label \"Concept\" .\n" +
            "skos:narrower ldh:view :Narrower .\n" +
            // a class expression of its own, and a term of a slash namespace it says it defines
            ":Either owl:equivalentClass [ owl:unionOf ( :Inbox :Outbox ) ] .\n" +
            "ext:Thing rdfs:isDefinedBy : ; rdfs:subClassOf skos:Concept .\n"));
    }

    @Test
    public void testAxiomsAboutForeignTermsAreClaims()
    {
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#Concept"), terms("skos:Concept rdfs:subClassOf :Inbox .\n"));
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#related"), terms("skos:related rdfs:range :Inbox .\n"));
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#related"), terms("skos:related rdfs:domain skos:Concept .\n"));
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#related"), terms("skos:related rdfs:subPropertyOf :to .\n"));
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#related"), terms("skos:related a owl:FunctionalProperty .\n"));
        // an equivalence reads both ways: every skos:Concept becomes an :Inbox
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#Concept"), terms(":Inbox owl:equivalentClass skos:Concept .\n"));
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#Concept"), terms("skos:Concept owl:disjointWith :Inbox .\n"));
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#related"), terms(":to owl:inverseOf skos:related .\n"));
        // a slash namespace's term nobody declared, and a document that is not a fragment of the ontology's
        assertEquals(List.of("https://example.org/slash/Thing"), terms("ext:Thing rdfs:subClassOf skos:Concept .\n"));
        assertEquals(List.of("https://example.org/package/ns"), terms("<https://example.org/package/ns> rdfs:subClassOf skos:Concept .\n"));
    }

    @Test
    public void testAClaimOnAnotherVocabularyIsNoBreach()
    {
        // a package for a vocabulary it did not write speaks for it where it is imported
        assertEquals(List.of(), reserved("skos:related rdfs:range skos:Concept .\n"));
        assertEquals(List.of(), reserved(":Inbox rdfs:subClassOf ldh:View ; ldh:action :Delete .\n"));
    }

    @Test
    public void testThePlatformsAndTheLanguagesTermsAreReserved()
    {
        assertEquals(List.of("https://w3id.org/atomgraph/linkeddatahub#View"), reserved("ldh:View rdfs:subClassOf :Inbox .\n"));
        assertEquals(List.of("https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Container"), reserved("<https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Container> owl:equivalentClass :Inbox .\n"));
        assertEquals(List.of("http://www.w3.org/2000/01/rdf-schema#label"), reserved("rdfs:label rdfs:domain :Inbox .\n"));
        assertEquals(List.of("http://www.w3.org/2002/07/owl#Thing"), reserved(":Inbox owl:equivalentClass owl:Thing .\n"));
    }

    @Test
    public void testTwoPackagesClaimingOneTermConflict()
    {
        java.util.Map<String, List<PackageOntologyContract.Claim>> claims = new java.util.LinkedHashMap<>();
        claims.put("a", claims("skos:related rdfs:range skos:Concept ; rdfs:domain skos:Concept .\nskos:broader rdfs:range skos:Concept .\n"));
        claims.put("b", claims("skos:related a owl:SymmetricProperty .\nskos:narrower rdfs:range skos:Concept .\n"));
        claims.put("c", claims(":Inbox rdfs:subClassOf skos:Collection .\nskos:related ldh:view :Related .\n"));

        List<PackageOntologyContract.Conflict> conflicts = PackageOntologyContract.conflicts(claims);
        // one conflict per term and pair; an attachment (c) claims nothing
        assertEquals(List.of("http://www.w3.org/2004/02/skos/core#related"), conflicts.stream().map(PackageOntologyContract.Conflict::term).collect(Collectors.toList()));
    }

    private static List<String> terms(String turtle)
    {
        return claims(turtle).stream().map(PackageOntologyContract.Claim::term).collect(Collectors.toList());
    }

    private static List<String> reserved(String turtle)
    {
        Model model = ModelFactory.createDefaultModel();
        RDFParser.fromString(PREFIXES + turtle, Lang.TURTLE).parse(model);
        return PackageOntologyContract.check(model, ONTOLOGY).stream().map(PackageOntologyContract.Claim::term).collect(Collectors.toList());
    }

    private static List<PackageOntologyContract.Claim> claims(String turtle)
    {
        Model model = ModelFactory.createDefaultModel();
        RDFParser.fromString(PREFIXES + turtle, Lang.TURTLE).parse(model);
        return PackageOntologyContract.claims(model, ONTOLOGY);
    }

}
