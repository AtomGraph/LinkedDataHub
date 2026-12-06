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
import org.apache.jena.graph.Node;
import org.apache.jena.graph.Triple;
import org.apache.jena.query.Query;
import org.apache.jena.query.QueryFactory;
import org.apache.jena.rdf.model.Model;
import org.apache.jena.rdf.model.Statement;
import org.apache.jena.sparql.core.Var;
import org.apache.jena.sparql.modify.request.UpdateModify;
import org.apache.jena.sparql.syntax.ElementGroup;
import org.apache.jena.sparql.syntax.ElementSubQuery;
import org.apache.jena.update.UpdateRequest;
import org.apache.jena.query.ParameterizedSparqlString;

/**
 * SPARQL update templates for the PATCH-based commands. All templates are standard SPARQL 1.1;
 * IRIs are injected via {@link ParameterizedSparqlString} to guarantee correct escaping.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 */
public final class Updates
{

    private Updates() { }

    /**
     * Adds an <code>owl:imports</code> statement to the ontology that is the primary topic
     * of the given document.
     *
     * @param ontologyDoc ontology document URI
     * @param importURI imported ontology URI
     * @return SPARQL update string
     */
    public static String insertOntologyImport(URI ontologyDoc, URI importURI)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString("""
            PREFIX owl:	<http://www.w3.org/2002/07/owl#>
            PREFIX foaf:	<http://xmlns.com/foaf/0.1/>
            INSERT {
              ?ontology owl:imports ?import .
            }
            WHERE {
              ?doc foaf:primaryTopic ?ontology .
            }
            """);
        pss.setIri("doc", ontologyDoc.toString());
        pss.setIri("import", importURI.toString());
        return pss.toString();
    }

    /**
     * Declares a package import on the application described by its settings document. The
     * application is matched by type rather than named, because its URI is an opaque
     * <code>urn:</code> identifier the caller has no way of knowing.
     *
     * @param packageURI imported package URI
     * @return SPARQL update string
     */
    public static String insertPackageImport(URI packageURI)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString("""
            PREFIX ldh:	<https://w3id.org/atomgraph/linkeddatahub#>
            PREFIX lds:	<https://w3id.org/atomgraph/linkeddatahub/dataspaces#>
            INSERT {
              ?app ldh:import ?package .
            }
            WHERE {
              ?app a lds:Dataspace .
            }
            """);
        pss.setIri("package", packageURI.toString());
        return pss.toString();
    }

    /**
     * Removes a package import declaration from the application described by its settings document.
     *
     * @param packageURI imported package URI
     * @return SPARQL update string
     */
    public static String deletePackageImport(URI packageURI)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString("""
            PREFIX ldh:	<https://w3id.org/atomgraph/linkeddatahub#>
            DELETE {
              ?app ldh:import ?package .
            }
            WHERE {
              ?app ldh:import ?package .
            }
            """);
        pss.setIri("package", packageURI.toString());
        return pss.toString();
    }

    /**
     * Adds a <code>foaf:member</code> statement to the group that is the primary topic
     * of the given document.
     *
     * @param groupDoc group document URI
     * @param agent agent URI
     * @return SPARQL update string
     */
    public static String insertGroupMember(URI groupDoc, URI agent)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString("""
            PREFIX foaf:	<http://xmlns.com/foaf/0.1/>
            INSERT {
              ?group foaf:member ?agent .
            }
            WHERE {
              ?doc foaf:primaryTopic ?group .
            }
            """);
        pss.setIri("doc", groupDoc.toString());
        pss.setIri("agent", agent.toString());
        return pss.toString();
    }

    /**
     * Removes a content block (or all content blocks) from a document, together with the
     * block's own description.
     *
     * @param doc document URI
     * @param block block URI, or null to remove all blocks
     * @return SPARQL update string
     */
    public static String removeBlock(URI doc, URI block)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString("""
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>

            DELETE
            {
                ?doc ?seq ?block .
                ?block ?p ?o .
            }
            WHERE
            {
                ?doc ?seq ?block .
                FILTER(strstarts(str(?seq), concat(str(rdf:), "_")))
                OPTIONAL
                {
                    ?block ?p ?o
                }
            }
            """);
        pss.setIri("doc", doc.toString());
        if (block != null) pss.setIri("block", block.toString());
        return pss.toString();
    }

    /**
     * Appends a content block to a document at the next free position, as one update the server evaluates against the
     * document's current state: the position is <code>rdf:_</code> one after the highest the document has
     * (<code>rdf:_1</code> when it has none), computed where the document is, so two blocks appended at once never take
     * one position and no client reads the document first. The ordinal is read off the membership property, whose
     * IRI is its ordinal by definition, as {@link #removeBlock} reads it.
     *
     * @param doc document URI
     * @param block the block as {@link Blocks} builds it, at any position: <code>doc</code>'s container membership
     * property to the block is replaced by the next free one; the block's subject a blank node or a URI
     * @return SPARQL update string
     */
    public static String appendBlock(URI doc, Model block)
    {
        Node docNode = org.apache.jena.graph.NodeFactory.createURI(doc.toString());
        Var seq = Var.alloc("seq");

        UpdateModify modify = new UpdateModify();
        for (Statement statement : block.listStatements().toList())
        {
            Triple triple = statement.asTriple();
            boolean position = triple.getSubject().equals(docNode) && statement.getPredicate().getOrdinal() > 0;
            modify.getInsertAcc().addTriple(position ? Triple.create(docNode, seq, triple.getObject()) : triple);
        }

        ParameterizedSparqlString next = new ParameterizedSparqlString("""
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>
            PREFIX  xsd:  <http://www.w3.org/2001/XMLSchema#>

            SELECT  (IRI(CONCAT(STR(rdf:), "_", STR(COALESCE(MAX(?ordinal), 0) + 1))) AS ?seq)
            WHERE
            {
                OPTIONAL
                {
                    ?doc ?member ?existing .
                    FILTER(strstarts(str(?member), concat(str(rdf:), "_")))
                    BIND(xsd:integer(strafter(str(?member), concat(str(rdf:), "_"))) AS ?ordinal)
                }
            }
            """);
        next.setIri("doc", doc.toString());
        Query subquery = QueryFactory.create(next.toString());
        subquery.getPrefixMapping().clearNsPrefixMap(); // a subquery has no prologue of its own: its IRIs are written in full
        subquery.setBaseURI((String)null);

        ElementGroup where = new ElementGroup();
        where.addElement(new ElementSubQuery(subquery));
        modify.setElement(where);
        modify.setHasInsertClause(true);
        modify.setHasDeleteClause(false);

        return new UpdateRequest(modify).toString();
    }

    /**
     * Makes all end-user application documents publicly readable, by extending the built-in public authorization.
     * Queries over POST need their own authorization, in a document of its own: see {@link Acl#publicSparqlPost}.
     *
     * @param base end-user application base URI
     * @param adminBase admin application base URI
     * @return SPARQL update string
     */
    public static String makePublic(URI base, URI adminBase)
    {
        ParameterizedSparqlString pss = new ParameterizedSparqlString("""
            PREFIX  acl: <http://www.w3.org/ns/auth/acl#>
            PREFIX  nfo: <http://www.semanticdesktop.org/ontologies/2007/03/22/nfo#>

            INSERT
            {
              ?public acl:accessTo ?root, ?sparql ;
                  acl:default ?root ;
                  acl:accessToClass nfo:FileDataObject .
            }
            WHERE
            {}
            """);
        pss.setIri("public", adminBase + "acl/authorizations/public/#this");
        pss.setIri("root", base.toString());
        pss.setIri("sparql", base + "sparql");
        return pss.toString();
    }

}
