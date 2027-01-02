<?xml version="1.0" encoding="UTF-8"?>
<!--
What ConstructInstanceTest runs: the constructor instantiation module as it ships (imports/instances.xsl), with a public
door to ldh:construct-instance, since a stylesheet's functions cannot be called from outside it otherwise. Loaded from
the source tree (not the class path), so the module is found beside it by path.
-->
<xsl:stylesheet version="3.0"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:ldh="https://w3id.org/atomgraph/linkeddatahub#"
xmlns:t="https://w3id.org/atomgraph/linkeddatahub/test#"
exclude-result-prefixes="#all">

    <xsl:include href="../../../../../../../main/webapp/static/com/atomgraph/linkeddatahub/xsl/imports/instances.xsl"/>

    <xsl:function name="t:construct-instance" as="document-node()" visibility="public">
        <xsl:param name="texts" as="xs:string*"/>
        <xsl:param name="types" as="xs:anyURI*"/>

        <xsl:sequence select="ldh:construct-instance($texts, $types)"/>
    </xsl:function>

</xsl:stylesheet>
