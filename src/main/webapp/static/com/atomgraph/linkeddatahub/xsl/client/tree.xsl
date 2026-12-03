<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY sp     "http://spinrdf.org/sp#">
]>
<xsl:stylesheet version="3.0"
xmlns="http://www.w3.org/1999/xhtml"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:ixsl="http://saxonica.com/ns/interactiveXSLT"
xmlns:xhtml="http://www.w3.org/1999/xhtml"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:ac="&ac;"
xmlns:ldh="&ldh;"
xmlns:rdf="&rdf;"
xmlns:srx="&srx;"
xmlns:sd="&sd;"
xmlns:sp="&sp;"
extension-element-prefixes="ixsl"
exclude-result-prefixes="#all"
>

    <!--
        The interactive half of the resource tree; the emitter it drives lives in the shared tree.xsl.

        Everything here needs the browser - the disclosure handlers and the fetch that appends the
        results - which is exactly why the markup is not here: see tree.xsl for why that division is
        load-bearing rather than cosmetic.
    -->

    <!-- How many children one fetch returns. A tree is a navigation aid, not a listing: a container
         with more children than this shows the first page of them (plus the one being opened to), and
         the alternative is not "all of them" but the response-size failure that unbounded DESCRIBEs
         produced over large containers. Raise it in an app stylesheet if its containers warrant it. -->
    <xsl:param name="ldh:tree-page-size" select="1000" as="xs:integer"/>

    <!-- The children of a node, as a query this module generates rather than one the domain writes.
         A tree is defined by the relation it follows, so that relation is the parameter: properties
         asserted on the child pointing at its parent, and - since RDF lets either end carry the link -
         properties asserted on the parent pointing at its children. The document hierarchy has two of
         the first kind and none of the second; a SKOS tree asserts skos:broader on the child and may
         also carry skos:narrower on the parent, and gets both branches for free.

         The type requirement keeps a tree to resources that describe themselves, which is what the
         stored ldh:SelectChildren asks for; its ORDER BY is deliberately not reproduced, because the
         children are sorted by ac:label() when they are rendered. -->
    <xsl:function name="ldh:tree-children-query" as="xs:string">
        <xsl:param name="uri" as="xs:anyURI"/>
        <xsl:param name="parent-properties" as="xs:anyURI*"/> <!-- asserted on the child: ?child P $this -->
        <xsl:param name="child-properties" as="xs:anyURI*"/> <!-- asserted on the parent: $this P ?child -->

        <xsl:sequence select="ldh:tree-children-query($uri, $parent-properties, $child-properties, ())"/>
    </xsl:function>

    <!-- $path-uri is the document the tree is opening to, if any: the child leading to it is included
         whatever the page holds, so a descent through a container larger than the page still finds its
         next step (ldh:doctree-descend picks it by prefix, and would otherwise stop silently). -->
    <xsl:function name="ldh:tree-children-query" as="xs:string">
        <xsl:param name="uri" as="xs:anyURI"/>
        <xsl:param name="parent-properties" as="xs:anyURI*"/>
        <xsl:param name="child-properties" as="xs:anyURI*"/>
        <xsl:param name="path-uri" as="xs:anyURI?"/>

        <xsl:variable name="branches" as="xs:string*" select="
            (for $property in $parent-properties return '{ ?child &lt;' || $property || '&gt; &lt;' || $uri || '&gt; }'),
            (for $property in $child-properties return '{ &lt;' || $uri || '&gt; &lt;' || $property || '&gt; ?child }')"/>
        <xsl:if test="empty($branches)">
            <xsl:message terminate="yes">ldh:tree-children-query requires at least one parent or child property</xsl:message>
        </xsl:if>

        <xsl:variable name="links" select="string-join($branches, ' UNION ')" as="xs:string"/>
        <!-- the relation the tree follows, echoed back on each child: it is what a domain's
             ldh:TreeNode rule reads to decide whether a node opens (the document tree keys on
             sioc:has_parent, which only a container has). Generic because the relation is the
             parameter - whatever a tree is built on is what its nodes are judged by. -->
        <xsl:variable name="tree-properties" select="distinct-values(($parent-properties, $child-properties))" as="xs:anyURI*"/>

        <!-- the link and the child's own description are in DIFFERENT graphs whenever the link is
             asserted on the parent, because each document is its own graph: a scheme's
             skos:hasTopConcept lives in the scheme's graph while the concept's rdf:type lives in the
             concept's. Scoping both to one GRAPH silently drops every child linked from above -
             measured against a fixture where it returned one top concept of two. -->
        <!-- Written out whole rather than a SELECT for something else to wrap, and handed to the
             endpoint as the string it already is. It used to go through the SPARQL parser twice - parsed
             from a string here, re-serialised in the fetch - and SPARQL.js's round-trip MERGED the two
             sibling GRAPH blocks into one keeping only the last graph variable, putting the type
             requirement back inside the link's graph and silently dropping every child linked from the
             parent side. Nothing needed the parse - this query is generated, not authored or edited. -->
        <!-- A CONSTRUCT of exactly what a node renders - its type for the icon, its labels, and the
             tree relation for the disclosure - not a DESCRIBE of everything the child happens to say.
             A DESCRIBE returns whole documents: measured over a container of 28k children it was
             20.5 MB against 6.6 MB here, and over one of 65k it exceeded the platform's response limit
             outright, so the tree answered 502 on every page under it. The page bound is what makes
             that independent of container size; the children are sorted by ac:label() as they are
             rendered. The page itself is not ordered: ORDER BY sorts every child before the first is
             returned, measured at 56 s over a container of 547k children against 1.2 s without it,
             at the edge of the store's query timeout. Unordered, the endpoint stops at the page
             size, and a store returns the same page for the same query while its data is unchanged. -->
        <xsl:sequence select="
            'CONSTRUCT { ?child a ?Type . ?child ?labelProp ?label . ?child ?treeProp ?treeValue }&#10;' ||
            'WHERE { { SELECT DISTINCT ?child WHERE { GRAPH ?linkGraph { ' || $links || ' } } LIMIT ' || $ldh:tree-page-size || ' }' ||
            (if (exists($path-uri)) then ' UNION { GRAPH ?pathGraph { ' || $links || ' } FILTER (strstarts(&quot;' || $path-uri || '&quot;, str(?child))) }' else '') ||
            '&#10;GRAPH ?childGraph { ?child a ?Type' ||
            ' OPTIONAL { ?child ?labelProp ?label FILTER (?labelProp IN (' || string-join(for $property in $ldh:label-properties return '&lt;' || $property || '&gt;', ', ') || ')) }' ||
            (if (exists($tree-properties)) then ' OPTIONAL { ?child ?treeProp ?treeValue FILTER (?treeProp IN (' || string-join(for $property in $tree-properties return '&lt;' || $property || '&gt;', ', ') || ')) }' else '') ||
            ' } }'"/>
    </xsl:function>

    <!-- EVENT HANDLERS -->

    <!-- expands a node: flips the disclosure, appends a placeholder list, and hands off to the domain
         to load the children into it. A list that is already present re-shows through the toggle's
         aria-expanded state alone (ldh.css), so children are fetched exactly once. -->
    <xsl:template match="button[contains-token(@class, 'btn-expand-tree')]" mode="ixsl:onclick">
        <xsl:variable name="href" select="following-sibling::a/@href" as="xs:anyURI"/>
        <xsl:variable name="container" select="../.." as="element()"/> <!-- the row's parent <li> -->

        <!-- the flip is deliberately OUTSIDE the guard below: a node whose children are already in the
             DOM re-shows through aria-expanded alone, so clicking it must still flip -->
        <xsl:call-template name="ldh:TreeNodeDisclose">
            <xsl:with-param name="li" select="$container"/>
        </xsl:call-template>

        <xsl:if test="not($container/ul)">
            <xsl:call-template name="ldh:TreeChildrenPlaceholder">
                <xsl:with-param name="li" select="$container"/>
            </xsl:call-template>

            <!-- dispatched on the button, so a domain selects its loader by matching the tree it sits in.
                 The loader is given the RESOURCE, not the row's href: a domain may have decorated the href
                 with display parameters, which would otherwise arrive as the subject of its children query -->
            <xsl:apply-templates select="." mode="ldh:TreeChildrenLoad">
                <xsl:with-param name="container" select="$container/ul"/>
                <xsl:with-param name="uri" select="ldh:tree-node-uri($href)"/>
            </xsl:apply-templates>
        </xsl:if>
    </xsl:template>

    <!-- collapses a node; the children stay in the DOM and are never refetched -->
    <xsl:template match="button[contains-token(@class, 'btn-expanded-tree')]" mode="ixsl:onclick">
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'btn-expand-tree', true())"/>
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'btn-expanded-tree', false())"/>
        <ixsl:set-attribute name="aria-expanded" select="'false'"/>
        <xsl:for-each select="span[contains-token(@class, 'msi')]">
            <ixsl:set-property name="textContent" select="'chevron_right'" object="."/>
        </xsl:for-each>
    </xsl:template>

    <!-- LOADING -->

    <!-- Opening a node is two things, and both are shared: ldh:doctree-descend opens the path down to
         the document being viewed ahead of the reader, and a pre-expanded level has to be
         indistinguishable from a clicked one. Splitting them is what the click handler needs - it
         flips unconditionally, because a node whose children are already loaded re-shows off
         aria-expanded, and only appends a placeholder when there is nothing to re-show. -->
    <xsl:template name="ldh:TreeNodeDisclose">
        <xsl:param name="li" as="element()"/>

        <xsl:for-each select="$li/div/button">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'btn-expand-tree', false())"/>
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'btn-expanded-tree', true())"/>
            <ixsl:set-attribute name="aria-expanded" select="'true'"/>
            <xsl:for-each select="span[contains-token(@class, 'msi')]">
                <ixsl:set-property name="textContent" select="'expand_more'" object="."/>
            </xsl:for-each>
        </xsl:for-each>
    </xsl:template>

    <!-- the list the children are rendered into, carrying the loading row until they land -->
    <xsl:template name="ldh:TreeChildrenPlaceholder">
        <xsl:param name="li" as="element()"/>
        <xsl:variable name="depth" select="count($li/ancestor::li) + 1" as="xs:integer"/> <!-- children sit one level below this row -->

        <xsl:for-each select="$li">
            <xsl:result-document href="?." method="ixsl:append-content">
                <ul>
                    <!-- replaced by the list items when the children response lands -->
                    <li class="tree-loading" style="--depth: {$depth}">
                        <span class="msi sm" aria-hidden="true">progress_activity</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'loading', ldh:translations())" mode="ac:label"/>
                        </span>
                    </li>
                </ul>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:template>

    <!-- Fetches a node's children and renders them into the placeholder list. The SELECT is the
         caller's - this wraps it in a DESCRIBE, runs it, and applies ldh:TreeNode to whatever comes
         back - so the relation the tree follows lives entirely in the domain's query. -->
    <xsl:template name="ldh:TreeChildrenFetch">
        <xsl:param name="container" as="element()"/> <!-- the <ul> the children are rendered into -->
        <xsl:param name="uri" as="xs:anyURI"/>
        <xsl:param name="query" as="xs:string"/> <!-- a DESCRIBE of the children, sent as given -->
        <xsl:param name="endpoint" select="sd:endpoint()" as="xs:anyURI"/>
        <!-- what to do once the children are in the DOM. ldh:doctree-descend passes its next step here
             rather than repeating this fetch, which is how it used to continue: its copy had no busy
             cursor, no loading row and no failure handler, so a failure mid-descent was silent. -->
        <xsl:param name="then" select="()" as="(function(map(*)) as item()*)?"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="results-uri" select="ac:build-uri($endpoint, map{ 'query': $query })" as="xs:anyURI"/>
        <xsl:variable name="request-uri" select="ldh:href($results-uri, map{})" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
        <xsl:variable name="context" as="map(*)" select="
          map{
            'request': $request,
            'container': $container,
            'uri': $uri
          }"/>
        <ixsl:promise select="ixsl:http-request($context('request')) =>
            ixsl:then(ldh:rethread-response($context, ?)) =>
            ixsl:then(ldh:handle-response#1) =>
            ixsl:then(ldh:tree-children-response#1) =>
            ixsl:then(ldh:tree-children-continue($then, ?)) =>
            ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'tree-children-not-loaded', ?)"/>
    </xsl:template>

    <!-- CALLBACKS -->

    <!-- replaces the placeholder list's content with the children, sorted by label -->
    <!-- applies ldh:TreeChildrenFetch's continuation if it was given one, so the chain is written once
         whether or not a caller carries on from it -->
    <xsl:function name="ldh:tree-children-continue" as="item()*" ixsl:updating="yes">
        <xsl:param name="then" as="(function(map(*)) as item()*)?"/>
        <xsl:param name="context" as="map(*)"/>

        <xsl:choose>
            <xsl:when test="exists($then)">
                <xsl:sequence select="$then($context)"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="$context"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <xsl:function name="ldh:tree-children-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/> <!-- <ul> element -->
        <xsl:variable name="uri" select="$context('uri')" as="xs:anyURI"/>

        <xsl:message>ldh:tree-children-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="resources" select="rdf:RDF/*[@rdf:about]" as="element()*"/>
                        <!-- replaces the list's content, so the lazy-loading row goes with it -->
                        <xsl:for-each select="$container">
                            <xsl:variable name="depth" select="count(ancestor::li)" as="xs:integer"/>
                            <xsl:result-document href="?." method="ixsl:replace-content">
                                <xsl:apply-templates select="$resources" mode="ldh:TreeNode">
                                    <xsl:sort select="ac:label(.)"/>
                                    <!-- tunnelled: a domain narrows ldh:TreeNode by matching and delegating with
                                         xsl:next-match, which forwards only the parameters it names, so a plain
                                         parameter here arrives as its default 0 and the whole tree renders flat -->
                                    <xsl:with-param name="depth" select="$depth" tunnel="yes"/>
                                </xsl:apply-templates>
                            </xsl:result-document>
                        </xsl:for-each>

                        <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <!-- the loading row would otherwise spin for the rest of the session: a tree in the content replaces it with
                         the failure, the drawer's tree goes (client/navigation.xsl) -->
                    <xsl:sequence select="ldh:render-failure($container, 'tree-children-not-loaded', ldh:http-error-key(.), ldh:response-detail(.))"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

</xsl:stylesheet>
