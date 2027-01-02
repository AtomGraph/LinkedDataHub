<?xml version="1.0" encoding="UTF-8"?>
<!--
Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

   http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
-->
<!DOCTYPE xsl:stylesheet [
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
]>
<!--
    Constructor instantiation: ldh:construct-instance and the Traqula term and triple functions it is made of. A module
    of its own that compiles on its own - it needs no request, no page and no other stylesheet - so that a caller
    outside the page layout (a server-side transformation, a command-line tool) can instantiate a class's
    constructors the way the platform's forms do. imports/default.xsl includes it, so the platform has these
    functions where it always had them.

    It takes one function from its caller: ldh:parse-query, the SPARQL parser - Traqula through the parser shim in the
    browser (client/functions.xsl), the ParseQuery Java extension function on the server
    (com.atomgraph.linkeddatahub.writer.function.ParseQuery), which a standalone caller registers with its processor.
-->
<xsl:stylesheet version="3.0"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:rdf="&rdf;"
xmlns:ldh="https://w3id.org/atomgraph/linkeddatahub#"
exclude-result-prefixes="#all"
>

    <!-- constructor instantiation: the template mirrors the instance. One SELECT fetches the
    spin:constructor query texts for the whole type set (subclass closure, DISTINCT), and the
    CONSTRUCT templates are expanded onto a single instance — one bnode prototype typed with all
    the classes, value-range markers as sibling Descriptions in the same document. -->

    <!-- A Traqula term: a blank node carries its name as 'label', every other term as 'value'. $lang-or-iri is a
         literal's language tag (a string) or its datatype (a namedNode term map). -->
    <xsl:function name="ldh:typed-term-node" as="element(json:map)">
        <xsl:param name="sub-type" as="xs:string"/>
        <xsl:param name="value" as="xs:string"/>
        <xsl:param name="lang-or-iri" as="item()?"/>
        <xsl:variable name="node" as="map(*)" select="map:merge((
            map { 'type': 'term', 'subType': $sub-type, (if ($sub-type = 'blankNode') then 'label' else 'value'): $value },
            $lang-or-iri ! map { 'langOrIri': . }
        ))"/>
        <xsl:sequence select="json-to-xml(serialize($node, map { 'method': 'json' }))/json:map"/>
    </xsl:function>

    <!-- A Traqula triple of three term maps -->
    <xsl:function name="ldh:triple-node" as="element(json:map)">
        <xsl:param name="subject" as="element(json:map)"/>
        <xsl:param name="predicate" as="element(json:map)"/>
        <xsl:param name="object" as="element(json:map)"/>

        <json:map>
            <json:string key="type">triple</json:string>
            <json:map key="subject"><xsl:copy-of select="$subject/node()"/></json:map>
            <json:map key="predicate"><xsl:copy-of select="$predicate/node()"/></json:map>
            <json:map key="object"><xsl:copy-of select="$object/node()"/></json:map>
        </json:map>
    </xsl:function>

    <!-- A term as one string, the form triples are grouped and compared by: an IRI as itself, a blank node as
         _:label, a variable as ?name, a literal as its lexical form -->
    <xsl:function name="ldh:term-key" as="xs:string?">
        <xsl:param name="term" as="element(json:map)?"/>

        <xsl:sequence select="$term ! (if (json:string[@key = 'subType'] = 'blankNode') then '_:' || json:string[@key = 'label'] else if (json:string[@key = 'subType'] = 'variable') then '?' || json:string[@key = 'value'] else string(json:string[@key = 'value']))"/>
    </xsl:function>

    <!-- In a CONSTRUCT template ?this becomes the shared instance blank node. Other blank node labels
         are prefixed per constructor so markers from separate templates cannot collide. -->
    <xsl:function name="ldh:instance-term" as="element(json:map)">
        <xsl:param name="term" as="element(json:map)"/>
        <xsl:param name="pos" as="xs:integer"/>

        <xsl:choose>
            <xsl:when test="$term/json:string[@key = 'subType'] = 'variable' and $term/json:string[@key = 'value'] = 'this'">
                <xsl:sequence select="ldh:typed-term-node('blankNode', 'instance', ())"/>
            </xsl:when>
            <xsl:when test="$term/json:string[@key = 'subType'] = 'blankNode'">
                <xsl:sequence select="ldh:typed-term-node('blankNode', 'c' || $pos || '_' || $term/json:string[@key = 'label'], ())"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="$term"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- returns the sorted type set of a pure value-range marker (a blank node carrying only rdf:type),
    or the empty string when the label is not a pure marker -->
    <xsl:function name="ldh:marker-types" as="xs:string">
        <xsl:param name="label" as="xs:string"/>
        <xsl:param name="triples" as="element()*"/>

        <xsl:variable name="subject-triples" select="$triples[ldh:term-key(json:map[@key = 'subject']) = $label]" as="element()*"/>
        <xsl:sequence select="if (starts-with($label, '_:') and exists($subject-triples) and not($subject-triples[not(json:map[@key = 'predicate']/json:string[@key = 'value'] = '&rdf;type')])) then string-join(sort($subject-triples/json:map[@key = 'object']/ldh:term-key(.)), ' ') else ''"/>
    </xsl:function>

    <!-- parses Traqula triple maps (typed term maps under subject/predicate/object) into RDF/XML. They come from
         ldh:parse-query - Traqula through the parser shim in the browser, the ParseQuery (Jena) extension function
         server-side - and from ldh:parse-rdf-post()/ldh:descriptions-to-triples() in client/functions.xsl -->
    <xsl:function name="ldh:triples-to-descriptions" as="element()*">
        <xsl:param name="triples" as="element()*"/>

        <xsl:for-each-group select="$triples" group-by="ldh:term-key(json:map[@key = 'subject'])">
            <rdf:Description>
                <!-- subject -->
                <xsl:choose>
                    <xsl:when test="current-group()[1]/json:map[@key = 'subject']/json:string[@key = 'subType'] = 'blankNode'">
                        <xsl:attribute name="rdf:nodeID" select="substring-after(current-grouping-key(), '_:')"/>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:attribute name="rdf:about" select="current-grouping-key()"/>
                    </xsl:otherwise>
                </xsl:choose>

                <xsl:for-each select="current-group()">
                    <!-- split predicate URI into namespace and local name -->
                    <xsl:variable name="predicate" select="json:map[@key = 'predicate']/json:string[@key = 'value']" as="xs:string"/>
                    <xsl:variable name="namespace" select="xs:anyURI(if (contains($predicate, '#')) then substring-before($predicate, '#') || '#' else string-join(tokenize($predicate, '/')[not(position() = last())], '/') || '/')" as="xs:anyURI"/>
                    <xsl:variable name="local-name" select="substring-after($predicate, $namespace)" as="xs:string"/>

                    <!-- predicate -->
                    <xsl:element namespace="{$namespace}" name="ns:{$local-name}">
                        <xsl:for-each select="json:map[@key = 'object']">
                            <!-- object -->
                            <xsl:choose>
                                <!-- XML literal -->
                                <xsl:when test="json:string[@key = 'subType'] = 'literal' and json:map[@key = 'langOrIri']/json:string[@key = 'value'] = '&rdf;XMLLiteral'">
                                    <xsl:attribute name="rdf:parseType" select="'Literal'"/>
                                    <!-- XML literal has to be fixed previously, otherwise parse-xml() will fail -->
                                    <xsl:sequence select="parse-xml(json:string[@key = 'value'])"/>
                                </xsl:when>
                                <!-- typed literal -->
                                <xsl:when test="json:string[@key = 'subType'] = 'literal' and json:map[@key = 'langOrIri']">
                                    <xsl:attribute name="rdf:datatype" select="json:map[@key = 'langOrIri']/json:string[@key = 'value']"/>
                                    <xsl:value-of select="json:string[@key = 'value']"/>
                                </xsl:when>
                                <!-- language-tagged literal -->
                                <xsl:when test="json:string[@key = 'subType'] = 'literal' and json:string[@key = 'langOrIri']">
                                    <xsl:attribute name="xml:lang" select="json:string[@key = 'langOrIri']"/>
                                    <xsl:value-of select="json:string[@key = 'value']"/>
                                </xsl:when>
                                <!-- plain literal -->
                                <xsl:when test="json:string[@key = 'subType'] = 'literal'">
                                    <xsl:value-of select="json:string[@key = 'value']"/>
                                </xsl:when>
                                <!-- blank node -->
                                <xsl:when test="json:string[@key = 'subType'] = 'blankNode'">
                                    <xsl:attribute name="rdf:nodeID" select="json:string[@key = 'label']"/>
                                </xsl:when>
                                <xsl:otherwise>
                                    <xsl:attribute name="rdf:resource" select="json:string[@key = 'value']"/>
                                </xsl:otherwise>
                            </xsl:choose>
                        </xsl:for-each>
                    </xsl:element>
                </xsl:for-each>
            </rdf:Description>
        </xsl:for-each-group>
    </xsl:function>

    <!-- instantiates spin:constructor CONSTRUCT templates onto a single instance typed with $types.
    Constructors must be pure templates: a non-empty WHERE clause cannot be instantiated
    and is skipped with a warning. Properties asserted by several constructors with the same value
    range are collapsed; different ranges on one predicate all survive. -->
    <xsl:function name="ldh:construct-instance" as="document-node()">
        <xsl:param name="texts" as="xs:string*"/>
        <xsl:param name="types" as="xs:anyURI*"/>

        <xsl:variable name="raw-triples" as="element()*">
            <xsl:for-each select="$texts">
                <xsl:variable name="pos" select="position()" as="xs:integer"/>
                <xsl:variable name="query-xml" select="json-to-xml(ldh:parse-query(string(.)))" as="document-node()"/>
                <xsl:choose>
                    <xsl:when test="exists($query-xml/json:map/json:map[@key = 'where']/json:array[@key = 'patterns']/*)">
                        <xsl:message>Constructor skipped: a non-empty WHERE clause cannot be instantiated: <xsl:value-of select="."/></xsl:message>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:for-each select="$query-xml/json:map/json:map[@key = 'template']/json:array[@key = 'triples']/json:map">
                            <xsl:variable name="predicate" select="json:map[@key = 'predicate']" as="element(json:map)"/>
                            <xsl:choose>
                                <xsl:when test="$predicate/json:string[@key = 'subType'] = 'variable'">
                                    <xsl:message>Constructor template triple skipped: variable predicate <xsl:value-of select="$predicate/json:string[@key = 'value']"/></xsl:message>
                                </xsl:when>
                                <xsl:otherwise>
                                    <json:map>
                                        <json:string key="type">triple</json:string>
                                        <json:map key="subject"><xsl:copy-of select="ldh:instance-term(json:map[@key = 'subject'], $pos)/node()"/></json:map>
                                        <json:map key="predicate"><xsl:copy-of select="$predicate/node()"/></json:map>
                                        <json:map key="object"><xsl:copy-of select="ldh:instance-term(json:map[@key = 'object'], $pos)/node()"/></json:map>
                                    </json:map>
                                </xsl:otherwise>
                            </xsl:choose>
                        </xsl:for-each>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:for-each>
        </xsl:variable>

        <!-- collapse instance properties whose (predicate, marker type set) coincide - the same property
        asserted by several constructors (e.g. dct:title via a superclass and the class's own constructor) -->
        <xsl:variable name="dropped-markers" as="xs:string*">
            <xsl:for-each-group select="$raw-triples[ldh:term-key(json:map[@key = 'subject']) = '_:instance'][not(ldh:marker-types(ldh:term-key(json:map[@key = 'object']), $raw-triples) = '')]" group-by="ldh:term-key(json:map[@key = 'predicate']) || ' ' || ldh:marker-types(ldh:term-key(json:map[@key = 'object']), $raw-triples)">
                <xsl:sequence select="for $duplicate in subsequence(current-group(), 2) return ldh:term-key($duplicate/json:map[@key = 'object'])"/>
            </xsl:for-each-group>
        </xsl:variable>
        <xsl:variable name="triples" select="$raw-triples[not(ldh:term-key(json:map[@key = 'subject']) = '_:instance' and ldh:term-key(json:map[@key = 'object']) = $dropped-markers)][not(ldh:term-key(json:map[@key = 'subject']) = $dropped-markers)]" as="element()*"/>

        <xsl:variable name="type-triples" as="element()*">
            <xsl:for-each select="$types">
                <json:map>
                    <json:string key="type">triple</json:string>
                    <json:map key="subject"><xsl:copy-of select="ldh:typed-term-node('blankNode', 'instance', ())/node()"/></json:map>
                    <json:map key="predicate"><xsl:copy-of select="ldh:typed-term-node('namedNode', '&rdf;type', ())/node()"/></json:map>
                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('namedNode', string(.), ())/node()"/></json:map>
                </json:map>
            </xsl:for-each>
        </xsl:variable>

        <xsl:variable name="doc" as="document-node()">
            <xsl:document>
                <rdf:RDF>
                    <xsl:sequence select="ldh:triples-to-descriptions(($triples, $type-triples))"/>
                </rdf:RDF>
            </xsl:document>
        </xsl:variable>
        <xsl:sequence select="$doc"/>
    </xsl:function>

</xsl:stylesheet>
