/*
 * Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.atomgraph.linkeddatahub.rdf;

import java.net.URI;
import org.apache.jena.query.Syntax;
import org.apache.jena.update.UpdateFactory;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Tests for {@link Updates}: every template must be valid standard SPARQL 1.1.
 */
public class UpdatesTest
{

    private static final URI DOC = URI.create("https://localhost:4443/some/");
    private static final URI BASE = URI.create("https://localhost:4443/");
    private static final URI ADMIN_BASE = URI.create("https://admin.localhost:4443/");
    private static final URI PACKAGE = URI.create("https://packages.linkeddatahub.com/editor/taxonomy/#this");

    @Test
    public void insertOntologyImportIsValidSPARQL11()
    {
        String update = Updates.insertOntologyImport(DOC, URI.create("https://example.org/ontology#"));

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("<https://example.org/ontology#>"));
    }

    @Test
    public void insertPackageImportIsValidSPARQL11()
    {
        String update = Updates.insertPackageImport(PACKAGE);

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("<https://packages.linkeddatahub.com/editor/taxonomy/#this>"));
        // the application is matched by type, never named: its URI is an opaque urn: identifier
        assertTrue(update.contains("?app"));
    }

    @Test
    public void deletePackageImportIsValidSPARQL11()
    {
        String update = Updates.deletePackageImport(PACKAGE);

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("<https://packages.linkeddatahub.com/editor/taxonomy/#this>"));
        assertFalse(update.contains("?package"));
    }

    @Test
    public void insertGroupMemberIsValidSPARQL11()
    {
        String update = Updates.insertGroupMember(DOC, URI.create("https://localhost:4443/agents/x/#this"));

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("<https://localhost:4443/agents/x/#this>"));
    }

    @Test
    public void removeBlockWithoutBlockKeepsVariable()
    {
        String update = Updates.removeBlock(DOC, null);

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("?block"));
    }

    @Test
    public void removeBlockWithBlockInjectsIRI()
    {
        String update = Updates.removeBlock(DOC, URI.create("https://localhost:4443/some/#block"));

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("<https://localhost:4443/some/#block>"));
        assertFalse(update.contains("?block"));
    }

    @Test
    public void makePublicIsValidSPARQL11()
    {
        String update = Updates.makePublic(BASE, ADMIN_BASE);

        assertDoesNotThrow(() -> UpdateFactory.create(update, Syntax.syntaxSPARQL_11));
        assertTrue(update.contains("<https://localhost:4443/sparql>"));
        assertTrue(update.contains("<https://admin.localhost:4443/acl/authorizations/public/#this>"));
        assertTrue(update.contains("acl:default <https://localhost:4443/>"));
        assertFalse(update.contains("#sparql-post"), "the POST grant is a document of its own: Acl.publicSparqlPost");
    }

    /**
     * A block appended takes the position after the highest the document has, computed by the update itself: no
     * client reads the document for it.
     */
    @Test
    public void testAppendBlockTakesTheNextPosition()
    {
        URI doc = URI.create("https://localhost:4443/page/");
        org.apache.jena.rdf.model.Model page = org.apache.jena.rdf.model.ModelFactory.createDefaultModel();
        org.apache.jena.rdf.model.Resource docRes = page.createResource(doc.toString());
        for (int i = 1; i <= 3; i++) docRes.addProperty(org.apache.jena.vocabulary.RDF.li(i), page.createResource(doc + "#b" + i));

        org.apache.jena.update.UpdateAction.parseExecute(Updates.appendBlock(doc, Blocks.xhtml(doc, org.apache.jena.vocabulary.RDF.li(1), null, "<div xmlns=\"http://www.w3.org/1999/xhtml\">Hi</div>", "Greeting", null)), page);

        org.apache.jena.rdf.model.RDFNode added = page.getProperty(docRes, org.apache.jena.vocabulary.RDF.li(4)).getObject();
        assertTrue(added.isAnon(), "a block without a URI is a blank node (the server skolemises it)");
        assertTrue(page.contains(added.asResource(), org.apache.jena.vocabulary.DCTerms.title, "Greeting"));
        assertEquals(1, page.listObjectsOfProperty(docRes, org.apache.jena.vocabulary.RDF.li(1)).toList().size(), "the block given at rdf:_1 does not take that position");
    }

    @Test
    public void testAppendBlockToAPageWithNoneIsTheFirst()
    {
        URI doc = URI.create("https://localhost:4443/page/");
        org.apache.jena.rdf.model.Model page = org.apache.jena.rdf.model.ModelFactory.createDefaultModel();
        page.createResource(doc.toString()).addProperty(org.apache.jena.vocabulary.DCTerms.title, "Page");

        org.apache.jena.update.UpdateAction.parseExecute(Updates.appendBlock(doc, Blocks.object(doc, org.apache.jena.vocabulary.RDF.li(7), "#rows", URI.create("https://localhost:4443/data/"), null, null, null)), page);

        assertTrue(page.contains(page.createResource(doc.toString()), org.apache.jena.vocabulary.RDF.li(1), page.createResource(doc + "#rows")),
            "the first position, the block at the URI given, resolved against the document");
    }

    @Test
    public void testAppendBlockIsOneValidUpdate()
    {
        URI doc = URI.create("https://localhost:4443/page/");
        String update = Updates.appendBlock(doc, Blocks.xhtml(doc, org.apache.jena.vocabulary.RDF.li(1), null, "<p xmlns=\"http://www.w3.org/1999/xhtml\">x</p>", null, null));
        assertEquals(1, UpdateFactory.create(update).getOperations().size(), "one operation: the position and the block are written together");
    }

}
