<?xml version="1.0" encoding="UTF-8"?>
<!--
Writes triples as the RDF/XML the client's stylesheets read: the shape of Jena's plain writer (RDFFormat.RDFXML_PLAIN),
which the server answers RDF/XML in. One rdf:Description per subject, by rdf:about or rdf:nodeID, grouped by
Web-Client's ac:group-triples() as Jena's writer groups; every property a child element of it, naming its object by
rdf:resource or rdf:nodeID, or holding a literal, with xml:lang or rdf:datatype, and an XML literal's content as
rdf:parseType="Literal".

The client's fetch shim (js/fetch.js) runs it on a document it fetched from another origin, once js/rdf.min.js has read
the document into triples. The triples come as the JSON that module writes: an array of { s, p, o }, each term { t, v }
with t one of 'iri', 'bnode', 'literal', and a literal's 'lang' or 'dt'.

A predicate RDF/XML cannot name, one whose IRI ends in no XML name (http://example.org/1), is left out with a message,
as Jena's writer refuses one.
-->
<xsl:stylesheet version="3.0"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:array="http://www.w3.org/2005/xpath-functions/array"
xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
xmlns:ac="https://w3id.org/atomgraph/client#"
xmlns:cv="https://w3id.org/atomgraph/linkeddatahub/convert#"
exclude-result-prefixes="#all">

    <!-- Web-Client's grouping of RDF/XML by subject, ac:group-triples(), which its layout applies before rendering: present
         in the webapp once the Web-Client WAR is overlaid. The module declares no output and strips no whitespace -->
    <xsl:import href="../../../client/xsl/group-sort-triples.xsl"/>

    <xsl:output method="xml" encoding="UTF-8" indent="no"/>

    <!-- the triples, as JSON -->
    <xsl:param name="triples" as="xs:string"/>

    <xsl:variable name="cv:rdf" select="'http://www.w3.org/1999/02/22-rdf-syntax-ns#'" as="xs:string"/>
    <xsl:variable name="cv:xml-literal" select="$cv:rdf || 'XMLLiteral'" as="xs:string"/>

    <!-- an IRI split into a namespace and an XML name, the longest name it ends in: Jena's splitNamespaceXML -->
    <xsl:function name="cv:split" as="xs:string*">
        <xsl:param name="iri" as="xs:string"/>

        <xsl:analyze-string select="$iri" regex="^(.+?)([\p{{L}}_][\p{{L}}\p{{M}}\p{{N}}_.\-·]*)$">
            <xsl:matching-substring>
                <xsl:sequence select="(regex-group(1), regex-group(2))"/>
            </xsl:matching-substring>
        </xsl:analyze-string>
    </xsl:function>

    <xsl:template name="xsl:initial-template">
        <xsl:variable name="all" select="array:flatten(parse-json($triples))" as="map(*)*"/>
        <!-- every triple whose predicate RDF/XML can name -->
        <xsl:variable name="writable" as="map(*)*">
            <xsl:for-each select="$all">
                <xsl:choose>
                    <xsl:when test="exists(cv:split(?p?v))">
                        <xsl:sequence select="."/>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:message>Predicate &lt;<xsl:value-of select="?p?v"/>&gt; has no XML name to end in, its triple is not written</xsl:message>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:for-each>
        </xsl:variable>
        <!-- the namespaces, each with its prefix: rdf as itself, the others as ns0, ns1, ... -->
        <xsl:variable name="namespaces" select="distinct-values(for $t in $writable return cv:split($t?p?v)[1])" as="xs:string*"/>
        <xsl:variable name="prefixes" as="map(xs:string, xs:string)">
            <xsl:map>
                <xsl:map-entry key="$cv:rdf" select="'rdf'"/>
                <xsl:for-each select="$namespaces[. ne $cv:rdf]">
                    <xsl:map-entry key="." select="'ns' || (position() - 1)"/>
                </xsl:for-each>
            </xsl:map>
        </xsl:variable>
        <!-- the blank nodes, each with a node ID that is an XML name: A0, A1, ... -->
        <xsl:variable name="bnodes" select="distinct-values(for $t in $writable, $term in ($t?s, $t?o)[?t = 'bnode'] return string($term?v))" as="xs:string*"/>
        <xsl:variable name="node-ids" as="map(xs:string, xs:string)">
            <xsl:map>
                <xsl:for-each select="$bnodes">
                    <xsl:map-entry key="." select="'A' || (position() - 1)"/>
                </xsl:for-each>
            </xsl:map>
        </xsl:variable>

        <!-- one rdf:Description per triple, which ac:group-triples() then merges by subject -->
        <xsl:variable name="flat" as="document-node()">
            <xsl:document>
                <rdf:RDF>
                    <xsl:for-each select="$namespaces[. ne $cv:rdf]">
                        <xsl:namespace name="{$prefixes(.)}" select="."/>
                    </xsl:for-each>

                    <xsl:for-each select="$writable">
                        <xsl:variable name="subject" select="?s" as="map(*)"/>
                        <xsl:variable name="split" select="cv:split(?p?v)" as="xs:string+"/>
                        <xsl:variable name="object" select="?o" as="map(*)"/>

                        <rdf:Description>
                            <xsl:choose>
                                <xsl:when test="$subject?t = 'bnode'">
                                    <xsl:attribute name="rdf:nodeID" select="$node-ids(string($subject?v))"/>
                                </xsl:when>
                                <xsl:otherwise>
                                    <xsl:attribute name="rdf:about" select="$subject?v"/>
                                </xsl:otherwise>
                            </xsl:choose>

                            <xsl:element name="{$prefixes($split[1])}:{$split[2]}" namespace="{$split[1]}">
                                <xsl:choose>
                                    <xsl:when test="$object?t = 'iri'">
                                        <xsl:attribute name="rdf:resource" select="$object?v"/>
                                    </xsl:when>
                                    <xsl:when test="$object?t = 'bnode'">
                                        <xsl:attribute name="rdf:nodeID" select="$node-ids(string($object?v))"/>
                                    </xsl:when>
                                    <xsl:when test="$object?dt = $cv:xml-literal">
                                        <xsl:attribute name="rdf:parseType" select="'Literal'"/>
                                        <!-- a lexical form that is not well-formed XML is kept as text, which is what it is -->
                                        <xsl:try>
                                            <xsl:copy-of select="parse-xml-fragment($object?v)"/>
                                            <xsl:catch>
                                                <xsl:value-of select="$object?v"/>
                                            </xsl:catch>
                                        </xsl:try>
                                    </xsl:when>
                                    <xsl:otherwise>
                                        <xsl:if test="$object?lang">
                                            <xsl:attribute name="xml:lang" select="$object?lang"/>
                                        </xsl:if>
                                        <xsl:if test="$object?dt">
                                            <xsl:attribute name="rdf:datatype" select="$object?dt"/>
                                        </xsl:if>
                                        <xsl:value-of select="$object?v"/>
                                    </xsl:otherwise>
                                </xsl:choose>
                            </xsl:element>
                        </rdf:Description>
                    </xsl:for-each>
                </rdf:RDF>
            </xsl:document>
        </xsl:variable>

        <xsl:sequence select="ac:group-triples($flat/rdf:RDF)"/>
    </xsl:template>

</xsl:stylesheet>
