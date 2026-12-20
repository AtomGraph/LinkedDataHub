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
package com.atomgraph.linkeddatahub.xsl;

import java.io.InputStream;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Set;
import java.util.TreeSet;
import java.util.stream.Collectors;
import javax.xml.parsers.DocumentBuilderFactory;
import org.apache.jena.query.QueryExecution;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.query.QuerySolution;
import org.apache.jena.query.ResultSet;
import org.apache.jena.query.Syntax;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.ModelFactory;
import org.apache.jena.riot.Lang;
import org.apache.jena.riot.RDFDataMgr;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.NodeList;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;

/**
 * Which views a page gets for a resource of given types: the lookup the client sends to the ontology
 * (<code>ldh:ontology-view-query</code> in <code>client/block.xsl</code>), run as the stylesheet holds it.
 * A view is attached to a property; the property's domain and range, or a class's restriction on the property, say on
 * whose pages it shows.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public class OntologyViewQueryTest
{

    private static final Path STYLESHEET = Path.of("src/main/webapp/static/com/atomgraph/linkeddatahub/xsl/client/block.xsl");
    private static final String XSL_NS = "http://www.w3.org/1999/XSL/Transform";
    private static final String VARIABLE = "ldh:ontology-view-query";
    private static final String ONTOLOGY = "ontology-views.ttl";
    private static final String NS = "https://example.org/ns#";
    private static final String SCHEMA = "https://schema.org/";

    private static String queryString;
    private static Model ontology;

    @BeforeAll
    public static void init() throws Exception
    {
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(true);
        Document stylesheet = factory.newDocumentBuilder().parse(STYLESHEET.toFile());
        NodeList variables = stylesheet.getElementsByTagNameNS(XSL_NS, "variable");
        for (int i = 0; i < variables.getLength(); i++)
        {
            Element variable = (Element)variables.item(i);
            if (VARIABLE.equals(variable.getAttribute("name"))) queryString = variable.getTextContent();
        }
        assertNotNull(queryString, STYLESHEET + " declares no " + VARIABLE);

        ontology = ModelFactory.createDefaultModel();
        try (InputStream ttl = OntologyViewQueryTest.class.getResourceAsStream(ONTOLOGY))
        {
            assertNotNull(ttl, ONTOLOGY + " is not on the test classpath");
            RDFDataMgr.read(ontology, ttl, Lang.TURTLE);
        }
    }

    /** The query is SPARQL 1.1 as it stands, with no types to look up yet */
    @Test
    public void testQueryIsSPARQL11()
    {
        QueryFactory.create(queryString, Syntax.syntaxSPARQL_11);
        QueryFactory.create(queryString + " VALUES ?type { <" + NS + "Book> }", Syntax.syntaxSPARQL_11);
    }

    @Test
    public void testViewByDomain()
    {
        assertEquals(Set.of("Borrower borrowedBy false Member"), views(NS + "Loan"));
    }

    @Test
    public void testInverseViewByRange()
    {
        assertEquals(Set.of("LoansOfMember borrowedBy true Loan showWhenEmpty"), views(NS + "Member"));
    }

    @Test
    public void testInverseViewByUnionRange()
    {
        assertEquals(Set.of("BooksKept keptIn true Book"), views(NS + "Archive"));
        assertEquals(Set.of("BooksKept keptIn true Book"), views(NS + "Library"));
    }

    /** The values' class of each restriction is what its view constructs; a domain alone leaves that to the range */
    @Test
    public void testViewByRestriction()
    {
        assertEquals(Set.of("Authors author false Person", "Publishers publisher false Press"), views(NS + "Book"));
        assertEquals(Set.of("Authors author false Person", "Authors author false Organization"), views(NS + "Report"));
        assertEquals(Set.of("Publishers publisher false Organization"), views(NS + "Magazine"));
    }

    @Test
    public void testViewByRestrictionWithoutValuesClass()
    {
        assertEquals(Set.of("Authors author false -"), views(NS + "Pamphlet"));
    }

    /** The restricted classes are what the inverse view constructs */
    @Test
    public void testInverseViewByRestriction()
    {
        assertEquals(Set.of("WorksOfAuthor author true Book", "WorksOfAuthor author true Report"), views(SCHEMA + "Person"));
        assertEquals(Set.of("WorksOfAuthor author true Report"), views(SCHEMA + "Organization"));
    }

    @Test
    public void testInverseViewByRestrictionOfUnnamedClass()
    {
        assertEquals(Set.of("WorksOfAuthor author true -"), views(NS + "Editor"));
    }

    @Test
    public void testSubclassInheritsNoView()
    {
        assertEquals(Set.of(), views(NS + "Novel"));
        assertEquals(views(NS + "Book"), views(NS + "Novel", NS + "Book"));
    }

    @Test
    public void testClassWithoutViews()
    {
        assertEquals(Set.of(), views(NS + "Press"));
        assertEquals(Set.of(), views(NS + "Shelf"));
    }

    @Test
    public void testViewsOfEveryType()
    {
        assertEquals(Set.of("Borrower borrowedBy false Member", "LoansOfMember borrowedBy true Loan showWhenEmpty", "WorksOfAuthor author true Book", "WorksOfAuthor author true Report"),
            views(NS + "Loan", NS + "Member", SCHEMA + "Person"));
    }

    /**
     * The rows the lookup answers for a resource of the given types, each as
     * <samp>view property inverse class-to-construct [showWhenEmpty]</samp> in local names.
     * The types are appended as the client appends them (<code>client/hooks.xsl</code>).
     */
    private static Set<String> views(String... types)
    {
        String values = " VALUES ?type { " + Arrays.stream(types).map(type -> "<" + type + ">").collect(Collectors.joining(" ")) + " }";
        Set<String> rows = new TreeSet<>();

        try (QueryExecution qex = QueryExecution.create(QueryFactory.create(queryString + values, Syntax.syntaxSPARQL_11), ontology))
        {
            ResultSet results = qex.execSelect();
            while (results.hasNext())
            {
                QuerySolution solution = results.next();
                String row = solution.getResource("block").getLocalName() + " " +
                    solution.getResource("property").getLocalName() + " " +
                    solution.getLiteral("inverse").getBoolean() + " " +
                    (solution.contains("forClass") ? solution.getResource("forClass").getLocalName() : "-") +
                    (solution.contains("showWhenEmpty") && solution.getLiteral("showWhenEmpty").getBoolean() ? " showWhenEmpty" : "");
                rows.add(row);
            }
        }

        return rows;
    }

}
