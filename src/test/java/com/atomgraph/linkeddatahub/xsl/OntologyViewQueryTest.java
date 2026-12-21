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
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Set;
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
import org.apache.jena.sparql.util.FmtUtils;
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
 * A view names the classes it applies to, and shows for their instances and those of their subclasses.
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
    public void testViewOfClass()
    {
        assertEquals(List.of("LoansPerYear \"Loans per year\"", "Subjects \"Subjects\""), views(NS + "Library"));
    }

    @Test
    public void testViewOfSeveralClasses()
    {
        assertEquals(List.of("Subjects \"Subjects\""), views(NS + "Archive"));
        assertEquals(List.of("Subjects \"Subjects\""), views(NS + "Archive", NS + "Shelf"));
    }

    /** A view that matches by the class itself and by its superclass has the rows of its titles, not one for each match */
    @Test
    public void testViewOnce()
    {
        assertEquals(List.of("Citations \"Citater\"@da", "Citations \"Citations\"@en", "Copies \"Copies\" showWhenEmpty=false", "Subjects \"Subjects\""), views(NS + "Book"));
        assertEquals(views(NS + "Book"), views(NS + "Book", NS + "Publication"));
    }

    @Test
    public void testSubclassInheritsViews()
    {
        assertEquals(views(NS + "Book"), views(NS + "Novel"));
    }

    @Test
    public void testSuperclassDoesNotGetViewsOfSubclass()
    {
        assertEquals(List.of("Citations \"Citater\"@da", "Citations \"Citations\"@en", "Subjects \"Subjects\""), views(NS + "Publication"));
    }

    /** The view has no title either, which it is found without */
    @Test
    public void testViewOfUndeclaredClass()
    {
        assertEquals(List.of("LoansOfPerson -"), views(SCHEMA + "Person"));
    }

    @Test
    public void testClassWithoutViews()
    {
        assertEquals(List.of(), views(NS + "Shelf"));
        assertEquals(List.of(), views(NS + "Unknown"));
    }

    @Test
    public void testViewWithoutClassIsNeverFound()
    {
        String[] types = { NS + "Book", NS + "Novel", NS + "Publication", NS + "Library", NS + "Archive", NS + "Shelf", SCHEMA + "Person" };
        assertEquals(Set.of("Citations", "Copies", "LoansOfPerson", "LoansPerYear", "Subjects"),
            views(types).stream().map(row -> row.substring(0, row.indexOf(' '))).collect(Collectors.toSet()));
    }

    /**
     * The rows the lookup answers for a resource of the given types, each as
     * <samp>view title [showWhenEmpty=...]</samp> and sorted, as the query does not order them.
     * The types are appended as the client appends them (<code>client/hooks.xsl</code>).
     */
    private static List<String> views(String... types)
    {
        String values = " VALUES ?type { " + Arrays.stream(types).map(type -> "<" + type + ">").collect(Collectors.joining(" ")) + " }";
        List<String> rows = new ArrayList<>();

        try (QueryExecution qex = QueryExecution.create(QueryFactory.create(queryString + values, Syntax.syntaxSPARQL_11), ontology))
        {
            ResultSet results = qex.execSelect();
            while (results.hasNext())
            {
                QuerySolution solution = results.next();
                rows.add(solution.getResource("block").getLocalName() + " " +
                    (solution.contains("title") ? FmtUtils.stringForNode(solution.get("title").asNode()) : "-") +
                    (solution.contains("showWhenEmpty") ? " showWhenEmpty=" + solution.getLiteral("showWhenEmpty").getBoolean() : ""));
            }
        }

        Collections.sort(rows);
        return rows;
    }

}
