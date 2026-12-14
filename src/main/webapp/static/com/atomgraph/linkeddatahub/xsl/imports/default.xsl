<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY adm    "https://w3id.org/atomgraph/linkeddatahub/admin#">
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY a      "https://w3id.org/atomgraph/core#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY rdfs   "http://www.w3.org/2000/01/rdf-schema#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY owl    "http://www.w3.org/2002/07/owl#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY http   "http://www.w3.org/2011/http#">
    <!ENTITY acl    "http://www.w3.org/ns/auth/acl#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY dh     "https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#">
    <!ENTITY sh     "http://www.w3.org/ns/shacl#">
    <!ENTITY sp     "http://spinrdf.org/sp#">
    <!ENTITY spin   "http://spinrdf.org/spin#">
    <!ENTITY dct    "http://purl.org/dc/terms/">
    <!ENTITY foaf   "http://xmlns.com/foaf/0.1/">
    <!ENTITY java   "http://xml.apache.org/xalan/java/">
]>
<xsl:stylesheet version="3.0"
xmlns="http://www.w3.org/1999/xhtml"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:lds="&lds;"
xmlns:ldh="&ldh;"
xmlns:ac="&ac;"
xmlns:a="&a;"
xmlns:rdf="&rdf;"
xmlns:rdfs="&rdfs;"
xmlns:owl="&owl;"
xmlns:xsd="&xsd;"
xmlns:srx="&srx;"
xmlns:http="&http;"
xmlns:acl="&acl;"
xmlns:sd="&sd;"
xmlns:sh="&sh;"
xmlns:sp="&sp;"
xmlns:spin="&spin;"
xmlns:dct="&dct;"
xmlns:foaf="&foaf;"
xmlns:url="&java;java.net.URLDecoder"
xmlns:xhtml="http://www.w3.org/1999/xhtml"
xmlns:svg="http://www.w3.org/2000/svg"
exclude-result-prefixes="#all"
>

    <!--
        The platform's shared library: keys, global params, functions, the design-system component
        emitters (ldh:Modal, ldh:DataTable, ldh:PropertyLabel, ldh:BlockBlank, ldh:BlockBar,
        ldh:ProgressBar, ldh:FormFooter, ac:AnnotationTag), the ldh:Combobox widget and the RDF/XML
        rewriters (ldh:RenameBnode, ldh:Reserialize, ldh:SetResourceID, ldh:SetPrimaryTopic,
        ldh:XHTMLContent). Imported through common.xsl, ABOVE the package stylesheets, so none of it can
        be redefined by a package.

        The generic value rendering - property rows, value cells, form controls, annotations - used to
        live here too and now lives in imports/values.xsl, the open tier under the packages, precisely so
        that a vocabulary package can specialise it. A rule belongs here only if it is typed on core
        vocabulary (the dh: document slug control) or is not a value at all.
    -->

    <xsl:key name="predicates-by-object" match="*[@rdf:about][not(ancestor::*[@rdf:parseType = 'Literal'])]/* | *[@rdf:nodeID][not(ancestor::*[@rdf:parseType = 'Literal'])]/*" use="@rdf:resource | @rdf:nodeID"/>

    <xsl:key name="violations-by-root" match="*[@rdf:about][not(ancestor::*[@rdf:parseType = 'Literal'])] | *[@rdf:nodeID][not(ancestor::*[@rdf:parseType = 'Literal'])]" use="spin:violationRoot/@rdf:resource | spin:violationRoot/@rdf:nodeID"/>

    <xsl:key name="violations-by-value" match="*[not(ancestor::*[@rdf:parseType = 'Literal'])]" use="ldh:violationValue/text()"/>

    <xsl:key name="violations-by-focus-node" match="*[not(ancestor::*[@rdf:parseType = 'Literal'])]" use="sh:focusNode/@rdf:resource | sh:focusNode/@rdf:nodeID"/>

    <xsl:key name="resources-by-type" match="*[*][@rdf:about][not(ancestor::*[@rdf:parseType = 'Literal'])] | *[*][@rdf:nodeID][not(ancestor::*[@rdf:parseType = 'Literal'])]" use="rdf:type/@rdf:resource"/>

    <xsl:param name="ac:contextUri" as="xs:anyURI?"/>

    <xsl:function name="ac:property-label" as="xs:string?">
        <xsl:param name="property" as="element()"/>
        <xsl:param name="property-metadata" as="document-node()"/>

        <xsl:variable name="labels" as="xs:string*">
            <xsl:apply-templates select="$property" mode="ac:property-label">
                <xsl:with-param name="property-metadata" select="$property-metadata"/>
            </xsl:apply-templates>
        </xsl:variable>
        <xsl:sequence select="upper-case(substring($labels[1], 1, 1)) || substring($labels[1], 2)"/>
    </xsl:function>

    <xsl:function name="ac:object-label" as="xs:string?">
        <xsl:param name="object" as="node()"/>
        <xsl:param name="object-metadata" as="document-node()"/>

        <xsl:variable name="labels" as="xs:string*">
            <xsl:apply-templates select="$object" mode="ac:object-label">
                <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
            </xsl:apply-templates>
        </xsl:variable>
        <xsl:sequence select="$labels[1]"/>
    </xsl:function>

    <!-- dataspace descriptions in the public dataspace context (lds:context(), served at /context), by origin and by the
         base URI of their admin dataspace -->
    <xsl:key name="apps-by-origin" match="*[not(ancestor::*[@rdf:parseType = 'Literal'])]" use="lds:origin/@rdf:resource"/>
    <xsl:key name="apps-by-admin" match="*[not(ancestor::*[@rdf:parseType = 'Literal'])]" use="lds:admin/@rdf:resource"/>

    <!-- the dataspace this origin resolves to, as described in the public dataspace context. lds:origin() is the writer's
         param on the server and the active pane's base on the client, so a proxied pane resolves to none -->
    <xsl:function name="lds:dataspace-description" as="element()*">
        <xsl:sequence select="for $context in lds:context() return key('apps-by-origin', lds:origin(), $context)"/>
    </xsl:function>

    <xsl:function name="ldh:query-params" as="map(xs:string, xs:string*)">
        <!-- ac:document-uri strips the URL's #fragment so it doesn't get glued onto the last query value -->
        <xsl:sequence select="ldh:parse-query-params(substring-after(ac:document-uri(ldh:request-uri()), '?'))"/>
    </xsl:function>

    <!-- representation-selecting query params (unlike display state such as ?mode, these select a different representation of
         the document URI) - they must survive the RDF re-fetch and every URL rebuild. ?version and ?timemap are the Memento
         roles; the SPARQL protocol's three are the same thing for an endpoint document, whose representation is the result of
         the query it is asked - dropped, the re-fetch asks the endpoint for nothing and is answered 400 -->
    <xsl:function name="ldh:representation-params" as="map(xs:string, xs:string*)">
        <xsl:param name="query-params" as="map(xs:string, xs:string*)"/>

        <xsl:sequence select="map:merge(for $name in ('version', 'timemap', 'query', 'default-graph-uri', 'named-graph-uri') return if (map:contains($query-params, $name)) then map{ $name: $query-params($name) } else ())"/>
    </xsl:function>

    <!-- the endpoint a block queries: the one its ldh:service names, else this dataspace's own -->
    <!-- the authenticated agent: the WebID the writer supplies server-side and the SaxonJS
         stylesheetParams supply client-side, and its description. One declaration for both
         entry points, which previously carried byte-identical copies -->
    <xsl:param name="acl:agent" as="xs:anyURI?"/>

    <xsl:param name="foaf:Agent" select="if ($acl:agent) then document(ac:document-uri($acl:agent)) else ()" as="document-node()?"/>

    <!-- metadata and constructor queries shared by the server and client renderers; each used to be
         declared once per entry point, with the copies drifting only in whitespace -->
    <xsl:param name="ldh:object-metadata-query" as="xs:string">
        <![CDATA[
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>
            PREFIX  xsd:  <http://www.w3.org/2001/XMLSchema#>
            PREFIX  dct:  <http://purl.org/dc/terms/>
            PREFIX  schema2: <https://schema.org/>
            PREFIX  schema1: <http://schema.org/>
            PREFIX  skos: <http://www.w3.org/2004/02/skos/core#>
            PREFIX  rdfs: <http://www.w3.org/2000/01/rdf-schema#>
            PREFIX  foaf: <http://xmlns.com/foaf/0.1/>
            PREFIX  sioc: <http://rdfs.org/sioc/ns#>
            PREFIX  dc:   <http://purl.org/dc/elements/1.1/>

            CONSTRUCT
              {
                $this ?p ?literal .
              }
            WHERE
              { GRAPH ?graph
                  { $this  ?p  ?literal
                    FILTER ( ( datatype(?literal) = xsd:string ) || ( datatype(?literal) = rdf:langString ) )
                    FILTER ( ?p IN (rdfs:label, dc:title, dct:title, foaf:name, foaf:givenName, foaf:familyName, sioc:name, skos:prefLabel, schema1:name, schema2:name) )
                  }
              }
        ]]>
        <!-- VALUES $this goes here -->
    </xsl:param>

    <xsl:param name="ldh:object-metadata-ns-query" as="xs:string">
        <![CDATA[
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>
            PREFIX  xsd:  <http://www.w3.org/2001/XMLSchema#>
            PREFIX  dct:  <http://purl.org/dc/terms/>
            PREFIX  schema2: <https://schema.org/>
            PREFIX  schema1: <http://schema.org/>
            PREFIX  skos: <http://www.w3.org/2004/02/skos/core#>
            PREFIX  rdfs: <http://www.w3.org/2000/01/rdf-schema#>
            PREFIX  foaf: <http://xmlns.com/foaf/0.1/>
            PREFIX  sioc: <http://rdfs.org/sioc/ns#>
            PREFIX  dc:   <http://purl.org/dc/elements/1.1/>

            CONSTRUCT
              {
                $this ?p ?literal .
              }
            WHERE
              { $this  ?p  ?literal
                FILTER ( ( datatype(?literal) = xsd:string ) || ( datatype(?literal) = rdf:langString ) )
                FILTER ( ?p IN (rdfs:label, dc:title, dct:title, foaf:name, foaf:givenName, foaf:familyName, sioc:name, skos:prefLabel, schema1:name, schema2:name) )
              }
        ]]>
        <!-- VALUES $this goes here -->
    </xsl:param>

    <xsl:param name="ldh:property-metadata-query" as="xs:string">
        <![CDATA[
            DESCRIBE $Type
        ]]>
        <!-- VALUES $Type goes here -->
    </xsl:param>

    <xsl:param name="ldh:constraint-query" as="xs:string">
        <![CDATA[
            PREFIX  ldh:  <https://w3id.org/atomgraph/linkeddatahub#>
            PREFIX  rdfs: <http://www.w3.org/2000/01/rdf-schema#>
            PREFIX  sp:   <http://spinrdf.org/sp#>
            PREFIX  spin: <http://spinrdf.org/spin#>

            SELECT  $Type ?property
            WHERE
              { $Type (rdfs:subClassOf)*/spin:constraint  ?constraint .
                ?constraint  a             ldh:MissingPropertyValue ;
                          sp:arg1          ?property
              }
        ]]>
        <!-- VALUES $Type goes here -->
    </xsl:param>

    <xsl:param name="ldh:constructor-query" as="xs:string">
        <![CDATA[
            PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
            PREFIX sp:   <http://spinrdf.org/sp#>
            PREFIX spin: <http://spinrdf.org/spin#>

            SELECT  $Type ?constructor ?construct
            WHERE
              { $Type (rdfs:subClassOf)*/spin:constructor  ?constructor .
                ?constructor sp:text ?construct .
              }
        ]]>
    </xsl:param>

    <xsl:param name="ldh:shape-query" as="xs:string">
        <![CDATA[
            PREFIX  sh:   <http://www.w3.org/ns/shacl#>

            DESCRIBE $Shape ?property
            WHERE
              { $Shape  sh:targetClass  $Type
                OPTIONAL
                  { $Shape  sh:property  ?property }
              }
        ]]>
    </xsl:param>

    <!-- target URIs of the Link header entries whose parameters contain $marker (a rel URI, or 'rel=&quot;timemap&quot;' for a registered relation type).
         Entries are split by regex rather than tokenize(','), because a Link value may carry commas inside
         quoted parameters; the marker is tested against the parameter section only, so a target URI cannot
         match it. Shared: the server passes the whole $ldh:httpHeaders('Link') sequence, the client one
         response header string. -->
    <!-- is this URI served by the dataspace the reader is browsing? The test the cross-origin proxy
         decision, the ldh:href/ldh:parse-href pair and the pane lookups all made by hand -->
    <xsl:function name="ldh:is-local" as="xs:boolean">
        <xsl:param name="uri" as="xs:anyURI?"/>

        <xsl:sequence select="starts-with($uri, lds:origin(ldh:request-uri()) || '/')"/>
    </xsl:function>

    <xsl:function name="ldh:link-targets" as="xs:anyURI*">
        <xsl:param name="link-headers" as="xs:string*"/>
        <xsl:param name="marker" as="xs:string"/>

        <xsl:variable name="entries" as="xs:string*">
            <xsl:for-each select="$link-headers">
                <xsl:analyze-string select="." regex="&lt;[^&gt;]+&gt;[^&lt;]*">
                    <xsl:matching-substring>
                        <xsl:sequence select="."/>
                    </xsl:matching-substring>
                </xsl:analyze-string>
            </xsl:for-each>
        </xsl:variable>

        <xsl:sequence select="$entries[contains(substring-after(., '&gt;'), $marker)] ! xs:anyURI(replace(., '^&lt;([^&gt;]+)&gt;.*$', '$1'))"/>
    </xsl:function>

    <!-- The endpoint a block's query runs against: the service the query names, else the endpoint stamped on
         the nearest ancestor - an object container carries the one its loaded document answered with (a
         dataspace's sd:endpoint Link header), the pane carries the reader's - else the reader's. A block
         embedded from another dataspace therefore queries that dataspace; one embedded from the ontology, as
         the built-in views are, has no stamp between it and the pane and queries the reader's, as it always
         did. Nothing here reads a URI's origin: neither a query's nor a block's origin says which store it
         belongs to (the platform's own queries and views live under w3id.org). -->
    <xsl:function name="ldh:query-endpoint" as="xs:anyURI">
        <xsl:param name="service" as="element()?"/>
        <xsl:param name="node" as="node()?"/>

        <xsl:sequence select="($service/sd:endpoint/@rdf:resource/xs:anyURI(.), $node/ancestor-or-self::*[@data-endpoint][1]/@data-endpoint/xs:anyURI(.), sd:endpoint())[1]"/>
    </xsl:function>

    <xsl:function name="lds:origin" as="xs:anyURI">
        <xsl:param name="uri" as="xs:anyURI"/>
        <!-- no trailing slash -->
        <xsl:sequence select="xs:anyURI(replace($uri, '^(https?://[^/]+).*$', '$1'))"/>
    </xsl:function>

    <!-- Web-Client's label catalog resolves against the shell origin here, like the app's own translations.rdf:
         the same-origin URL works for the same-site server resolver and in the browser alike. -->
    <xsl:function name="ac:translations" as="document-node()">
        <xsl:sequence select="document(resolve-uri('static/com/atomgraph/client/xsl/translations.rdf', ($lds:origin, $ac:contextUri)[1]))"/>
    </xsl:function>

    <!-- the app's own label catalog, mirroring ac:translations() -->
    <xsl:function name="ldh:translations" as="document-node()">
        <xsl:sequence select="document(resolve-uri('static/com/atomgraph/linkeddatahub/xsl/translations.rdf', ($lds:origin, $ac:contextUri)[1]))"/>
    </xsl:function>

    <!-- The app's headline and explanation, resolved from the app's own catalog and handed to the client's
         alert builder. The keys stay keys at every call site: which catalog a key belongs to is what
         separates this wrapper from ac:error-alert, not the markup, which is the client's. -->
    <xsl:function name="ldh:error-alert" as="element()">
        <xsl:param name="title-key" as="xs:string"/> <!-- translations.rdf nodeID of the headline -->
        <xsl:param name="explanation-key" as="xs:string"/> <!-- nodeID of the sentence under it; ac:http-error-key() derives one from a status -->
        <xsl:param name="uri" as="xs:anyURI?"/> <!-- what could not be reached, linked under the sentence -->

        <xsl:variable name="translations" select="ldh:translations()" as="document-node()"/>
        <xsl:variable name="title" as="item()*">
            <xsl:apply-templates select="key('resources', $title-key, $translations)" mode="ac:label"/>
        </xsl:variable>
        <xsl:variable name="text" as="item()*">
            <xsl:apply-templates select="key('resources', $explanation-key, $translations)" mode="ac:label"/>
        </xsl:variable>

        <xsl:sequence select="ac:error-alert($title, $text, $uri)"/>
    </xsl:function>

    <!-- the label of a class given as a bare URI: rdfs:Resource takes the app catalog's localized label,
         everything else delegates to the ac:object-label machinery over a synthesized object node, so the
         load-guarded document lookup (with its SAXON catalog / SaxonJS documentPool duals) lives in one
         place - the ac:object-label mode. The atomic-URI signature exists because $for-class travels as
         xs:anyURI*, never as nodes the mode could dispatch on -->
    <xsl:function name="ldh:class-label" as="xs:string?">
        <xsl:param name="class" as="xs:anyURI"/>

        <xsl:choose>
            <xsl:when test="$class = '&rdfs;Resource'">
                <xsl:value-of>
                    <xsl:apply-templates select="key('resources', 'resource', ldh:translations())" mode="ac:label"/>
                </xsl:value-of>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="object" as="document-node()">
                    <xsl:document>
                        <rdf:Description rdf:resource="{$class}"/>
                    </xsl:document>
                </xsl:variable>

                <xsl:sequence select="ac:object-label($object/rdf:Description/@rdf:resource)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- the classes a constructor declares for the objects of this property: the marker the subject's own class
         constructor puts under the same predicate, minus rdfs:Class, which every marker carries. The row asks
         once per property and hands the answer to the control (to scope its combobox) and to the value's
         annotation (to name the chip) as $for-class -->
    <xsl:function name="ldh:constructor-range" as="xs:anyURI*">
        <xsl:param name="property" as="element()"/>
        <xsl:param name="constructor" as="document-node()?"/>
        <xsl:variable name="property-uri" select="$property/concat(namespace-uri(), local-name())" as="xs:string"/>

        <xsl:sequence select="if ($constructor) then distinct-values(key('resources', key('resources-by-type', $property/../rdf:type/@rdf:resource, $constructor)/*[concat(namespace-uri(), local-name()) = $property-uri]/@rdf:nodeID, $constructor)/rdf:type/@rdf:resource[not(. = '&rdfs;Class')]) else ()"/>
    </xsl:function>

    <xsl:function name="ldh:href" as="xs:anyURI">
        <xsl:param name="uri" as="xs:anyURI?"/>

        <xsl:sequence select="ldh:href($uri, map{}, ())"/>
    </xsl:function>

    <xsl:function name="ldh:href" as="xs:anyURI">
        <xsl:param name="uri" as="xs:anyURI?"/>
        <xsl:param name="query-params" as="map(xs:string, xs:string*)"/>
        
        <xsl:sequence select="ldh:href($uri, $query-params, ())"/>
    </xsl:function>

    <xsl:function name="ldh:href" as="xs:anyURI">
        <xsl:param name="uri" as="xs:anyURI?"/>
        <xsl:param name="query-params" as="map(xs:string, xs:string*)"/>
        <xsl:param name="fragment" as="xs:string?"/>

        <xsl:choose>
            <!-- cross-origin URI - wrap in ?uri= on the page origin so the request stays same-origin (carries credentials, then ProxyRequestFilter forwards) -->
            <xsl:when test="$uri and not(ldh:is-local($uri))">
                <xsl:sequence select="xs:anyURI(ac:build-uri(ac:absolute-path(ldh:request-uri()), map:merge((map{ 'uri': string($uri) }, $query-params))) || (if ($fragment) then ('#' || $fragment) else ()))"/>
            </xsl:when>
            <!-- local URI -->
            <xsl:otherwise>
                <xsl:variable name="parsed-query-params" select="ldh:parse-query-params(substring-after(ac:document-uri($uri), '?'))" as="map(xs:string, xs:string*)"/>
                <xsl:sequence select="xs:anyURI(ac:build-uri(ac:absolute-path($uri), map:merge(($parsed-query-params, $query-params), map{ 'duplicates': 'use-last' } )) || (if ($fragment) then ('#' || $fragment) else ()))"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- the link to a resource named in data read from a service. A service that says ldh:dereferenceable false describes
         the resources its results name itself, and they have no documents: the link is a DESCRIBE of the resource on the
         service's endpoint, carrying the service along as the 'service' display parameter so that the page it opens links
         its own resources the same way. Without such a service (none, or one that does not say so) the link is to the
         resource's document, as always -->
    <xsl:function name="ldh:resource-href" as="xs:anyURI">
        <xsl:param name="uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="service" as="element()?"/>

        <xsl:variable name="endpoint" select="$service[ldh:is-dereferenceable(.) = false()]/sd:endpoint/@rdf:resource" as="attribute()?"/>
        <xsl:choose>
            <xsl:when test="$endpoint">
                <xsl:sequence select="ldh:href(ac:build-uri(xs:anyURI($endpoint), map{ 'query': 'DESCRIBE &lt;' || $uri || '&gt;' }), map{ 'service': string($service/@rdf:about) }, ())"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ldh:href(ac:document-uri($uri), map{}, $fragment)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- whether the resources a service's results name have documents of their own: true unless it says ldh:dereferenceable false -->
    <xsl:function name="ldh:is-dereferenceable" as="xs:boolean">
        <xsl:param name="service" as="element()"/>

        <xsl:sequence select="not($service/ldh:dereferenceable = ('false', '0'))"/>
    </xsl:function>

    <!-- inverse of ldh:href: given a navigable href, return { doc-uri, query-params, fragment }.
         cross-origin direct: href IS the doc URI (its query is part of the resource identity, no LDH display params).
         local proxied (?uri=...): unwrap the inner URI (keeping its query); outer query minus 'uri' is LDH display params.
         pure local: strip query/fragment off path; outer query is LDH display params. -->
    <xsl:function name="ldh:parse-href" as="map(xs:string, item()?)">
        <xsl:param name="href" as="xs:anyURI"/>

        <xsl:variable name="is-local" select="ldh:is-local($href)" as="xs:boolean"/>
        <xsl:variable name="query-params" select="ldh:parse-query-params(substring-after(ac:document-uri($href), '?'))" as="map(xs:string, xs:string*)"/>
        <xsl:variable name="fragment" select="ac:fragment-id($href)" as="xs:string?"/>

        <xsl:choose>
            <xsl:when test="not($is-local)">
                <xsl:sequence select="map{ 'doc-uri': ac:document-uri($href), 'query-params': map{}, 'fragment': $fragment }"/>
            </xsl:when>
            <xsl:when test="map:contains($query-params, 'uri')">
                <xsl:sequence select="map{ 'doc-uri': ac:document-uri(xs:anyURI(map:get($query-params, 'uri'))), 'query-params': map:remove($query-params, 'uri'), 'fragment': $fragment }"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="map{ 'doc-uri': ac:absolute-path($href), 'query-params': $query-params, 'fragment': $fragment }"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <xsl:function name="ldh:build-query" as="map(xs:string, xs:string*)">
        <xsl:param name="mode" as="xs:anyURI*"/>

        <xsl:sequence select="if (exists($mode)) then map{ 'mode': for $m in $mode return string($m) } else map{}"/>
    </xsl:function>

    <!-- SSR: a SPARQL Protocol POST through the ldh:send-request extension function, the server's only HTTP primitive -->
    <xsl:function name="ldh:query-result" as="document-node()?" use-when="system-property('xsl:product-name') = 'SAXON'">
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="query" as="xs:string"/>

        <xsl:sequence select="ldh:send-request($endpoint, 'POST', 'application/sparql-query', $query, map{ 'Accept': 'application/rdf+xml, application/sparql-results+xml' })"/>
    </xsl:function>

    <!-- CSR: a SPARQL Protocol GET loaded with document(), an endpoint on another origin through the ?uri= proxy -->
    <xsl:function name="ldh:query-result" as="document-node()" use-when="system-property('xsl:product-name') = 'SaxonJS'">
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="query" as="xs:string"/>
        <xsl:variable name="results-uri" select="ac:build-uri($endpoint, map{ 'query': $query })" as="xs:anyURI"/>
        <xsl:variable name="request-uri" select="ldh:href($results-uri, map{})" as="xs:anyURI"/>

        <xsl:sequence select="document($request-uri)"/>
    </xsl:function>

    <xsl:function name="ac:mode" as="xs:anyURI">
        <xsl:param name="doc" as="document-node()"/>
        <xsl:variable name="block-uris" select="key('resources', ac:absolute-path(ldh:base-uri($doc)), $doc)/rdf:*[starts-with(local-name(), '_')]/@rdf:resource" as="xs:anyURI*"/>
        <xsl:variable name="has-content" select="exists($block-uris)" as="xs:boolean"/>
        
        <xsl:choose>
            <xsl:when test="ldh:query-params()?mode">
                <xsl:sequence select="xs:anyURI(ldh:query-params()?mode)"/>
            </xsl:when>
            <xsl:when test="$has-content">
                <xsl:sequence select="xs:anyURI('&ldh;ContentMode')"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="xs:anyURI('&ac;ReadMode')"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- fetches the spin:constructor query texts for the whole type set (subclass closure, DISTINCT). Shared with the SaxonJS constructor machinery in client/functions.xsl -->
    <xsl:function name="ldh:constructor-query" as="xs:string">
        <xsl:param name="types" as="xs:anyURI*"/>

        <xsl:sequence select="'SELECT DISTINCT ?constructor ?text WHERE { VALUES ?type { ' || string-join(for $type in $types return '&lt;' || $type || '&gt;', ' ') || ' } ?type &lt;http://www.w3.org/2000/01/rdf-schema#subClassOf&gt;* ?class . ?class &lt;http://spinrdf.org/spin#constructor&gt; ?constructor . ?constructor &lt;http://spinrdf.org/sp#text&gt; ?text . }'"/>
    </xsl:function>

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

    <!-- Pure derivation: produces an instance document from a class-keyed, bnode-prototyped constructor by re-keying the prototype Description (the one whose rdf:type matches $for-class) under the given identity. The input constructor is not modified. Pass $about to mint a URI-identified instance (the document-creation case and the fragment-instance case) or $nodeID to mint a bnode-identified instance with a deterministic label. Implementation reuses the existing mode="ldh:SetResourceID" pass — it's the same identity-rewrite, just exposed as a function so call sites can keep the constructor pure and derive the instance separately. -->
    <xsl:function name="ldh:instantiate-constructor" as="document-node()">
        <xsl:param name="constructor" as="document-node()"/>
        <xsl:param name="for-class" as="xs:anyURI"/>
        <xsl:param name="about" as="xs:anyURI?"/>
        <xsl:param name="nodeID" as="xs:string?"/>

        <xsl:document>
            <xsl:apply-templates select="$constructor" mode="ldh:SetResourceID">
                <xsl:with-param name="for-class" select="$for-class" tunnel="yes"/>
                <xsl:with-param name="about" select="$about" tunnel="yes"/>
                <xsl:with-param name="nodeID" select="$nodeID" tunnel="yes"/>
            </xsl:apply-templates>
        </xsl:document>
    </xsl:function>

    <!-- Pure derivation: the instance document with one property of one resource given a value. A constructor's marker
         (the typed bnode a value is to be picked for) is replaced by $object, and the marker's own Description goes with
         it, as a typing-only bnode nobody names any more would otherwise be rendered as a resource of its own; a
         property the resource lacks is added. What a creating flow already knows is written into the instance this
         way (the container a view's rows live in, the page a Create menu was opened on, the topic a document is made
         for), so the form shows it as a value rather than a lookup, and a value it remains the reader's to change. -->
    <xsl:function name="ldh:set-object" as="document-node()">
        <xsl:param name="doc" as="document-node()"/>
        <xsl:param name="subject" as="xs:string"/>
        <xsl:param name="property" as="xs:anyURI"/>
        <xsl:param name="object" as="xs:anyURI"/>

        <xsl:document>
            <xsl:apply-templates select="$doc" mode="ldh:SetObject">
                <xsl:with-param name="subject" select="$subject" tunnel="yes"/>
                <xsl:with-param name="property" select="$property" tunnel="yes"/>
                <xsl:with-param name="object" select="$object" tunnel="yes"/>
            </xsl:apply-templates>
        </xsl:document>
    </xsl:function>

    <xsl:mode name="ldh:SetObject" on-no-match="shallow-copy"/>

    <!-- a pattern cannot read a template parameter, so one rule looks at every description and decides: the subject
         gets the object; the marker the subject's property pointed at, which nothing else names, goes; the rest is copied -->
    <xsl:template match="rdf:RDF/*[@rdf:about or @rdf:nodeID]" mode="ldh:SetObject">
        <xsl:param name="subject" as="xs:string" tunnel="yes"/>
        <xsl:param name="property" as="xs:anyURI" tunnel="yes"/>
        <xsl:param name="object" as="xs:anyURI" tunnel="yes"/>
        <xsl:variable name="id" select="(@rdf:about, @rdf:nodeID)[1]" as="xs:string"/>
        <xsl:variable name="referrers" select="if (@rdf:nodeID) then key('predicates-by-object', @rdf:nodeID) else ()" as="element()*"/>
        <xsl:variable name="marker" select="exists(@rdf:nodeID) and not(* except rdf:type) and exists($referrers) and (every $r in $referrers satisfies (concat(namespace-uri($r), local-name($r)) = $property and ($r/../@rdf:about, $r/../@rdf:nodeID) = $subject))" as="xs:boolean"/>

        <xsl:choose>
            <xsl:when test="$marker"/>
            <xsl:when test="$id = $subject">
                <xsl:copy>
                    <xsl:copy-of select="@*"/>
                    <xsl:for-each select="*">
                        <xsl:choose>
                            <xsl:when test="concat(namespace-uri(), local-name()) = $property">
                                <xsl:copy>
                                    <xsl:copy-of select="@* except (@rdf:resource, @rdf:nodeID)"/>
                                    <xsl:attribute name="rdf:resource" select="$object"/>
                                </xsl:copy>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:copy-of select="."/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:for-each>
                    <xsl:if test="not(*[concat(namespace-uri(), local-name()) = $property])">
                        <!-- the predicate URI split as ldh:triples-to-descriptions splits it -->
                        <xsl:variable name="namespace" select="if (contains($property, '#')) then substring-before($property, '#') || '#' else replace($property, '[^/]+$', '')" as="xs:string"/>
                        <xsl:element namespace="{$namespace}" name="ns:{substring-after($property, $namespace)}">
                            <xsl:attribute name="rdf:resource" select="$object"/>
                        </xsl:element>
                    </xsl:if>
                </xsl:copy>
            </xsl:when>
            <xsl:otherwise>
                <xsl:copy-of select="."/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- Pure derivation: folds a SHACL-derived constructor and a SPIN-derived constructor into one bnode-prototyped constructor for $for-class. Aligns the SPIN side's prototype bnode label to the SHACL side's (via mode="ldh:RenameBnode"), then groups Descriptions by identity so the two prototypes collapse into one with combined children. Value-range siblings on each side keep their own bnode labels and stay as distinct Descriptions in the merged doc. When the SHACL side has no prototype Description for $for-class (e.g. no NodeShape targets that class), returns the SPIN side unchanged. -->
    <xsl:function name="ldh:merge-constructors" as="document-node()">
        <xsl:param name="shape-constructor" as="document-node()?"/>
        <xsl:param name="spin-constructor" as="document-node()"/>
        <xsl:param name="for-class" as="xs:anyURI"/>

        <!-- Prototype = the Description that (a) carries $for-class as a type and (b) has property assertions beyond rdf:type. The [* except rdf:type] guard excludes pure-typing Descriptions (e.g. <rdf:Description rdf:nodeID="A1"><rdf:type rdf:resource="…/Class"/></rdf:Description> emitted as a range marker on a property). The [1] tiebreaker handles constructors that legitimately ship multiple instances of $for-class (content-block co-shipping, nested templates); the merge keys off whichever prototype we name here, others stay as distinct siblings. -->
        <xsl:variable name="shape-proto-id" select="($shape-constructor/rdf:RDF/*[rdf:type/@rdf:resource = $for-class][* except rdf:type]/@rdf:nodeID/string())[1]" as="xs:string?"/>
        <!-- A class with a shape but no constructor still has a SPIN side: ldh:construct-instance types the
             _:instance bnode with $for-class even when no constructor text came back, so the SPIN doc holds a
             pure-typing instance and nothing else. The guard above cannot tell it from a range marker, so
             it was never aligned to the shape's prototype and survived beside it - and every flow that then
             looked for THE $for-class resource found two (the type combobox: "Required cardinality ... is
             exactly one; supplied value contains 2 items"). What tells the instance from a marker is that
             nothing points at it: a marker is the object of a property template, the instance of nothing.
             Fall back to that unreferenced typing-only Description so it collapses into the shape prototype. -->
        <xsl:variable name="spin-proto-id" select="($spin-constructor/rdf:RDF/*[rdf:type/@rdf:resource = $for-class][* except rdf:type]/@rdf:nodeID/string(), $spin-constructor/rdf:RDF/*[@rdf:nodeID][rdf:type/@rdf:resource = $for-class][not(* except rdf:type)][not(key('predicates-by-object', @rdf:nodeID, $spin-constructor))]/@rdf:nodeID/string())[1]" as="xs:string?"/>

        <xsl:choose>
            <xsl:when test="empty($shape-proto-id)">
                <xsl:sequence select="$spin-constructor"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="spin-aligned" as="document-node()">
                    <xsl:choose>
                        <xsl:when test="exists($spin-proto-id) and $spin-proto-id != $shape-proto-id">
                            <xsl:document>
                                <xsl:apply-templates select="$spin-constructor" mode="ldh:RenameBnode">
                                    <xsl:with-param name="from" select="$spin-proto-id" tunnel="yes"/>
                                    <xsl:with-param name="to" select="$shape-proto-id" tunnel="yes"/>
                                </xsl:apply-templates>
                            </xsl:document>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:sequence select="$spin-constructor"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:variable>

                <xsl:document>
                    <rdf:RDF>
                        <xsl:for-each-group select="$shape-constructor/rdf:RDF/*, $spin-aligned/rdf:RDF/*" group-by="(@rdf:about, @rdf:nodeID)[1]">
                            <xsl:copy>
                                <xsl:copy-of select="@*"/>
                                <xsl:for-each-group select="current-group()/*" group-by="(@rdf:resource, @rdf:nodeID, node(), @rdf:datatype, @xml:lang)[1]">
                                    <xsl:sequence select="."/>
                                </xsl:for-each-group>
                            </xsl:copy>
                        </xsl:for-each-group>
                    </rdf:RDF>
                </xsl:document>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Alpha-renames every @rdf:nodeID equal to $from (in scope as a tunnel param) to $to, identity-copies everything else. Covers both the Description's own @rdf:nodeID (prototype identity) and back-references on property elements (e.g. <foaf:knows rdf:nodeID="X"/>) so RDF graph references stay intact across the rename. -->
    <xsl:template match="@rdf:nodeID" mode="ldh:RenameBnode" priority="1">
        <xsl:param name="from" as="xs:string" tunnel="yes"/>
        <xsl:param name="to" as="xs:string" tunnel="yes"/>

        <xsl:choose>
            <xsl:when test=". = $from">
                <xsl:attribute name="rdf:nodeID" select="$to"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:copy/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <xsl:template match="@* | node()" mode="ldh:RenameBnode">
        <xsl:copy>
            <xsl:apply-templates select="@* | node()" mode="#current"/>
        </xsl:copy>
    </xsl:template>

    <!-- Builds the pure, bnode-prototyped constructor consumed by ac:FormControl from the two raw inputs the promise chain has fetched: $shapes (SHACL NodeShape RDF) and $constructed-doc (SPIN constructor RDF fetched via the ns SPARQL endpoint). Shared by every flow that ends in ac:FormControl (ldh:render-row-form for EDIT, ldh:render-row-form-violation for violation re-render, and the Phase 4 modal/app-settings/signup renderers to come) so the merge logic lives in exactly one place. Returns the SPIN side unchanged when shapes are absent (typical for system classes like sp:Describe), returns the merged doc when both sides exist (user-defined classes like skos:Concept with both SPIN defaults and SHACL constraints), or empty if neither side provides input. -->
    <xsl:function name="ldh:build-merged-constructor" as="document-node()?">
        <xsl:param name="shapes" as="document-node()?"/>
        <xsl:param name="constructed-doc" as="document-node()?"/>
        <xsl:param name="for-class" as="xs:anyURI?"/>

        <xsl:variable name="shape-instance-doc" as="document-node()?">
            <xsl:if test="exists($shapes)">
                <xsl:variable name="raw" as="document-node()">
                    <xsl:apply-templates select="$shapes" mode="ldh:Shape"/>
                </xsl:variable>
                <xsl:sequence select="ldh:reserialize($raw)"/>
            </xsl:if>
        </xsl:variable>

        <xsl:choose>
            <xsl:when test="exists($constructed-doc) and exists($for-class)">
                <xsl:sequence select="ldh:merge-constructors($shape-instance-doc, $constructed-doc, $for-class)"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="$constructed-doc"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- reserialize RDF/XML document by moving nested rdf:Descriptions to top-level following Jena's "plain" RDF/XML structure  -->
    <xsl:function name="ldh:reserialize" as="document-node()">
        <xsl:param name="doc" as="document-node()"/>
        
        <xsl:document>
            <xsl:apply-templates select="$doc" mode="ldh:Reserialize"/>
        </xsl:document>
    </xsl:function>

    <xsl:template match="rdf:RDF" mode="ldh:Reserialize" priority="1">
        <xsl:copy>
            <xsl:apply-templates select="@* | node()" mode="#current"/>

            <xsl:for-each select="rdf:Description/*/rdf:Description">
                <xsl:copy>
                    <xsl:attribute name="rdf:nodeID" select="generate-id()"/>
                    
                    <xsl:apply-templates select="@* | node()" mode="#current"/>
                </xsl:copy>
            </xsl:for-each>
        </xsl:copy>
    </xsl:template>

    <xsl:template match="rdf:Description/*[rdf:Description]" mode="ldh:Reserialize" priority="1">
        <xsl:copy>
            <xsl:attribute name="rdf:nodeID" select="generate-id(rdf:Description)"/>
        </xsl:copy>
    </xsl:template>

    <!-- identity transform -->
    <xsl:template match="@* | node()" mode="ldh:Reserialize">
        <xsl:copy>
            <xsl:apply-templates select="@* | node()" mode="#current"/>
        </xsl:copy>
    </xsl:template>

    <!-- caps a key component's length: SaxonJS backs distinct-values() and xsl:for-each-group with a hash trie whose
         insert recurses once per character of the key, so keys over the JS stack limit (~6-7K frames) crash the transform
         ("too much recursion"). Long values keep a prefix and fold the whole string into a length + rolling hash -->
    <xsl:function name="ldh:bounded-key" as="xs:string?">
        <xsl:param name="value" as="xs:string?"/>

        <xsl:sequence select="if (string-length($value) le 1000) then $value else concat(substring($value, 1, 100), '#', string-length($value), '#', fold-left(string-to-codepoints($value), 0, function($hash, $codepoint) { ($hash * 31 + $codepoint) mod 4294967296 }))"/>
    </xsl:function>

    <!-- identity of one triple given its RDF/XML property element, as subject | predicate | object.
         With $normalize-numerics, numeric literals are normalized so lexically different but equal values (1 vs 1.0) compare
         equal across serializations; without it, comparison is exactly lexical (canonical same-writer output makes that safe).
         XMLLiterals are keyed on their serialized content, bounded via ldh:bounded-key() so oversized literals don't overflow
         SaxonJS's per-character key recursion. Blank node labels are serializer-generated, so bnode-involving
         triples never compare equal across two documents -->
    <xsl:function name="ldh:triple-key" as="xs:string">
        <xsl:param name="property" as="element()"/>
        <xsl:param name="normalize-numerics" as="xs:boolean"/>

        <xsl:for-each select="$property">
            <xsl:sequence select="concat(../@rdf:about, '|', ../@rdf:nodeID, '|', namespace-uri(), local-name(), '|', @rdf:resource, @rdf:nodeID, ldh:bounded-key(if (@rdf:parseType = 'Literal') then serialize(node()) else if ($normalize-numerics and text() castable as xs:float) then string(xs:float(text())) else text()), '|', @rdf:datatype, @xml:lang)"/>
        </xsl:for-each>
    </xsl:function>

    <!-- one map entry per triple of a flat RDF/XML document, keyed with ldh:triple-key() -->
    <xsl:function name="ldh:triples-map" as="map(xs:string, element())">
        <xsl:param name="doc" as="document-node()"/>
        <xsl:param name="normalize-numerics" as="xs:boolean"/>

        <xsl:map>
            <xsl:for-each select="$doc/rdf:RDF/rdf:Description/*">
                <xsl:map-entry key="ldh:triple-key(., $normalize-numerics)" select="."/>
            </xsl:for-each>
        </xsl:map>
    </xsl:function>

    <!-- version-diff status of a whole resource description: added/removed when every one of its triples is one-sided, changed when only some are -->
    <xsl:function name="ldh:diff-class" as="xs:string?">
        <xsl:param name="resource" as="element()"/>
        <xsl:param name="added-keys" as="xs:string*"/>
        <xsl:param name="removed-keys" as="xs:string*"/>

        <!-- non-diff renders pass empty key sets - skip the per-triple key serialization entirely -->
        <xsl:variable name="triple-keys" select="if (empty(($added-keys, $removed-keys))) then () else $resource/* ! ldh:triple-key(., false())" as="xs:string*"/>
        <xsl:choose>
            <xsl:when test="exists($triple-keys) and (every $triple-key in $triple-keys satisfies $triple-key = $added-keys)">
                <xsl:sequence select="'diff-added'"/>
            </xsl:when>
            <xsl:when test="exists($triple-keys) and (every $triple-key in $triple-keys satisfies $triple-key = $removed-keys)">
                <xsl:sequence select="'diff-removed'"/>
            </xsl:when>
            <xsl:when test="$triple-keys = ($added-keys, $removed-keys)">
                <xsl:sequence select="'diff-changed'"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="()"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <xsl:function name="ldh:parse-query-params" as="map(xs:string, xs:string*)">
        <xsl:param name="query-string" as="xs:string"/>

        <xsl:sequence select="map:merge(
            tokenize($query-string, '&amp;')[normalize-space()]
            !
            (let $p := tokenize(., '=')
             return map:entry(
               ldh:url-decode($p[1]),
               if (count($p) &gt; 1)
               then ldh:url-decode(string-join(subsequence($p, 2), '='))
               else ''
             ))
            ,
            map { 'duplicates': 'combine' }
        )"/>
    </xsl:function>

    <!-- SHARED FUNCTIONS -->

    <!-- TO-DO: move down to Web-Client -->
    <xsl:function name="ac:image" as="attribute()*">
        <xsl:param name="resource" as="element()"/>

        <xsl:variable name="images" as="attribute()*">
            <xsl:apply-templates select="$resource" mode="ac:image"/>
        </xsl:variable>
        <xsl:sequence select="$images"/>
    </xsl:function>

    <!-- SET DOCUMENT URI -->
    
    <!-- resource has to have properties other than rdf:type -->
    <xsl:template match="rdf:Description[@rdf:nodeID][* except rdf:type]" mode="ldh:SetResourceID" priority="1">
        <xsl:param name="for-class" as="xs:anyURI" tunnel="yes"/>
        <xsl:param name="about" as="xs:anyURI?" tunnel="yes"/>
        <xsl:param name="nodeID" as="xs:string?" tunnel="yes"/>
        
        <xsl:copy>
            <xsl:choose>
                <xsl:when test="rdf:type/@rdf:resource = $for-class">
                    <xsl:choose>
                        <xsl:when test="$about">
                            <xsl:attribute name="rdf:about" select="$about"/> <!-- suppress @rdf:nodeID -->
                        </xsl:when>
                        <xsl:when test="$nodeID">
                            <xsl:attribute name="rdf:nodeID" select="$nodeID"/>
                        </xsl:when>
                    </xsl:choose>

                    <xsl:apply-templates select="node()" mode="#current"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:apply-templates select="@* | node()" mode="#current"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:copy>
    </xsl:template>

    <!-- identity transform -->
    <xsl:template match="@* | node()" mode="ldh:SetResourceID">
        <xsl:copy>
            <xsl:apply-templates select="@* | node()" mode="#current"/>
        </xsl:copy>
    </xsl:template>

    <!-- SET PRIMARY TOPIC -->

    <xsl:template match="rdf:Description[@rdf:nodeID]" mode="ldh:SetPrimaryTopic" priority="1">
        <xsl:param name="doc-uri" as="xs:string" tunnel="yes"/>

        <!-- suppress the old foaf:primaryTopic object resource which is not used anymore -->
        <!-- check if the bnode ID of this resource equals the foaf:primaryTopic/@rdf:nodeID of the document instance -->
        <xsl:if test="not(@rdf:nodeID = key('resources', $doc-uri)/foaf:primaryTopic/@rdf:nodeID)">
            <xsl:next-match/>
        </xsl:if>
    </xsl:template>

    <!-- link document instance to the topic instance using foaf:primaryTopic -->
    <xsl:template match="rdf:Description/foaf:primaryTopic[@rdf:nodeID]" mode="ldh:SetPrimaryTopic" priority="1">
        <xsl:param name="topic-id" as="xs:string?" tunnel="yes"/>
        <xsl:param name="doc-uri" as="xs:string" tunnel="yes"/>

        <xsl:copy>
            <xsl:choose>
                <!-- check subject URI of this resource -->
                <xsl:when test="$topic-id and ../@rdf:about = $doc-uri">
                    <!-- overwrite existing value with $topic-id -->
                    <xsl:attribute name="rdf:nodeID" select="$topic-id"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:apply-templates select="@* | node()" mode="#current"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:copy>
    </xsl:template>

    <!-- identity transform -->
    <xsl:template match="@* | node()" mode="ldh:SetPrimaryTopic">
        <xsl:copy>
            <xsl:apply-templates select="@* | node()" mode="#current"/>
        </xsl:copy>
    </xsl:template>

    <!-- version-diff status of a single property value -->
    <xsl:function name="ldh:value-diff-class" as="xs:string?">
        <xsl:param name="property" as="element()"/>
        <xsl:param name="added-keys" as="xs:string*"/>
        <xsl:param name="removed-keys" as="xs:string*"/>

        <!-- non-diff renders pass empty key sets - skip the key serialization entirely -->
        <xsl:if test="exists(($added-keys, $removed-keys))">
            <xsl:variable name="triple-key" select="ldh:triple-key($property, false())" as="xs:string"/>
            <xsl:sequence select="if ($triple-key = $added-keys) then 'diff-added' else if ($triple-key = $removed-keys) then 'diff-removed' else ()"/>
        </xsl:if>
    </xsl:function>

    <!-- reduces an RDF literal's datatype to the XSD type that processing keys off: the derived types collapse onto the primitive
         that carries their ordering and value space, so consumers switch on a handful of families instead of enumerating XSD.
         'string' is the fallback for datatypes with no ordering of their own - xs:string and its subtypes, xs:anyURI, the binaries,
         the gregorians, QNames - and for untyped values, which are plain literals and therefore strings under RDF 1.1. -->

    <xsl:function name="ldh:datatype-family" as="xs:string">
        <xsl:param name="datatype" as="xs:anyURI?"/>

        <xsl:choose>
            <xsl:when test="$datatype = ('&xsd;integer', '&xsd;long', '&xsd;int', '&xsd;short', '&xsd;byte', '&xsd;nonNegativeInteger', '&xsd;positiveInteger', '&xsd;nonPositiveInteger', '&xsd;negativeInteger', '&xsd;unsignedLong', '&xsd;unsignedInt', '&xsd;unsignedShort', '&xsd;unsignedByte')">integer</xsl:when>
            <xsl:when test="$datatype = '&xsd;decimal'">decimal</xsl:when>
            <xsl:when test="$datatype = ('&xsd;double', '&xsd;float')">double</xsl:when>
            <xsl:when test="$datatype = ('&xsd;dateTime', '&xsd;dateTimeStamp')">dateTime</xsl:when>
            <xsl:when test="$datatype = '&xsd;date'">date</xsl:when>
            <xsl:when test="$datatype = '&xsd;time'">time</xsl:when>
            <xsl:when test="$datatype = '&xsd;yearMonthDuration'">yearMonthDuration</xsl:when>
            <xsl:when test="$datatype = '&xsd;dayTimeDuration'">dayTimeDuration</xsl:when>
            <xsl:when test="$datatype = '&xsd;duration'">duration</xsl:when>
            <xsl:when test="$datatype = '&xsd;boolean'">boolean</xsl:when>
            <xsl:otherwise>string</xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- the xs:dateTime value of a date or dateTime literal, or () when it is neither, so the two granularities can be compared
         against each other - xs:date and xs:dateTime are not mutually comparable, and a timestamp property carries either.
         Casting through xs:date rather than appending 'T00:00:00' to the lexical form is what makes a zoned date work: the
         concatenation puts the timezone before the time part, and the result is not a valid xs:dateTime. -->

    <xsl:function name="ldh:date-time" as="xs:dateTime?">
        <xsl:param name="value" as="xs:string?"/>

        <xsl:sequence select="if ($value castable as xs:dateTime) then xs:dateTime($value) else if ($value castable as xs:date) then xs:dateTime(xs:date($value)) else ()"/>
    </xsl:function>

    <!-- COMBOBOX -->

    <xsl:template name="ldh:Combobox">
        <xsl:param name="type" select="'text'" as="xs:string"/>
        <xsl:param name="id" select="generate-id()" as="xs:string"/>
        <xsl:param name="class" select="'resource-combobox combobox'" as="xs:string?"/>
        <xsl:param name="value" as="xs:string?"/>
        <xsl:param name="list-class" select="'resource-combobox combobox'" as="xs:string"/>
        <xsl:param name="list-id" select="concat('ul-', $id)" as="xs:string"/>
        <xsl:param name="for-class" as="xs:anyURI*"/>

        <div class="ac-combobox sz-sm is-iri">
            <!-- data-for-class sits on the box, the input's parent, where the lookup handlers read it -->
            <div class="ac-cb-box">
                <xsl:if test="exists($for-class)">
                    <xsl:attribute name="data-for-class" select="string-join($for-class, ' ')"/>
                </xsl:if>

                <span class="msi outline sm" aria-hidden="true">search</span>
                <xsl:call-template name="xhtml:Input">
                    <xsl:with-param name="name" select="'ou'"/>
                    <xsl:with-param name="type" select="$type"/>
                    <xsl:with-param name="id" select="$id"/>
                    <xsl:with-param name="class" select="$class"/>
                    <xsl:with-param name="value" select="$value"/>
                    <xsl:with-param name="autocomplete" select="false()"/>
                </xsl:call-template>
            </div>

            <div class="ac-cb-panel {$list-class}" id="{$list-id}" role="listbox" style="display: none;"></div>
        </div>
    </xsl:template>

    <!-- FORM CONTROL -->
    
    <!-- Container/Item subject input: slug-style UI (base URI + editable slug + trailing /). Matches both @rdf:nodeID (initial SPIN-constructed creation: resource is a blank node) and @rdf:about (constraint-violation re-render: response body carries the submitted URI). Same body works for both because $action carries the resource URL in either case. -->
    <xsl:template match="*[rdf:type/@rdf:resource = ('&dh;Container', '&dh;Item')]/@rdf:about | *[rdf:type/@rdf:resource = ('&dh;Container', '&dh;Item')]/@rdf:nodeID" mode="ac:FormControl" priority="1">
        <xsl:param name="type" select="'text'" as="xs:string"/>
        <xsl:param name="id" select="generate-id()" as="xs:string"/>
        <xsl:param name="class" select="'slug subject-slug'" as="xs:string?"/>
        <xsl:param name="disabled" select="false()" as="xs:boolean"/>
        <xsl:param name="action" tunnel="yes"/>
        <!-- the parent and the slug are the form action's last two segments: the action is where the document goes, and it
             follows the container the form names (client/modal.xsl, ldh:remint-document), which the page's own URI does not -->
        <xsl:param name="parent" select="replace($action, '[^/]+/$', '')" as="xs:string"/>
        <xsl:param name="slug" select="replace($action, '^.*/([^/]+)/$', '$1')" as="xs:string"/>
        <xsl:param name="tools" as="element()*"/>

        <div class="ldh-subject">
            <xsl:if test="$type = 'hidden'">
                <xsl:attribute name="style" select="'display: none'"/>
            </xsl:if>

            <!-- document hierarchy locks the term type to URI; the disabled select keeps the subject-type slot the type-flip handler expects -->
            <span class="ac-select-locked sz-sm">
                <span class="msi outline sm" aria-hidden="true">lock</span>
                <span class="lk-val"><xsl:apply-templates select="key('resources', 'term-uri', ldh:translations())" mode="ac:label"/></span>
                <select class="subject-type" disabled="disabled" tabindex="-1">
                    <option value="su" selected="selected"><xsl:apply-templates select="key('resources', 'term-uri', ldh:translations())" mode="ac:label"/></option>
                </select>
            </span>

            <label class="uri-field create">
                <input type="hidden" name="su" value="{$action}"/>
                <span class="msi outline sm" aria-hidden="true">folder</span>
                <span class="parent">
                    <xsl:value-of select="$parent"/>
                </span>
                <xsl:call-template name="xhtml:Input">
                    <xsl:with-param name="type" select="'text'"/>
                    <!-- <xsl:with-param name="id" select="$id"/> -->
                    <xsl:with-param name="value" select="$slug"/>
                    <xsl:with-param name="class" select="$class"/>
                    <xsl:with-param name="disabled" select="$disabled"/>
                </xsl:call-template>
                <span class="trail">/</span>
            </label>

            <div class="ldh-subject-tools">
                <xsl:sequence select="$tools"/>
            </div>
        </div>
    </xsl:template>

    <!-- translations.rdf key for a violation without an authored message, chosen by what the violation carries -->
    <xsl:function name="ldh:violation-key" as="xs:string">
        <xsl:param name="violation" as="element()"/>

        <xsl:sequence select="if ($violation/spin:violationValue) then 'violation-invalid-value' else 'violation-constraint'"/>
    </xsl:function>

    <!-- PROPERTY LABEL -->

    <!-- the single-label cell of a property group: predicate label, required marker, description toggletip.
         Hand-built form rows apply this instead of retyping the anatomy -->
    <xsl:template match="node() | @*" mode="ldh:PropertyLabel">
        <xsl:param name="this" as="xs:anyURI?"/>
        <xsl:param name="label" as="item()*"/>
        <xsl:param name="required" select="false()" as="xs:boolean"/>
        <xsl:param name="description" as="xs:string?"/>

        <div class="label">
            <span class="lbl-row">
                <span class="pred">
                    <xsl:if test="exists($this)">
                        <xsl:attribute name="title" select="$this"/>
                    </xsl:if>

                    <xsl:sequence select="$label"/>
                </span>

                <xsl:if test="$required">
                    <!-- the design keeps the star its own aria-hidden span; .ac-label-aux is the
                         end-aligned aux-text slot, which pushed the star to the far edge -->
                    <span class="req" aria-hidden="true">
                        <xsl:attribute name="title">
                            <xsl:apply-templates select="key('resources', 'required', ldh:translations())" mode="ac:label"/>
                        </xsl:attribute>
                        <xsl:text>*</xsl:text>
                    </span>
                    <span class="ac-vh">
                        <xsl:apply-templates select="key('resources', 'required', ldh:translations())" mode="ac:label"/>
                    </span>
                </xsl:if>

                <xsl:if test="$description">
                    <span class="ac-tip-anchor">
                        <button type="button" class="ac-toggletip-btn" aria-expanded="false" aria-label="{$label}">
                            <span class="msi outline sm" aria-hidden="true">info</span>
                        </button>
                        <span class="ac-tip sd-bottom va-neutral description" role="status" style="max-width: 260px; display: none">
                            <xsl:sequence select="$description"/>
                            <span class="ac-tip-tip"></span>
                        </span>
                    </span>
                </xsl:if>
            </span>
        </div>
    </xsl:template>

    <!-- BLOCK BLANK -->

    <!-- the design system's empty block body: quiet inbox glyph, "No results." message and an
         explanation sub-line. The empty state lives here alone - block headers carry no marker for it -->
    <xsl:template match="node() | @*" mode="ldh:BlockBlank">
        <xsl:param name="msg-key" select="'no-results'" as="xs:string"/>
        <xsl:param name="sub-key" select="'no-results-explanation'" as="xs:string?"/>
        <xsl:param name="action" as="item()*"/>

        <div class="ldh-block-blank" role="status">
            <span class="msi outline" aria-hidden="true">inbox</span>
            <span class="bb-msg">
                <xsl:apply-templates select="key('resources', $msg-key, ldh:translations())" mode="ac:label"/>
            </span>
            <xsl:if test="$sub-key">
                <span class="bb-sub">
                    <xsl:apply-templates select="key('resources', $sub-key, ldh:translations())" mode="ac:label"/>
                </span>
            </xsl:if>
            <xsl:if test="exists($action)">
                <!-- the design's recovery slot: the one action that resolves the empty state -->
                <div class="bb-act">
                    <xsl:sequence select="$action"/>
                </div>
            </xsl:if>
        </div>
    </xsl:template>

    <!-- The skeleton loading body (.ldh-block-loading) has no emitter here. Its one caller was the view
         block's re-query, where it was the wrong state: a skeleton stands in for content whose shape is
         known but which is not yet drawn, and a re-query's results are already on the screen. Holding them
         in place and marking them busy (ldh:begin-view-refresh) tells the same truth without collapsing the
         block to the placeholder's height and back on every page flip. A block still resolving what it is
         keeps the collapsed ldh:BlockBar. -->

    <!-- BLOCK BAR -->

    <!-- the design system's collapsed block-loading strip: is-loading on the block wrapper shows the bar
         and hides the body; the sweep runs indeterminate until a handler sets a determinate width -->
    <xsl:template match="node() | @*" mode="ldh:BlockBar">
        <div class="ldh-block-bar" role="progressbar" aria-label="{ac:label(key('resources', 'loading', ldh:translations()))}"></div>
    </xsl:template>

    <!-- PROGRESS BAR -->

    <!-- the design system's progress bar anatomy -->
    <xsl:template match="node() | @*" mode="ldh:ProgressBar">
        <xsl:param name="class" select="'ac-pbar ht-sm'" as="xs:string"/>
        <xsl:param name="width" select="'0%'" as="xs:string?"/>

        <div class="{$class}">
            <div class="ac-pbar-track" role="progressbar" aria-valuemin="0" aria-valuemax="100" aria-label="{ac:label(key('resources', 'loading', ldh:translations()))}">
                <div class="ac-pbar-fill">
                    <xsl:if test="$width">
                        <xsl:attribute name="style" select="'width: ' || $width || ';'"/>
                    </xsl:if>
                </div>
            </div>
        </div>
    </xsl:template>

    <!-- MODAL -->

    <!-- the design system's modal dialog shell: sized dialog, optionally in a variant (va-hero), with
         head (icon/eyebrow/title/sub slots and the close button emitted once) and body; the backdrop
         stays at the call site, which owns
         placement and the modal-* marker classes. The constructor-template modal keeps its own shell -
         its form element wraps head and body, which this anatomy cannot express -->
    <xsl:template match="node() | @*" mode="ldh:Modal">
        <xsl:param name="size" select="'sz-lg'" as="xs:string"/>
        <xsl:param name="variant" as="xs:string?"/>
        <xsl:param name="icon" as="item()*"/>
        <xsl:param name="eyebrow" as="item()*"/>
        <xsl:param name="title" as="item()*"/>
        <xsl:param name="title-id" select="'modal-title-' || generate-id()" as="xs:string?"/>
        <xsl:param name="sub" as="item()*"/>
        <xsl:param name="flush" select="false()" as="xs:boolean"/>
        <xsl:param name="body" as="item()*"/>
        <xsl:param name="foot" as="item()*"/>

        <div class="ac-modal {$size}{if ($variant) then ' ' || $variant else ''}" role="dialog" aria-modal="true">
            <xsl:if test="exists($title) and $title-id">
                <xsl:attribute name="aria-labelledby" select="$title-id"/>
            </xsl:if>

            <div class="ac-modal-head">
                <xsl:if test="exists($icon)">
                    <span class="ac-modal-icon">
                        <xsl:sequence select="$icon"/>
                    </span>
                </xsl:if>

                <xsl:if test="exists($title)">
                    <div class="ac-modal-titles">
                        <xsl:if test="exists($eyebrow)">
                            <span class="ac-modal-eyebrow">
                                <xsl:sequence select="$eyebrow"/>
                            </span>
                        </xsl:if>

                        <h2 class="ac-modal-title">
                            <xsl:if test="$title-id">
                                <xsl:attribute name="id" select="$title-id"/>
                            </xsl:if>

                            <xsl:sequence select="$title"/>
                        </h2>

                        <xsl:if test="exists($sub)">
                            <span class="ac-modal-sub">
                                <xsl:sequence select="$sub"/>
                            </span>
                        </xsl:if>
                    </div>
                </xsl:if>

                <span class="ac-modal-x">
                    <button type="button" class="ac-iconbtn sz-sm in-neutral ap-ghost" aria-label="{ac:label(key('resources', 'close', ldh:translations()))}"><span class="msi sm">close</span></button>
                </span>
            </div>
            <div class="ac-modal-body{if ($flush) then ' is-flush' else ''}">
                <xsl:sequence select="$body"/>
            </div>

            <xsl:sequence select="$foot"/>
        </div>
    </xsl:template>

    <!-- DATA TABLE -->

    <!-- the design system's fixed-column table scaffold: column widths, visually-hidden caption,
         header row and body as slots -->
    <xsl:template match="node() | @*" mode="ldh:DataTable">
        <xsl:param name="cols" as="xs:string"/>
        <xsl:param name="class" select="'ac-table is-hoverable'" as="xs:string"/>
        <xsl:param name="caption" as="item()*"/>
        <xsl:param name="head" as="item()*"/>
        <xsl:param name="body" as="item()*"/>

        <table class="{$class}">
            <caption class="ac-vh">
                <xsl:sequence select="$caption"/>
            </caption>
            <!-- column widths are a colgroup: the table algorithm negotiates them across every row,
                 which is what the retired grid tracks could not do (a double hyphen cannot appear in
                 an XML comment, so the old custom property is not named here) -->
            <colgroup>
                <xsl:for-each select="tokenize(normalize-space($cols), ' ')">
                    <col style="width: {.};"/>
                </xsl:for-each>
            </colgroup>
            <thead>
                <tr>
                    <xsl:sequence select="$head"/>
                </tr>
            </thead>
            <tbody>
                <xsl:sequence select="$body"/>
            </tbody>
        </table>
    </xsl:template>

    <!-- FORM FOOTER -->

    <!-- the single form footer for the reset / dismiss / save anatomy, in the design's order and sizes.
         $class picks the DS placement wrapper: .ldh-form-bar is the form's own action bar, inline in a
         block (.pl-inline) or riding the end of a dialog body, and .ac-modal-foot is the dialog foot a
         dialog with no form hangs outside its body. NOT .ldh-block-foot - that is the foot of a
         .ldh-block card, and a form is not a card. Bespoke footers (composite button sets) keep their
         own content inside the placement wrapper instead, clustered in the same .fb-end -->
    <xsl:template match="node() | @*" mode="ldh:FormFooter">
        <xsl:param name="class" select="'ldh-form-bar pl-inline'" as="xs:string"/>
        <xsl:param name="button-class" select="'ac-btn in-primary ap-solid sz-sm'" as="xs:string"/>
        <xsl:param name="dismiss" as="xs:string?"/>
        <xsl:param name="save-key" select="'save'" as="xs:string"/>
        <xsl:param name="show-reset" select="true()" as="xs:boolean"/>
        <xsl:param name="show-save" select="true()" as="xs:boolean"/>
        <!-- leading cluster: actions that act on the form as a whole rather than submitting it. The trailing
             .fb-end cluster carries margin-left: auto, so these sit at the opposite end of the bar. Empty for
             every caller that does not pass one, which leaves those footers byte-identical -->
        <xsl:param name="tools" as="node()*"/>

        <div class="{$class}">
            <xsl:if test="exists($tools)">
                <span class="fb-start">
                    <xsl:sequence select="$tools"/>
                </span>
            </xsl:if>

            <span class="{if (starts-with($class, 'ac-modal-foot')) then 'ac-modal-foot-end' else 'fb-end'}">
                <xsl:if test="$show-reset">
                    <button type="reset" class="ac-btn in-neutral ap-ghost sz-sm btn-reset">
                        <span class="msi outline sm" aria-hidden="true">restart_alt</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'reset', ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:if>

                <xsl:if test="$dismiss">
                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm btn-{$dismiss}">
                        <span>
                            <xsl:apply-templates select="key('resources', $dismiss, ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:if>

                <xsl:if test="$show-save">
                    <button type="submit" class="{$button-class} btn-save">
                        <span class="msi outline sm" aria-hidden="true">check</span>
                        <span>
                            <xsl:apply-templates select="key('resources', $save-key, ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:if>
            </span>
        </div>
    </xsl:template>

    <!-- FORM CONTROL TYPE LABEL -->

    <!-- the app skin of the annotation Tag: the quiet neutral chip. The chip markup stays Web-Client's single
         emitter, and the chip carries no strip of its own - the .ldh-annot slot the whole-form mode hover-reveals
         is the value row's, one per row, holding every annotation of the value (imports/values.xsl) -->
    <xsl:template match="node() | @*" mode="ac:AnnotationTag">
        <xsl:param name="class" select="'ac-tag sz-sm em-quiet'" as="xs:string"/>
        <xsl:param name="key" as="xs:string?"/>
        <xsl:param name="title" as="xs:string?"/>
        <xsl:param name="label" as="item()*">
            <xsl:apply-templates select="key('resources', $key, ac:translations())" mode="ac:label"/>
        </xsl:param>

        <xsl:next-match>
            <xsl:with-param name="class" select="$class"/>
            <xsl:with-param name="title" select="$title"/>
            <xsl:with-param name="label" select="$label"/>
        </xsl:next-match>
    </xsl:template>

    <!-- CODE BLOCK -->

    <!-- a code sample is written to be run somewhere else, so every pre the platform renders carries a copy
         control. The pre rides a wrapper instead of hosting the control itself: pre scrolls (overflow-x: auto),
         so a child placed against its corner would scroll away with the code, and preformatted text would take
         the button's own glyph into the copied string. Nothing is wrapped unless it comes through here, which
         is what keeps the control off the pre elements the platform does not own - CodeMirror's inside the
         SPARQL editor pane, and the RDFa editor's own output and view-source panes -->
    <xsl:template name="ldh:CodeBlock">
        <xsl:param name="pre" as="element()"/>

        <div class="ldh-code-block">
            <xsl:sequence select="$pre"/>

            <xsl:apply-templates select="$pre" mode="ldh:CopyCodeButton"/>
        </div>
    </xsl:template>

    <!-- copies the code sample into the clipboard. Context-free markup like ldh:CopyUriButton: the onclick
         handler in client.xsl reads the pre the button was rendered alongside at click time -->
    <xsl:template match="*" mode="ldh:CopyCodeButton">
        <xsl:param name="class" select="'ac-iconbtn sz-xs ap-solid is-reveal btn-copy-code'" as="xs:string"/>

        <button type="button" class="{$class}">
            <xsl:attribute name="title">
                <xsl:apply-templates select="key('resources', 'copy-code', ldh:translations())" mode="ac:label"/>
            </xsl:attribute>

            <span class="msi sm" aria-hidden="true">content_copy</span>
        </button>
    </xsl:template>

    <!-- overrides Web-Client's, which renders the detail in a bare pre. A stack trace is the thing most worth
         pasting into an issue, so it gets the copy control like any other code sample; identical otherwise -->
    <xsl:function name="ac:error-detail" as="element()?">
        <xsl:param name="detail" as="xs:string?"/>

        <xsl:if test="normalize-space($detail)">
            <details class="ac-disclosure">
                <summary>
                    <span class="msi" aria-hidden="true">chevron_right</span>
                    <xsl:apply-templates select="key('resources', 'technical-detail', ac:translations())" mode="ac:label"/>
                </summary>
                <xsl:call-template name="ldh:CodeBlock">
                    <xsl:with-param name="pre" as="element()">
                        <pre>
                            <xsl:value-of select="$detail"/>
                        </pre>
                    </xsl:with-param>
                </xsl:call-template>
            </details>
        </xsl:if>
    </xsl:function>

    <!-- XHTML CONTENT IDENTITY TRANSFORM -->

    <xsl:template match="@* | node()" mode="ldh:XHTMLContent ldh:SafeXHTML">
        <xsl:copy copy-namespaces="no">
            <xsl:apply-templates select="@* | node()" mode="#current"/>
        </xsl:copy>
    </xsl:template>

    <!-- AUTHORED CONTENT IS INERT. An XML literal is markup anyone with write access to its document stored - through
         the editor, whose canonical form strips the active parts, but just as well through a Graph Store write or an
         import that never ran it - or markup an external document holds, rendered through the proxy. Rendered, it is
         inserted into this origin's pages, so the rules below take out what would run there: what a browser executes,
         whatever namespace it is in (an svg:script runs as well as an xhtml:script, and one in no namespace becomes an
         HTML script when the page is served as HTML), and what loads a plugin, retargets the page's URLs or refreshes
         it. Everything else is kept, embedded frames and forms included. Both renderings of an XML literal apply them:
         ldh:XHTMLContent for reading, ldh:SafeXHTML for the editor's live region (formal/xslt) -->
    <xsl:template match="*[local-name() = ('script', 'style', 'object', 'embed', 'applet', 'base', 'link', 'meta', 'frame', 'frameset', 'set', 'animate', 'animateMotion', 'animateTransform', 'handler', 'listener')]" mode="ldh:XHTMLContent ldh:SafeXHTML" priority="3"/>

    <!-- event handlers, and a frame's inline document, which runs with this origin -->
    <xsl:template match="@*[matches(local-name(), '^on', 'i')] | @*[local-name() = 'srcdoc']" mode="ldh:XHTMLContent ldh:SafeXHTML" priority="3"/>

    <!-- a URL whose scheme runs script, or a data: URL other than an image's source, read the way the browser reads it:
         tabs and line breaks anywhere are dropped and leading spaces trimmed, so neither "java&#9;script:" nor
         " javascript:" hides the scheme. The other control characters a browser trims cannot occur in XML -->
    <xsl:template match="@*[local-name() = ('href', 'src', 'action', 'formaction', 'poster', 'background')][ldh:url-scheme(.) = ('javascript', 'vbscript')]" mode="ldh:XHTMLContent ldh:SafeXHTML" priority="3"/>

    <xsl:template match="@*[local-name() = ('href', 'src', 'action', 'formaction', 'poster', 'background')][ldh:url-scheme(.) = 'data'][not(local-name() = 'src' and matches(replace(., '[&#9;&#10;&#13;]', ''), '^ *data:image/', 'i'))]" mode="ldh:XHTMLContent ldh:SafeXHTML" priority="3"/>

    <!-- the scheme of a URL attribute's value as the browser parses it, lower-cased; empty for a relative reference -->
    <xsl:function name="ldh:url-scheme" as="xs:string?">
        <xsl:param name="value" as="xs:string"/>
        <xsl:variable name="url" select="replace(replace($value, '[&#9;&#10;&#13;]', ''), '^ +', '')" as="xs:string"/>

        <xsl:sequence select="substring-before($url, ':')[matches(., '^[A-Za-z][A-Za-z0-9+.\-]*$')] ! lower-case(.)"/>
    </xsl:function>

    <!-- a pre in authored content is a code sample like any other (the documentation's XHTML literals are
         nothing but), so it gets the same copy control -->
    <xsl:template match="xhtml:pre" mode="ldh:XHTMLContent">
        <xsl:call-template name="ldh:CodeBlock">
            <xsl:with-param name="pre" as="element()">
                <xsl:copy copy-namespaces="no">
                    <xsl:apply-templates select="@* | node()" mode="#current"/>
                </xsl:copy>
            </xsl:with-param>
        </xsl:call-template>
    </xsl:template>

    <!-- a heading with an id addresses a section of the document, so it carries a pilcrow linking to its own
         fragment, which is how a section URI gets copied. The fragment is left unresolved like any other, so
         it addresses this rendering in proxy mode too -->
    <xsl:template match="xhtml:h1[@id] | xhtml:h2[@id] | xhtml:h3[@id] | xhtml:h4[@id] | xhtml:h5[@id] | xhtml:h6[@id]" mode="ldh:XHTMLContent">
        <xsl:copy copy-namespaces="no">
            <xsl:apply-templates select="@* | node()" mode="#current"/>

            <xsl:apply-templates select="@id" mode="ldh:HeadingAnchor"/>
        </xsl:copy>
    </xsl:template>

    <xsl:template match="@id" mode="ldh:HeadingAnchor">
        <xsl:variable name="label" as="xs:string">
            <xsl:apply-templates select="key('resources', 'link-to-section', ldh:translations())" mode="ac:label"/>
        </xsl:variable>

        <a href="#{.}" class="ldh-heading-anchor" title="{$label}" aria-label="{$label}">&#182;</a>
    </xsl:template>

    <!-- resolve relative @href URIs against base in proxy mode. A path-absolute reference is relative too:
         it carries no authority, so the browser fills in the one it is displayed on - the proxying dataspace,
         not the document the content came from - and only a fragment stays unresolved, because it addresses
         this rendering rather than the source -->
    <xsl:template match="@href[not(ac:absolute-path(ldh:base-uri(.)) = ac:absolute-path(ldh:request-uri()))][not(starts-with(., '#')) and not(contains(., ':'))]" mode="ldh:XHTMLContent" priority="1">
        <xsl:attribute name="{name()}" select="resolve-uri(., ldh:base-uri(.))"/>
    </xsl:template>

    <!-- resolve relative @src URIs against base in proxy mode, path-absolute ones included: authored content
         references its media as /uploads/{sha1}, which resolves against the proxying origin and 404s there -->
    <xsl:template match="@src[not(ac:absolute-path(ldh:base-uri(.)) = ac:absolute-path(ldh:request-uri()))][not(starts-with(., '#')) and not(contains(., ':'))]" mode="ldh:XHTMLContent" priority="1">
        <xsl:attribute name="{name()}" select="resolve-uri(., ldh:base-uri(.))"/>
    </xsl:template>

</xsl:stylesheet>
