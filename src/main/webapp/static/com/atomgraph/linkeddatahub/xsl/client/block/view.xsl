<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY rdfs   "http://www.w3.org/2000/01/rdf-schema#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY acl    "http://www.w3.org/ns/auth/acl#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY sp     "http://spinrdf.org/sp#">
    <!ENTITY spin   "http://spinrdf.org/spin#">
    <!ENTITY foaf   "http://xmlns.com/foaf/0.1/">
    <!ENTITY sioc   "http://rdfs.org/sioc/ns#">
    <!ENTITY dct    "http://purl.org/dc/terms/">
    <!ENTITY dh     "https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#">
]>
<xsl:stylesheet version="3.0"
xmlns="http://www.w3.org/1999/xhtml"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:ixsl="http://saxonica.com/ns/interactiveXSLT"
xmlns:prop="http://saxonica.com/ns/html-property"
xmlns:xhtml="http://www.w3.org/1999/xhtml"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:array="http://www.w3.org/2005/xpath-functions/array"
xmlns:ac="&ac;"
xmlns:ldh="&ldh;"
xmlns:lds="&lds;"
xmlns:rdf="&rdf;"
xmlns:rdfs="&rdfs;"
xmlns:srx="&srx;"
xmlns:acl="&acl;"
xmlns:sd="&sd;"
xmlns:sp="&sp;"
xmlns:spin="&spin;"
xmlns:foaf="&foaf;"
xmlns:sioc="&sioc;"
xmlns:dct="&dct;"
extension-element-prefixes="ixsl"
exclude-result-prefixes="#all"
>

    
    <xsl:param name="ldh:class-modes" as="map(xs:string, xs:anyURI)">
        <xsl:map>
            <xsl:map-entry key="'read-mode'" select="xs:anyURI('&ac;ReadMode')"/>
            <xsl:map-entry key="'list-mode'" select="xs:anyURI('&ac;ListMode')"/>
            <xsl:map-entry key="'table-mode'" select="xs:anyURI('&ac;TableMode')"/>
            <xsl:map-entry key="'grid-mode'" select="xs:anyURI('&ac;GridMode')"/>
            <xsl:map-entry key="'chart-mode'" select="xs:anyURI('&ac;ChartMode')"/>
            <xsl:map-entry key="'map-mode'" select="xs:anyURI('&ac;MapMode')"/>
            <xsl:map-entry key="'graph-mode'" select="xs:anyURI('&ac;GraphMode')"/>
        </xsl:map>
    </xsl:param>
        
    <!-- TEMPLATES -->

    <!-- render view -->

    <xsl:template match="*[@typeof = '&ldh;View'][descendant::*[@property = '&spin;query'][@resource]]" mode="ldh:RowHook" as="function(item()?) as map(*)">
        <xsl:param name="block" select="ancestor-or-self::div[contains-token(@class, 'block')][1]" as="element()"/>
        <!-- the hosting document's URL, derived page-level: ldh:base-uri() would resolve an embed's data-base-uri stamp, which names the content's source document (the edit target), while $this anchors the query to the document the view is embedded in -->
        <xsl:param name="this" select="if (ac:uri()) then ac:document-uri(ac:uri()) else ac:absolute-path(ldh:request-uri())" as="xs:anyURI"/>
        <xsl:param name="parent-about" select="$block/ancestor::*[@about][1]/@about" as="xs:anyURI"/> <!-- outer @about context -->
        <xsl:param name="container" select="." as="element()"/>
        <xsl:param name="mode" select="descendant::*[@property = '&ac;mode']/@resource" as="xs:anyURI?"/>
        <xsl:param name="refresh-content" as="xs:boolean?"/>
        <xsl:param name="query-uri" select="descendant::*[@property = '&spin;query']/@resource" as="xs:anyURI"/>
        <!-- footer emitted below the results by ldh:RenderViewResults, the same slot ldh:Chart offers charts.
             Empty for a saved view block; the query block fills it with its Create button -->
        <xsl:param name="form-actions" as="element()?"/>

        <!-- ldh:showWhenEmpty false: the view stays out of the flow until its results say it has anything to
             show. Its card is already in the DOM - client/block.xsl appended it and builds these factories in
             the same turn, so nothing has painted yet - and it is shown again by ldh:RenderViewResults when the
             first page comes back non-empty, or by ldh:show-view-block when the load fails instead of returning
             results. Keyed on the data-* stamp, which only an injected view carries: a block authored into a
             document declares the same property in its own RDFa, and hiding those would leave them defined in
             the content flow but never rendered -->
        <xsl:if test="$block/@data-show-when-empty = ('false', '0')">
            <ixsl:set-style name="display" select="'none'" object="$block"/>
        </xsl:if>

        <!-- create cache entry for the block -->
        <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block/@about || '`'))">
            <ixsl:set-property name="{'`' || $block/@about || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
        </xsl:if>

        <!-- Initialize progress counters -->
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block/@about || '`')"/>
        
        <xsl:sequence select="ldh:update-progress-counter($cache, map{'container': $container}, 'init', 3)"/>

        <xsl:variable name="request-uri" select="ldh:href(ac:document-uri($query-uri), map{})" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
        <!-- $about in the query gets set to the @about of the *parent* block  -->
        <xsl:variable name="context" as="map(*)" select="
          map{
            'request': $request,
            'this': $this,
            'about': $parent-about,
            'block': $block,
            'container': $container,
            'mode': $mode,
            'refresh-content': $refresh-content,
            'query-uri': $query-uri,
            'form-actions': $form-actions,
            'cache': ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block/@about || '`')
          }"/>

        <xsl:sequence select="
            ldh:load-block#3(
                $context,
                ldh:view-self-thunk#1,
                ?
            )
        "/>
    </xsl:template>
    
    <!-- flatten a Traqula predicate node to its candidate URIs: an IRI returns itself; an alternative path ('|') recurses through its items; sequence/inverse/variable predicates return empty -->
    <xsl:function name="ldh:alt-path-uris" as="xs:anyURI*">
        <xsl:param name="node" as="element()"/>
        <xsl:choose>
            <xsl:when test="$node[json:string[@key = 'type'] = 'term'][json:string[@key = 'subType'] = 'namedNode']">
                <xsl:sequence select="xs:anyURI($node/json:string[@key = 'value'])"/>
            </xsl:when>
            <xsl:when test="$node[json:string[@key = 'type'] = 'path'][json:string[@key = 'subType'] = '|']">
                <xsl:sequence select="for $item in $node/json:array[@key = 'items']/* return ldh:alt-path-uris($item)"/>
            </xsl:when>
        </xsl:choose>
    </xsl:function>

    <xsl:function name="ldh:view-self-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:view-self-thunk</xsl:message>

        <xsl:sequence select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-query-thunk#1) =>
                ixsl:then(ldh:view-results-thunk#1)
        "/>
    </xsl:function>
    
    <xsl:function name="ldh:view-query-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:view-query-thunk</xsl:message>

        <!-- the query's document is often the view's own: an ontology view and its query both live in the namespace
             ontology, which the view fan-out has just put into the document pool. A query in a content document is not
             pooled, so it is still requested - and seen as edited - every time -->
        <xsl:sequence select="
            ldh:http-request-from-pool($context('request')) =>
                ixsl:then(ldh:rethread-response($context, ?)) =>
                ixsl:then(ldh:handle-response#1) =>
                ixsl:then(ldh:load-query-service#1) =>
                ixsl:then(ldh:view-query-response#1)
        "/>
    </xsl:function>
    
    <xsl:function name="ldh:view-results-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:view-results-thunk</xsl:message>

        <xsl:sequence select="
            ixsl:http-request($context('request')) =>
                ixsl:then(ldh:rethread-response($context, ?, 'view-results-response')) =>
                ixsl:then(ldh:handle-response(?, 'view-results-response')) =>
                ixsl:then(ldh:view-results-error-handler#1) =>
                ixsl:then(ldh:fire-load-set-parallel(?, [
                  [ ldh:load-object-metadata(?, 'view-results-response'),   'metadata-request',          'metadata-response',          ldh:set-object-metadata#1 ],
                  [ ldh:load-object-metadata(?, 'view-results-response'),   'ns-metadata-request',       'ns-metadata-response',       ldh:set-object-metadata-ns#1 ],
                  [ ldh:load-property-metadata(?, 'view-results-response'), 'property-metadata-request', 'property-metadata-response', ldh:set-property-metadata#1 ]
                ])) =>
                ixsl:then(ldh:merge-object-metadata#1) =>
                ixsl:then(ldh:render-view#1)
        "/>
    </xsl:function>

    <!-- view-results-specific HTTP error UI: renders an alert into $container, hides the block progress bar, raises ldh:HTTPError; the generic ldh:load-object-metadata in client/block.xsl has no error UI of its own -->
    <xsl:function name="ldh:view-results-error-handler" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('view-results-response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="endpoint" select="$context('endpoint')" as="xs:anyURI"/>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:sequence select="$context"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:sequence select="ldh:show-view-block($container)"/>

                    <xsl:sequence select="ldh:render-block-error($container, 'block-query-failed', ldh:http-error-key($response), $endpoint, $response)"/>

                    <!-- the nearest block that is LOADING, not just the nearest block: a view embedded in an Object block
                         never carries the state itself, its host does, and the host's ldh:load-block ends it only when the
                         chain resolves - which a failure does not. Left on, .is-loading > .ldh-block-body is display:none
                         and the alert just rendered stays hidden (seen for a 500 as for a 429 past its last retry) -->
                    <xsl:sequence select="ldh:end-block-loading(map{ 'container': ($container/ancestor-or-self::div[contains-token(@class, 'block')][contains-token(@class, 'is-loading')][1], $container)[1] }, ())[current-date() lt xs:date('2000-01-01')]"/>

                    <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>

                    <xsl:sequence select="
                      error(
                        QName('&ldh;', 'ldh:HTTPError'),
                        concat('HTTP ', ?status, ' returned: ', ?message),
                        $response
                      )
                    "/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <!-- A view declaring ldh:showWhenEmpty false is injected hidden (ldh:ontology-view-insert, client/block.xsl)
         and shown by ldh:RenderViewResults once its first page comes back non-empty. A view that fails never
         reaches that point, so every failure path in this module shows it first: a failure body rendered into a
         hidden card is a block that reports nothing at all. Keyed on the stamp that hid it, so a view that was
         never hidden - a stored block, or one that shows when empty - is left as it is. -->
    <xsl:function name="ldh:show-view-block" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="container" as="element()*"/>

        <xsl:for-each select="$container/ancestor-or-self::div[contains-token(@class, 'block')][@data-show-when-empty][1]">
            <ixsl:set-style name="display" select="''" object="."/>
        </xsl:for-each>
    </xsl:function>

    <!-- provide a property label which otherwise would default to local-name() client-side (since $property-metadata is not loaded) -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;View']/rdfs:label | *[rdf:type/@rdf:resource = '&ldh;View']/ac:mode" mode="ac:FormControl">
        <xsl:next-match>
            <xsl:with-param name="label" select="ac:property-label(.)"/>
        </xsl:next-match>
    </xsl:template>
    
    <!-- result count -->
    
    <xsl:template match="srx:binding[@name][srx:literal]" mode="ldh:ViewResultCount" priority="1">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" as="xs:string?"/>
        <xsl:param name="count-var-name" as="xs:string" tunnel="yes"/>

        <xsl:choose>
            <xsl:when test="@name = $count-var-name">
                <xsl:apply-templates select="key('resources', 'total-results', ldh:translations())" mode="ac:label"/>
                <xsl:text> </xsl:text>
                <b>
                    <xsl:value-of select="srx:literal"/>
                </b>
            </xsl:when>
            <xsl:otherwise>
                <xsl:next-match/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <xsl:template match="srx:*" mode="ldh:ViewResultCount">
        <xsl:apply-templates mode="#current"/>
    </xsl:template>
    
    <!-- facets -->
    
    <xsl:template match="srx:result" mode="ldh:FacetValueItem">
        <xsl:param name="object-var-name" as="xs:string"/>
        <xsl:param name="count-var-name" as="xs:string"/>
        <xsl:param name="label-sample-var-name" as="xs:string?"/>
        <xsl:param name="label" as="xs:string?"/>
        
        <!-- the selection is the button's own 'is-on' state, so the value's type/datatype/language ride
             data attributes rather than the hidden inputs a checkbox needed. A literal's term identity is
             all three: the FILTER this option feeds compares RDF terms, and "x" does not equal "x"@lt -->
        <button type="button" class="opt" role="menuitemcheckbox" aria-checked="false" title="{srx:binding[@name = $object-var-name]/srx:*}" data-value="{srx:binding[@name = $object-var-name]/srx:*}" data-type="{srx:binding[@name = $object-var-name]/srx:*/local-name()}" data-count="{srx:binding[@name = $count-var-name]/srx:literal}">
            <xsl:if test="srx:binding[@name = $object-var-name]/srx:literal/@datatype">
                <xsl:attribute name="data-datatype" select="srx:binding[@name = $object-var-name]/srx:literal/@datatype"/>
            </xsl:if>
            <xsl:if test="srx:binding[@name = $object-var-name]/srx:literal/@xml:lang">
                <xsl:attribute name="data-lang" select="srx:binding[@name = $object-var-name]/srx:literal/@xml:lang"/>
            </xsl:if>

            <span class="check">
                <span class="msi sm" aria-hidden="true">check</span>
            </span>
            <span class="nm">
                <xsl:choose>
                    <!-- label explicitly supplied -->
                    <xsl:when test="$label">
                        <xsl:value-of select="$label"/>
                    </xsl:when>
                    <!-- there is a separate ?label value - show it -->
                    <xsl:when test="srx:binding[@name = $label-sample-var-name]/srx:literal">
                        <xsl:value-of select="srx:binding[@name = $label-sample-var-name]/srx:literal"/>
                    </xsl:when>
                    <!-- show the raw value -->
                    <xsl:otherwise>
                        <xsl:value-of select="srx:binding[@name = $object-var-name]/srx:*"/>
                    </xsl:otherwise>
                </xsl:choose>
            </span>
            <span class="cnt">
                <xsl:value-of select="srx:binding[@name = $count-var-name]/srx:literal"/>
            </span>
        </button>
    </xsl:template>
    
    <!-- facet predicate block: a toolbar dropdown — the pill button opens a popover of value checkboxes -->
    <xsl:template match="rdf:Description[@rdf:about]" mode="ldh:FilterIn">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'facet'" as="xs:string?"/>
        <xsl:param name="subject-var-name" as="xs:string"/>
        <xsl:param name="object-var-name" as="xs:string"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <xsl:apply-templates select="." mode="ldh:FacetPill">
                <xsl:with-param name="subject-var-name" select="$subject-var-name"/>
                <xsl:with-param name="object-var-name" select="$object-var-name"/>
            </xsl:apply-templates>

            <!-- the value popover is appended here on first open -->
        </div>
    </xsl:template>

    <!-- a predicate whose values are strings is faceted by the text they contain: a list of every distinct string
         would be as long as the result set -->
    <xsl:template match="rdf:Description[@rdf:about][rdfs:range/@rdf:resource = ('&xsd;string', '&rdf;langString', '&rdfs;Literal')]" mode="ldh:FilterIn" priority="1">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'facet'" as="xs:string?"/>
        <xsl:param name="subject-var-name" as="xs:string"/>
        <xsl:param name="object-var-name" as="xs:string"/>

        <xsl:apply-templates select="." mode="ldh:FilterContains">
            <xsl:with-param name="id" select="$id"/>
            <xsl:with-param name="class" select="$class"/>
            <xsl:with-param name="subject-var-name" select="$subject-var-name"/>
            <xsl:with-param name="object-var-name" select="$object-var-name"/>
        </xsl:apply-templates>
    </xsl:template>

    <!-- text facet block: the same toolbar dropdown, its popover a text input instead of value checkboxes. There are no
         values to load, so the popover ships with the pill, and the pill's click only opens and closes it -->
    <xsl:template match="rdf:Description[@rdf:about]" mode="ldh:FilterContains">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'facet'" as="xs:string?"/>
        <xsl:param name="subject-var-name" as="xs:string"/>
        <xsl:param name="object-var-name" as="xs:string"/>
        <xsl:variable name="label" select="ac:label(key('resources', 'facet-contains', ldh:translations()))" as="xs:string"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <xsl:apply-templates select="." mode="ldh:FacetPill">
                <xsl:with-param name="subject-var-name" select="$subject-var-name"/>
                <xsl:with-param name="object-var-name" select="$object-var-name"/>
            </xsl:apply-templates>

            <div class="facet-pop" role="dialog">
                <xsl:attribute name="aria-label">
                    <xsl:apply-templates select="." mode="ac:label"/>
                </xsl:attribute>

                <div class="head">
                    <span class="pname">
                        <xsl:value-of select="ac:label(.)"/>
                    </span>
                    <button type="button" class="clear">
                        <xsl:apply-templates select="key('resources', 'clear-facet', ldh:translations())" mode="ac:label"/>
                    </button>
                </div>
                <div class="ldh-field-input">
                    <span class="msi sm" aria-hidden="true">search</span>
                    <!-- the filter is applied on change (Enter, or leaving the field); @value is kept equal to what was
                         applied, which is how the facet's state reads back, as a value list's does off its options -->
                    <input type="search" name="contains" placeholder="{$label}" aria-label="{$label}" autocomplete="off"/>
                </div>
            </div>
        </div>
    </xsl:template>

    <!-- a facet's pill: the predicate, the summary of the facet's state ('Any' until it filters anything), and the
         variables the facet filters on -->
    <xsl:template match="rdf:Description[@rdf:about]" mode="ldh:FacetPill">
        <xsl:param name="subject-var-name" as="xs:string"/>
        <xsl:param name="object-var-name" as="xs:string"/>

        <button type="button" class="facet-pill" title="{@rdf:about}" aria-haspopup="true" aria-expanded="false">
            <span class="pred">
                <xsl:value-of>
                    <xsl:apply-templates select="." mode="ac:label"/>
                </xsl:value-of>
            </span>
            <span class="val">
                <xsl:apply-templates select="key('resources', 'facet-any', ldh:translations())" mode="ac:label"/>
            </span>

            <span class="msi sm caret" aria-hidden="true">expand_more</span>
            <input type="hidden" name="subject" value="{$subject-var-name}"/>
            <input type="hidden" name="predicate" value="{@rdf:about}"/>
            <input type="hidden" name="object" value="{$object-var-name}"/>
        </button>
    </xsl:template>
    
    <!-- the text a text facet matches, as last applied; none when it matches nothing -->
    <xsl:function name="ldh:facet-text" as="xs:string?">
        <xsl:param name="facet" as="element()"/>

        <xsl:sequence select="string(($facet/div[contains-token(@class, 'facet-pop')]//input[@name = 'contains']/@value)[1])[. ne '']"/>
    </xsl:function>

    <!-- whether a facet filters the view: a value picked, or text to match -->
    <xsl:function name="ldh:facet-filters" as="xs:boolean">
        <xsl:param name="facet" as="element()"/>

        <xsl:sequence select="exists($facet//button[contains-token(@class, 'opt')][contains-token(@class, 'is-on')]) or exists(ldh:facet-text($facet))"/>
    </xsl:function>

    <!-- result counts -->
    
    <xsl:template name="ldh:ResultCount">
        <xsl:context-item as="element()" use="required"/>
        <xsl:param name="container-id" as="xs:string?"/>
        <xsl:param name="count-var-name" select="'count'" as="xs:string"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="focus-var-name" as="xs:string"/>
        <xsl:param name="cache" as="item()"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <!-- unset ORDER BY/LIMIT/OFFSET - we want to COUNT all of the container's children; ordering is irrelevant -->
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-order-by"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:apply-templates select="$select-xml" mode="ldh:result-count">
                    <xsl:with-param name="count-var-name" select="$count-var-name" tunnel="yes"/>
                    <xsl:with-param name="expression-var-name" select="$focus-var-name" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="xml-to-json($select-xml)" as="xs:string"/>
        <xsl:variable name="select-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $select-json-string ])"/>
        <xsl:variable name="query-string" select="ixsl:call($ldh:sparql-generator, 'generate', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="request-uri" select="ldh:href($endpoint, map{})" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'POST', 'href': $request-uri, 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/sparql-results+xml' } }" as="map(*)"/>
        <xsl:variable name="context" as="map(*)" select="
          map {
            'request': $request,
            'container': .,
            'container-id': $container-id,
            'count-var-name': $count-var-name,
            'cache': $cache
          }"/>

        <ixsl:promise select="ixsl:http-request($context('request')) =>
            ixsl:then(ldh:rethread-response($context, ?)) =>
            ixsl:then(ldh:handle-response#1) =>
            ixsl:then(ldh:result-count-response#1)"
            on-failure="ldh:promise-failure(., 'block-count-failed', ?)"/>
    </xsl:template>
    
    <!-- container determination -->

    <!-- Asks which container a new solution of this projection would be stored in, so the Create button
         knows where to PUT. Modelled on ldh:ResultCount above, and for the same reason: the rendered rows
         are one page, so the question has to be put to the whole result set rather than to a sample -
         otherwise the destination could depend on which page the reader happened to be looking at.
         LIMIT/OFFSET/ORDER BY come off first for exactly that reason; ordering is irrelevant to a set. -->
    <xsl:template name="ldh:ViewContainer">
        <xsl:param name="create-slot" as="element()?"/> <!-- also where a failed query reports, if the view has a class to create at all -->
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="acl-modes" as="xs:anyURI*"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="focus-var-name" as="xs:string"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-order-by"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:apply-templates select="$select-xml" mode="ldh:container-select">
                    <xsl:with-param name="focus-var-name" select="$focus-var-name" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="xml-to-json($select-xml)" as="xs:string"/>
        <xsl:variable name="select-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $select-json-string ])"/>
        <xsl:variable name="query-string" select="ixsl:call($ldh:sparql-generator, 'generate', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="request-uri" select="ldh:href($endpoint, map{})" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'POST', 'href': $request-uri, 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/sparql-results+xml' } }" as="map(*)"/>
        <xsl:variable name="context" as="map(*)" select="
          map {
            'request': $request,
            'create-slot': $create-slot,
            'acl-modes': $acl-modes
          }"/>

        <ixsl:promise select="ixsl:http-request($context('request')) =>
            ixsl:then(ldh:rethread-response($context, ?)) =>
            ixsl:then(ldh:handle-response#1) =>
            ixsl:then(ldh:view-container-response#1) =>
            ixsl:then(ldh:view-container-acl-thunk#1)"
            on-failure="ldh:promise-failure($create-slot[ancestor::div[contains-token(@class, 'block')][1]/@data-for-class], 'create-unavailable', ?)"/>
    </xsl:template>

    <!-- Exactly one row means the destination is determined, and the modal opens with it filled in. None means the
         projection is empty - there is nothing to generalise from, which is the bootstrap case - and two mean the
         solutions span containers, so nothing here can say where a new one belongs. Neither non-answer is guessed
         at: a majority would let placement be decided by counting, and the host's own container would key it on
         where the view happens to be rendered rather than on what is being created. The button is offered all the
         same, and the modal's container field, empty, is the reader's to fill. -->
    <xsl:function name="ldh:view-container-response" as="map(*)" ixsl:updating="no">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>

        <xsl:choose>
            <xsl:when test="$response?status = 200 and $response?media-type = 'application/sparql-results+xml'">
                <xsl:variable name="containers" select="$response?body//srx:result/srx:binding/srx:uri/xs:anyURI(.)" as="xs:anyURI*"/>

                <xsl:choose>
                    <xsl:when test="count($containers) = 1">
                        <xsl:sequence select="map:merge(($context, map{ 'create-container': $containers }))"/>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:sequence select="$context"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>
            <!-- a query that failed is not a non-answer: left empty, the slot would read as there being nowhere to create -->
            <xsl:otherwise>
                <xsl:sequence select="ldh:response-error($response)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- A determined container still has to be writable, and only the server knows. HEAD it for the acl:mode
         Link headers, reusing the parse ldh:ontology-view-render-thunk already uses for the same purpose. The
         probe follows the determination rather than preceding it, because until the query answers there is no
         container to probe - so the button appears a moment after the header, which is the honest order: one
         that appeared and then failed its PUT would be worse. -->
    <xsl:function name="ldh:view-container-acl-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:choose>
            <xsl:when test="map:contains($context, 'create-container')">
                <xsl:variable name="container-request" select="map{ 'method': 'HEAD', 'href': ldh:href($context('create-container'), map{}), 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                <xsl:variable name="container-context" select="map:merge(($context, map{ 'container-request': $container-request }))" as="map(*)"/>

                <xsl:sequence select="
                    ixsl:resolve($container-context) =>
                        ixsl:then(ldh:http-request-threaded(?, 'container-request', 'container-response')) =>
                        ixsl:then(ldh:handle-response(?, 'container-response')) =>
                        ixsl:then(ldh:set-container-acl-modes#1) =>
                        ixsl:then(ldh:view-create-insert#1)
                    "/>
            </xsl:when>
            <!-- no container to probe: the one the reader picks answers for itself, with a 403 on the PUT at worst -->
            <xsl:otherwise>
                <xsl:sequence select="ldh:view-create-insert($context)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Fills the card header's create slot. The class to construct is read off the view card, where it was stamped from
         the view's query (ldh:view-query-response) or its results (ldh:RenderViewResults); a view without one gets no
         button. A forward view additionally PATCHes the linking triple into the
         current document, so it needs acl:Write here as well as on the container - an inverse one ships that
         triple inside the PUT and does not. -->
    <xsl:function name="ldh:view-create-insert" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="acl-modes" select="$context('container-acl-modes')" as="xs:anyURI*"/>
        <!-- the container's access is one test, the current document's the other: a forward view PATCHes the
             linking triple into this document, so it needs acl:Write here too -->
        <xsl:variable name="document-acl-modes" select="$context('acl-modes')" as="xs:anyURI*"/>

        <xsl:if test="not(map:contains($context, 'create-container')) or $acl-modes = '&acl;Write'">
            <xsl:for-each select="$context('create-slot')">
                <xsl:variable name="view-block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()?"/>
                <xsl:variable name="create-for-class" select="$view-block/@data-for-class" as="xs:string?"/>

                <xsl:if test="exists($create-for-class) and (exists($view-block/@data-inverse) or $document-acl-modes = '&acl;Write')">
                    <xsl:result-document href="?." method="ixsl:replace-content">
                        <button type="button" class="ac-btn in-primary ap-solid sz-sm add-instance" data-for-class="{$create-for-class}" title="{ac:label(key('resources', 'create-instance-title', ldh:translations()))}">
                            <!-- the container the rows determined, when they did; the modal prefills its container field from it -->
                            <xsl:if test="map:contains($context, 'create-container')">
                                <xsl:attribute name="data-container" select="$context('create-container')"/>
                            </xsl:if>
                            <xsl:value-of>
                                <xsl:apply-templates select="key('resources', 'create', ldh:translations())" mode="ac:label"/>
                            </xsl:value-of>
                        </button>
                    </xsl:result-document>
                </xsl:if>
            </xsl:for-each>
        </xsl:if>
    </xsl:function>

    <!-- pager -->

    <!-- fills the persistent pager host emitted beside .container-results by ldh:RenderViewResults. The host
         outlives every re-render - the control the reader just clicked must not vanish from under the cursor,
         and a pager that is removed and re-added moves the page under them - so only its contents are
         replaced. An unpaged result set empties it and .ldh-pager:empty collapses the strip -->
    <xsl:template name="ldh:RenderPager">
        <xsl:param name="container-id" as="xs:string"/>
        <xsl:param name="result-count" as="xs:integer?"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="total-count" as="xs:integer?"/>
        <!-- the row-shaped modes are the ones that page: the map unsets LIMIT/OFFSET to plot every member,
             and the chart and graph draw a whole result set rather than a page of rows -->
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:variable name="offset" select="(ldh:query-offset($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="limit" select="(ldh:query-limit($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="show" select="$active-mode = ('&ac;ListMode', '&ac;TableMode', '&ac;GridMode') and $limit gt 0 and (($offset - $limit) ge 0 or $result-count ge $limit)" as="xs:boolean"/>

        <xsl:for-each select="id($container-id || '-pager', ixsl:page())">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <!-- do not show pagination if the children document count is less than the page limit -->
                <xsl:if test="$show">
                    <xsl:call-template name="ldh:PagerControls">
                        <xsl:with-param name="container-id" select="$container-id"/>
                        <xsl:with-param name="result-count" select="$result-count"/>
                        <xsl:with-param name="select-xml" select="$select-xml"/>
                        <xsl:with-param name="total-count" select="$total-count"/>
                    </xsl:call-template>
                </xsl:if>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:template>

    <!-- the three pager zones (page-size selector · prev/status/next · page count), re-rendered by ldh:result-count-response once the COUNT total arrives -->
    <xsl:template name="ldh:PagerControls">
        <xsl:param name="container-id" as="xs:string?"/>
        <xsl:param name="result-count" as="xs:integer?"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="total-count" as="xs:integer?"/>
        <xsl:variable name="offset" select="(ldh:query-offset($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="limit" select="(ldh:query-limit($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="select-id" select="$container-id ! (. || '-pager-size')" as="xs:string?"/>

        <div class="ldh-pager-size">
            <label>
                <xsl:if test="$select-id">
                    <xsl:attribute name="for" select="$select-id"/>
                </xsl:if>

                <xsl:apply-templates select="key('resources', 'rows-per-page', ldh:translations())" mode="ac:label"/>
            </label>
            <div class="ldh-pager-select">
                <select class="pager-size" title="{ac:label(key('resources', 'rows-per-page', ldh:translations()))}">
                    <xsl:if test="$select-id">
                        <xsl:attribute name="id" select="$select-id"/>
                    </xsl:if>

                    <xsl:for-each select="distinct-values(((20, 50, 100), $limit[. gt 0]))">
                        <xsl:sort select="." data-type="number"/>

                        <option value="{.}">
                            <xsl:if test=". = $limit">
                                <xsl:attribute name="selected">selected</xsl:attribute>
                            </xsl:if>

                            <xsl:value-of select="."/>
                        </option>
                    </xsl:for-each>
                </select>
                <span class="msi sm caret" aria-hidden="true">unfold_more</span>
            </div>
        </div>

        <div class="ldh-pager-nav">
            <xsl:choose>
                <xsl:when test="($offset - $limit) ge 0">
                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm pager-prev">
                        <span class="msi outline sm" aria-hidden="true">chevron_left</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'previous', ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:when>
                <xsl:otherwise>
                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm" disabled="disabled" aria-disabled="true">
                        <span class="msi outline sm" aria-hidden="true">chevron_left</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'previous', ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:otherwise>
            </xsl:choose>

            <span class="ldh-pager-status" aria-live="polite">
                <b>
                    <xsl:value-of select="$offset + 1"/>
                    <xsl:text>&#8211;</xsl:text>
                    <xsl:value-of select="$offset + ($result-count, 0)[1]"/>
                </b>
                <xsl:if test="exists($total-count)">
                    <span class="of">
                        <xsl:apply-templates select="key('resources', 'of', ldh:translations())" mode="ac:label"/>
                        <xsl:text> </xsl:text>
                        <xsl:value-of select="$total-count"/>
                    </span>
                </xsl:if>
            </span>

            <!-- next stays active while the current page is full and, when the total is known, rows remain beyond it -->
            <xsl:choose>
                <xsl:when test="$result-count ge $limit and (empty($total-count) or ($offset + $limit) lt $total-count)">
                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm pager-next">
                        <span>
                            <xsl:apply-templates select="key('resources', 'next', ldh:translations())" mode="ac:label"/>
                        </span>
                        <span class="msi outline sm" aria-hidden="true">chevron_right</span>
                    </button>
                </xsl:when>
                <xsl:otherwise>
                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm" disabled="disabled" aria-disabled="true">
                        <span>
                            <xsl:apply-templates select="key('resources', 'next', ldh:translations())" mode="ac:label"/>
                        </span>
                        <span class="msi outline sm" aria-hidden="true">chevron_right</span>
                    </button>
                </xsl:otherwise>
            </xsl:choose>
        </div>

        <xsl:if test="exists($total-count) and $limit gt 0">
            <div class="ldh-pager-page">
                <xsl:apply-templates select="key('resources', 'page', ldh:translations())" mode="ac:label"/>
                <xsl:text> </xsl:text>
                <b>
                    <xsl:value-of select="$offset idiv $limit + 1"/>
                </b>
                <xsl:text> / </xsl:text>
                <xsl:value-of select="max((xs:integer(ceiling($total-count div $limit)), 1))"/>
            </div>
        </xsl:if>
    </xsl:template>

    <!-- view mode dropdown -->

    <xsl:template name="ldh:ViewModeSwitcher">
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:param name="id" select="'view-modes'" as="xs:string?"/>

        <!-- the same mode-switcher component as the document-level ac:ModeSwitcher, in the design's compact
             sz-sm variant: labelled trigger, full-size popover. Only the anchor is emitted here - everything
             that carries the active mode lives in the template below, which the mode handler re-renders in
             place, so a switch cannot leave the trigger and the item states disagreeing -->
        <div class="ldh-mode sz-sm ac-menu-anchor">
            <xsl:apply-templates select="key('resources', $active-mode, document(ac:document-uri('&ac;')))" mode="ldh:ViewModeSwitcher">
                <xsl:with-param name="id" select="$id"/>
            </xsl:apply-templates>
        </div>
    </xsl:template>

    <!-- the switcher's content, in the context of the active mode: the trigger reports it, the popover
         marks it. The DOM is the source of truth for which mode a view is in - every other view handler
         reads it back off the item carrying 'is-active' - so trigger and items come from one emitter -->
    <xsl:template match="*[@rdf:about]" mode="ldh:ViewModeSwitcher">
        <xsl:param name="id" select="'view-modes'" as="xs:string?"/>
        <xsl:variable name="active-mode" select="xs:anyURI(@rdf:about)" as="xs:anyURI"/>

        <button type="button" class="label-row drop-toggle" title="{ac:label(key('resources', '&ac;Mode', document(ac:document-uri('&ac;'))))}" aria-haspopup="menu" aria-expanded="false">
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>

            <span class="msi" aria-hidden="true"><xsl:value-of select="(map:get($ldh:mode-icons, string($active-mode)), 'view_list')[1]"/></span>
            <span class="label">
                <xsl:apply-templates select="." mode="ac:label"/>
            </span>
            <span class="msi sm caret" aria-hidden="true">expand_more</span>
        </button>

        <div class="modes-pop view-mode-list" role="menu">
            <xsl:for-each select="('&ac;ReadMode', '&ac;ListMode', '&ac;TableMode', '&ac;GridMode', '&ac;ChartMode', '&ac;MapMode', '&ac;GraphMode')">
                <xsl:for-each select="key('resources', ., document(ac:document-uri('&ac;')))">
                    <xsl:apply-templates select="." mode="ac:ModeSwitcherItem">
                        <xsl:with-param name="active" select="@rdf:about = $active-mode"/>
                        <xsl:with-param name="href" select="()"/>
                    </xsl:apply-templates>
                </xsl:for-each>
            </xsl:for-each>
        </div>
    </xsl:template>

    <!-- render view -->
    
    <!-- the sort direction pill: the label states the CURRENT direction, the accessible name the
         pending action - an arrow alone is ambiguous between the two -->
    <xsl:template name="ldh:SortDirectionPill">
        <xsl:param name="desc" as="xs:boolean"/>

        <button type="button" class="facet-pill sort-dir{if ($desc) then ' is-desc' else ()}">
            <xsl:attribute name="aria-label">
                <xsl:apply-templates select="key('resources', if ($desc) then 'sorted-desc-toggle' else 'sorted-asc-toggle', ldh:translations())" mode="ac:label"/>
            </xsl:attribute>

            <span class="msi sm" aria-hidden="true">
                <xsl:value-of select="if ($desc) then 'south' else 'north'"/>
            </span>
            <span class="val">
                <xsl:apply-templates select="key('resources', if ($desc) then 'descending' else 'ascending', ldh:translations())" mode="ac:label"/>
            </span>
        </button>
    </xsl:template>

    <!-- a sort key's label: a single-predicate variable takes the predicate's label from the /ns
         property-metadata (falling back to its local name), an alt-path-bound variable keeps the var name -->
    <xsl:function name="ldh:sort-key-label" as="xs:string">
        <xsl:param name="var-name" as="xs:string"/>
        <xsl:param name="var-predicates" as="map(xs:string, xs:anyURI*)"/>
        <xsl:param name="property-metadata" as="document-node()?"/>
        <xsl:variable name="predicates" select="$var-predicates($var-name)" as="xs:anyURI*"/>

        <xsl:choose>
            <xsl:when test="count($predicates) eq 1">
                <xsl:variable name="predicate-desc" select="$property-metadata!key('resources', $predicates[1], .)" as="element()?"/>
                <xsl:choose>
                    <xsl:when test="exists($predicate-desc)">
                        <xsl:value-of>
                            <xsl:apply-templates select="$predicate-desc" mode="ac:label"/>
                        </xsl:value-of>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:value-of select="tokenize($predicates[1], '[/#]')[last()]"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>
            <xsl:otherwise>
                <xsl:value-of select="$var-name"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- a re-query marks the rendered results busy and leaves them standing. Emptying the results region
         instead (a skeleton in their place) collapsed the block to the placeholder's height and back on
         every page flip, and took the pager - which used to live inside the region - down with it -->
    <xsl:function name="ldh:begin-view-refresh" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="container" as="element()"/>

        <!-- [*] keeps this off the initial load, where there is nothing yet to hold in place and the
             collapsed ldh-block-bar is the honest state -->
        <xsl:for-each select="$container//div[contains-token(@class, 'container-results')][*]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-busy', true())"/>
            <ixsl:set-attribute name="aria-busy" select="'true'"/>
        </xsl:for-each>
    </xsl:function>

    <!-- by id rather than by element: the callers that end a refresh (the results render, the results error
         handler) hold the correlation id, not the view container that ldh:begin-view-refresh is given - which
         at that point has not been stamped with it yet -->
    <xsl:function name="ldh:end-view-refresh" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="container-id" as="xs:string"/>

        <xsl:for-each select="id($container-id || '-container-results', ixsl:page())">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-busy', false())"/>
            <ixsl:remove-attribute name="aria-busy"/>
        </xsl:for-each>
    </xsl:function>

    <xsl:template name="ldh:RenderView">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="select-string" as="xs:string"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="endpoint" select="xs:anyURI"/>
        <xsl:param name="initial-var-name" as="xs:string"/>
        <xsl:param name="focus-var-name" select="ldh:first-var-name($select-xml/json:map)" as="xs:string"/>
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:param name="refresh-content" as="xs:boolean?"/>
        <xsl:param name="cache" as="item()"/>
        <!-- carried into the returned context so it survives to ldh:RenderViewResults. Only the initial load
             emits it, so the re-render call sites (paging, sort, facets) leave it empty and lose nothing -->
        <xsl:param name="form-actions" as="element()?"/>

        <!-- a re-query leaves the rendered results standing and marks them busy until the response lands.
             A class and an attribute, so this is legal here: every RenderView call site evaluates inside
             the view-context variable constructor, which is temporary output state (XTDE1480) and rules
             out xsl:result-document - emitting markup from here would have to move to the handlers -->
        <xsl:sequence select="ldh:begin-view-refresh($container)"/>

        <!-- the cached total counts the query this cycle is replacing, so it stops being an answer the
             moment the query changes. ldh:RenderViewMode keys the empty state on it (total first, this
             page's own count as fallback) and ldh:RenderViewResults only refreshes it synchronously when
             the whole result set fits one page - a DESCRIBE that also returns the rows' related resources
             exceeds the LIMIT routinely, and then the COUNT is a separate request that lands after the
             render. Left standing, a cleared filter whose predecessor matched nothing re-rendered the
             blank state over rows that were in hand, and the late COUNT corrected the pager and the
             result count around it without touching the results region. Dropping it here leaves
             $total-count empty until this cycle's own COUNT arrives, which costs no extra request:
             ldh:RenderViewResults re-counts on every cycle either way -->
        <xsl:if test="ixsl:contains($cache, 'result-count')">
            <ixsl:remove-property name="result-count" object="$cache"/>
        </xsl:if>

        <!-- wrap SELECT into a DESCRIBE -->
        <xsl:variable name="query-xml" as="element()">
            <xsl:apply-templates select="$select-xml" mode="ldh:wrap-describe"/>
        </xsl:variable>
        <xsl:variable name="query-json-string" select="xml-to-json($query-xml)" as="xs:string"/>
        <xsl:variable name="query-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $query-json-string ])"/>
        <xsl:variable name="query-string" select="ixsl:call($ldh:sparql-generator, 'generate', [ $query-json ])" as="xs:string"/>
        <xsl:variable name="request-uri" select="ldh:href($endpoint, map{})" as="xs:anyURI"/>
        <xsl:variable name="headers" as="map(xs:string, xs:string)">
            <xsl:map>
                <xsl:map-entry key="'Accept'" select="'application/rdf+xml'"/>

                <xsl:if test="$refresh-content">
                    <xsl:map-entry key="'Cache-Control'" select="'no-cache, no-store, must-revalidate'"/>
                </xsl:if>
            </xsl:map>
        </xsl:variable>
        <xsl:variable name="request" select="map{ 'method': 'POST', 'href': $request-uri, 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': $headers }" as="map(*)"/>
        <!-- the correlation id every view sub-element derives from (container-results, graph-host, pager,
             result count). Saxon-JS generate-id() encodes the node's POSITION, so any DOM insertion or
             removal earlier in the document (dismissing a modal, appending an alert) changes it between
             query cycles and the response-side render loses its own containers; the first cycle's value is
             stamped on the container and every later cycle reuses it -->
        <xsl:variable name="container-id" select="($container/@data-view-id/string(), generate-id($container))[1]" as="xs:string"/>
        <xsl:for-each select="$container[empty(@data-view-id)]">
            <ixsl:set-attribute name="data-view-id" select="$container-id"/>
        </xsl:for-each>
        <xsl:sequence select="
          map{
            'request': $request,
            'container': $container,
            'container-id': $container-id,
            'active-mode': $active-mode,
            'select-string': $select-string,
            'select-xml': $select-xml,
            'initial-var-name': $initial-var-name,
            'focus-var-name': $focus-var-name,
            'endpoint': $endpoint,
            'form-actions': $form-actions,
            'cache': $cache
          }"/>
    </xsl:template>

    <xsl:template name="ldh:ViewPage">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="direction" as="xs:string"/> <!-- 'previous' or 'next' -->

        <!-- step by the query's own LIMIT so paging stays aligned after the page size is changed -->
        <xsl:variable name="limit" select="(ldh:query-limit($select-xml/json:map), $ldh:page-size)[1]" as="xs:integer"/>
        <xsl:variable name="offset" select="(ldh:query-offset($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="offset" select="if ($direction = 'previous') then $offset - $limit else $offset + $limit" as="xs:integer"/>

        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset">
                <xsl:with-param name="offset" select="$offset" tunnel="yes"/>
            </xsl:apply-templates>
        </xsl:document>
    </xsl:template>

    <xsl:template name="ldh:ViewLimit">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="limit" as="xs:integer"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit">
                    <xsl:with-param name="limit" select="$limit" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <!-- a new page size restarts paging from the first page (no tunneled $offset removes OFFSET) -->
        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
        </xsl:document>
    </xsl:template>

    <xsl:template name="ldh:ViewOrder">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="var-name" as="xs:string?"/>

        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:replace-order-by">
                <xsl:with-param name="var-name" select="$var-name" tunnel="yes"/>
            </xsl:apply-templates>
        </xsl:document>
    </xsl:template>

    <xsl:template name="ldh:ViewOrderDirection">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="desc" as="xs:boolean"/>

        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:toggle-desc">
                <xsl:with-param name="desc" select="not($desc)" tunnel="yes"/>
            </xsl:apply-templates>
        </xsl:document>
    </xsl:template>

    <xsl:template name="ldh:ViewFilter">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="var-name" as="xs:string"/>
        <xsl:param name="values" as="array(map(xs:string, xs:string))"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:filter-in">
                    <xsl:with-param name="var-name" select="$var-name" tunnel="yes"/>
                    <xsl:with-param name="values" select="$values" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <!-- a changed filter changes the result set, so paging restarts from the first page (no tunneled $offset removes OFFSET) -->
        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
        </xsl:document>
    </xsl:template>

    <xsl:template name="ldh:ViewFilterText">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="var-name" as="xs:string"/>
        <xsl:param name="text" as="xs:string?"/> <!-- none removes the variable's text filter -->

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:filter-contains">
                    <xsl:with-param name="var-name" select="$var-name" tunnel="yes"/>
                    <xsl:with-param name="text" select="$text" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <!-- a changed filter changes the result set, so paging restarts from the first page (no tunneled $offset removes OFFSET) -->
        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
        </xsl:document>
    </xsl:template>

    <xsl:template name="ldh:ViewParallax">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="predicate" as="xs:anyURI"/>
        <!-- an inverse step pivots onto the subjects pointing at the current results, rather than onto their objects -->
        <xsl:param name="inverse" select="false()" as="xs:boolean"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:add-parallax-step">
                    <xsl:with-param name="predicate" select="$predicate" tunnel="yes"/>
                    <xsl:with-param name="inverse" select="$inverse" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <!-- a parallax step changes the result set, so paging restarts from the first page (no tunneled $offset removes OFFSET) -->
        <xsl:document>
            <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
        </xsl:document>
    </xsl:template>

    <!-- $container here is the inner result container, not the content container! -->
    <xsl:template name="ldh:RenderViewMode">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="container-id" as="xs:string"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="local-endpoint" as="xs:anyURI?"/>
        <xsl:param name="results" as="document-node()"/>
        <xsl:param name="object-metadata" as="document-node()?"/>
        <xsl:param name="property-metadata" as="document-node()?"/>
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="var-predicates" as="map(xs:string, xs:anyURI*)?"/>
        <xsl:param name="order-by-var-name" select="ldh:order-var-name($select-xml/json:map, 1)" as="xs:string?"/>
        <xsl:param name="order-by-desc" select="ldh:order-desc($select-xml/json:map, 1)" as="xs:boolean?"/>
        <xsl:param name="cache" as="item()"/>

        <!-- total cached by ldh:result-count-response (or the exact-count short-circuit); empty until the first COUNT response arrives -->
        <xsl:variable name="total-count" select="if (ixsl:contains($cache, 'result-count')) then xs:integer(ixsl:get($cache, 'result-count')) else ()" as="xs:integer?"/>
        <!-- the service the view's query names (ldh:service), cached with its endpoint: when it describes what its results
             name (ldh:dereferenceable false), every link the results draw is a DESCRIBE on it (ldh:resource-href) -->
        <xsl:variable name="service" select="if (ixsl:contains($cache, 'service')) then ixsl:get($cache, 'service') else ()" as="element()?"/>

        <!-- Skip ViewModeChoice replace-content for GraphMode: its canvas lives in the persistent graph-host (sibling of $container), not in container-results, so re-rendering this area would only churn unused DOM. -->
        <xsl:if test="not($active-mode = '&ac;GraphMode')">
            <xsl:for-each select="$container">
                <xsl:result-document href="?." method="ixsl:replace-content">
                    <xsl:call-template name="ldh:ViewModeChoice">
                        <xsl:with-param name="container-id" select="$container-id"/>
                        <xsl:with-param name="select-xml" select="$select-xml"/>
                        <xsl:with-param name="endpoint" select="$endpoint"/>
                        <xsl:with-param name="local-endpoint" select="$local-endpoint"/>
                        <xsl:with-param name="results" select="$results"/>
                        <xsl:with-param name="active-mode" select="$active-mode"/>
                        <xsl:with-param name="object-metadata" select="$object-metadata"/>
                        <xsl:with-param name="property-metadata" select="$property-metadata"/>
                        <xsl:with-param name="total-count" select="$total-count"/>
                        <xsl:with-param name="var-predicates" select="$var-predicates"/>
                        <xsl:with-param name="order-by-var-name" select="$order-by-var-name"/>
                        <xsl:with-param name="order-by-desc" select="$order-by-desc"/>
                        <xsl:with-param name="service" select="$service" tunnel="yes"/>
                    </xsl:call-template>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:if>

        <!-- the pager is a sibling of the results region, not a child of it, so this render is separate from
             the one above and the results swap can never take the pagination controls with it. Called for
             every mode, including the ones that do not page: switching to the map has to empty the pager
             the list left behind, which only happens if the host is rendered either way -->
        <xsl:call-template name="ldh:RenderPager">
            <xsl:with-param name="container-id" select="$container-id"/>
            <xsl:with-param name="result-count" select="count($results/rdf:RDF/rdf:Description)"/>
            <xsl:with-param name="select-xml" select="$select-xml"/>
            <xsl:with-param name="total-count" select="$total-count"/>
            <xsl:with-param name="active-mode" select="$active-mode"/>
        </xsl:call-template>

        <!-- the results that stood in for these are gone; drop the busy state they carried -->
        <xsl:sequence select="ldh:end-view-refresh($container-id)"/>

        <!-- toggle visibility between persistent graph-host (GraphMode) and ephemeral container-results (everything else) -->
        <xsl:variable name="graph-host" select="id($container-id || '-graph-host', ixsl:page())" as="element()?"/>
        <xsl:if test="exists($graph-host)">
            <xsl:choose>
                <xsl:when test="$active-mode = '&ac;GraphMode'">
                    <ixsl:set-style name="display" select="'none'" object="$container"/>
                    <ixsl:set-style name="display" select="'block'" object="$graph-host"/>
                </xsl:when>
                <xsl:otherwise>
                    <ixsl:set-style name="display" select="'block'" object="$container"/>
                    <ixsl:set-style name="display" select="'none'" object="$graph-host"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:if>

        <!-- GraphMode: the persistent canvas lives in graph-host (visible since the toggle above), emitted on first
             activation; later renders feed the same canvas the new results -->
        <xsl:if test="$active-mode = '&ac;GraphMode' and empty(id($container-id || '-graph-canvas', ixsl:page()))">
            <xsl:for-each select="id($container-id || '-graph-host', ixsl:page())">
                <xsl:result-document href="?." method="ixsl:append-content">
                    <div id="{$container-id}-graph-canvas" class="graph-3d-canvas"/>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:if>

        <!-- the active mode's canvas, now in the page, is drawn: a map from the view's own query - every match, so
             without LIMIT and OFFSET - a chart or a graph from these results -->
        <xsl:variable name="unpaged-select-xml" as="document-node()">
            <xsl:document>
                <xsl:variable name="unlimited" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:apply-templates select="$unlimited" mode="ldh:replace-offset"/>
            </xsl:document>
        </xsl:variable>
        <xsl:apply-templates select="id(($container-id || '-map-canvas')[$active-mode = '&ac;MapMode'], ixsl:page()) | id(($container-id || '-chart-canvas')[$active-mode = '&ac;ChartMode'], ixsl:page()) | id(($container-id || '-graph-canvas')[$active-mode = '&ac;GraphMode'], ixsl:page())" mode="ldh:InitCanvas">
            <xsl:with-param name="results" select="$results" tunnel="yes"/>
            <xsl:with-param name="cache" select="$cache" tunnel="yes"/>
            <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
            <xsl:with-param name="select-xml" select="$unpaged-select-xml" tunnel="yes"/>
            <xsl:with-param name="endpoint" select="$endpoint" tunnel="yes"/>
            <xsl:with-param name="service" select="$service" tunnel="yes"/>
            <xsl:with-param name="container" select="$container" tunnel="yes"/>
            <xsl:with-param name="container-id" select="$container-id" tunnel="yes"/>
        </xsl:apply-templates>
    </xsl:template>
    
    <!-- view mode choice: results drawn in a layout mode. Results with no query of their own have no sort order to
         show, and pass no $select-xml -->
    
    <xsl:template name="ldh:ViewModeChoice">
        <xsl:param name="container-id" as="xs:string"/>
        <xsl:param name="select-xml" as="document-node()?"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <!-- the endpoint of the pane this view is rendered in, handed down rather than read off the window -->
        <xsl:param name="local-endpoint" as="xs:anyURI?"/>
        <xsl:param name="results" as="document-node()"/>
        <xsl:param name="object-metadata" as="document-node()?"/>
        <!-- the /ns labels of the result properties, fetched by the view-results chain (ldh:load-property-metadata). The
             table needs them for its column headers: without them its own default looked them up with a synchronous
             document() GET, which ldh:handle-response cannot retry, so a 429 on it dropped the table -->
        <xsl:param name="property-metadata" as="document-node()?"/>
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:param name="total-count" as="xs:integer?"/>
        <xsl:param name="var-predicates" as="map(xs:string, xs:anyURI*)?"/>
        <xsl:param name="order-by-var-name" select="ldh:order-var-name($select-xml/json:map, 1)" as="xs:string?"/>
        <xsl:param name="order-by-desc" select="ldh:order-desc($select-xml/json:map, 1)" as="xs:boolean?"/>

        <!-- a view reading its results from somewhere else carries that endpoint into the rendering, so its
             links and lookups follow the results; one drawn from this pane's own endpoint carries nothing -->
        <xsl:variable name="remote-endpoint" select="if (not($endpoint = $local-endpoint)) then $endpoint else ()" as="xs:anyURI?"/>

        <xsl:choose>
            <xsl:when test="$active-mode = '&ac;ListMode'">
                <xsl:apply-templates select="$results" mode="ldh:ListViewBlock">
                    <xsl:with-param name="container-id" select="$container-id"/>
                    <xsl:with-param name="total-count" select="$total-count"/>
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:when test="$active-mode = '&ac;TableMode'">
                <xsl:apply-templates select="$results" mode="ldh:TableViewBlock">
                    <xsl:with-param name="container-id" select="$container-id"/>
                    <xsl:with-param name="total-count" select="$total-count"/>
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                    <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                    <xsl:with-param name="property-metadata" select="$property-metadata" tunnel="yes"/>
                    <xsl:with-param name="var-predicates" select="$var-predicates" tunnel="yes"/>
                    <xsl:with-param name="order-by-var-name" select="$order-by-var-name" tunnel="yes"/>
                    <xsl:with-param name="order-by-desc" select="$order-by-desc" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:when test="$active-mode = '&ac;GridMode'">
                <xsl:apply-templates select="$results" mode="ldh:GridViewBlock">
                    <xsl:with-param name="container-id" select="$container-id"/>
                    <xsl:with-param name="total-count" select="$total-count"/>
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:when test="$active-mode = '&ac;ChartMode'">
                <xsl:apply-templates select="$results" mode="ldh:Chart">
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="canvas-id" select="$container-id || '-chart-canvas'"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                    <!-- a block: the same ldh:ControlsToggle that hides the toolbar above hides these,
                         so the two halves of the view's chrome cannot disagree about being shown -->
                    <xsl:with-param name="collapsed" select="true()"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:when test="$active-mode = '&ac;MapMode'">
                <xsl:apply-templates select="$results" mode="ac:Map">
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="id" select="$container-id || '-map-canvas'"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:when test="$active-mode = '&ac;GraphMode'">
                <xsl:apply-templates select="$results" mode="ac:Graph">
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="canvas-id" select="$container-id || '-graph-canvas'"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:otherwise>
                <xsl:apply-templates select="$results">
                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                    <xsl:with-param name="endpoint" select="$remote-endpoint" tunnel="yes"/>
                    <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>
    
    <!-- view results -->
    
    <xsl:template name="ldh:RenderViewResults">
        <xsl:context-item as="element()" use="required"/>
        <xsl:param name="container" as="element()"/>
        <xsl:param name="results" as="document-node()"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="var-predicates" as="map(xs:string, xs:anyURI*)"/>
        <xsl:param name="desc" as="xs:boolean?"/>
        <xsl:param name="order-by-var-name" as="xs:string?"/>
        <xsl:param name="container-id" as="xs:string"/>
        <xsl:param name="focus-var-name" as="xs:string"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <!-- the pane's own endpoint, beside its access modes: both are read off the pane the view is in
             rather than the window, and both are handed to everything below -->
        <xsl:param name="local-endpoint" select="($container/ancestor::div[contains-token(@class, 'ldh-pane')], ldh:active-pane())[1]/@data-endpoint/xs:anyURI(.)" as="xs:anyURI?"/>
        <!-- the access the agent has to the document this view is rendered in, off its pane: what reaches
             ldh:view-create-insert as the document half of its two access tests -->
        <xsl:param name="acl-modes" select="for $mode in tokenize($container/(ancestor::div[contains-token(@class, 'ldh-pane')], ldh:active-pane())[1]/@data-acl-modes, ' ') return xs:anyURI($mode)" as="xs:anyURI*"/>
        <xsl:param name="result-count-container-id" as="xs:string"/>
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:param name="object-metadata" as="document-node()?"/>
        <xsl:param name="property-metadata" as="document-node()?"/>
        <xsl:param name="cache" as="item()"/>
        <xsl:param name="form-actions" as="element()?"/>
        <!-- if  the container is full-width row (.row-fluid), render results in the middle column (.main) -->
        <xsl:variable name="order-by-container-id" select="$container-id || '-container-order'" as="xs:string"/>
        <xsl:variable name="container-results-id" select="$container-id || '-container-results'" as="xs:string"/>

        <!-- store sorted results as the current view results -->
        <ixsl:set-property name="results" select="$results" object="$cache"/>
        <!-- the chart controls rebuild the data table from the cache on every change, so the labels of the
             resources the results link to have to be reachable from there too -->
        <xsl:if test="exists($object-metadata)">
            <ixsl:set-property name="object-metadata" select="$object-metadata" object="$cache"/>
        </xsl:if>

        <xsl:variable name="initial-load" select="empty(.//div[@id = $container-results-id])" as="xs:boolean"/>
        <xsl:message>$initial-load: <xsl:value-of select="$initial-load"/></xsl:message>

        <!-- the card header this view hangs under, and the two slots ac:BlockHeader emits for it. Both
             are absent for a view with no card header - a modal-hosted one (search, geo, latest, class
             instances) - and that absence is the test for everything below: with no ldh:ControlsToggle
             to clear the token there is nothing that could ever reveal a collapsed bar, so such a view
             keeps its chrome open and its count in the toolbar, exactly as before. Same slot-by-class
             resolution ldh:ViewContainer uses for the create slot. -->
        <xsl:variable name="block-head" select="$container/ancestor::div[contains-token(@class, 'block')][1]/div[contains-token(@class, 'ldh-block-head')]" as="element()?"/>
        <xsl:variable name="status-slot" select="$block-head/div[contains-token(@class, 'ldh-res-text')]/p[contains-token(@class, 'ldh-view-status')]" as="element()?"/>
        <xsl:variable name="controls-collapsed" select="exists($block-head/div[contains-token(@class, 'actions')]//button[contains-token(@class, 'tb-controls')])" as="xs:boolean"/>
        <!-- first time rendering the view results -->
        <xsl:if test="$initial-load">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <!-- no body title: the card's own ldh-block-head carries it, derived and authored alike -->
                <div class="ldh-view-toolbar{' is-collapsed'[$controls-collapsed]}">
                    <div class="left">
                        <span class="facet-lead">
                            <xsl:attribute name="title">
                                <xsl:apply-templates select="key('resources', 'filter-title', ldh:translations())" mode="ac:label"/>
                            </xsl:attribute>

                            <span class="msi sm" aria-hidden="true">filter_alt</span>
                        </span>
                        <!-- applied parallax steps render here as removable chips (ldh:RenderParallaxSteps) -->
                        <span class="parallax-steps"></span>
                        <!-- shown by ldh.css while any facet carries a selection (the design renders it conditionally) -->
                        <button type="button" class="facet-clear-all">
                            <xsl:apply-templates select="key('resources', 'clear-filters', ldh:translations())" mode="ac:label"/>
                        </button>
                        <!-- facet pills are appended here by ldh:RenderFacets -->
                    </div>
                    <div class="right">
                        <!-- with a status line to live in, the count goes there: it is the one thing a
                             collapsed toolbar must keep saying, and the rows cannot say it themselves.
                             Same element and same id either way, so every writer that addresses it with
                             id($result-count-container-id, ixsl:page()) is indifferent to which -->
                        <xsl:if test="empty($status-slot)">
                            <span id="{$result-count-container-id}" class="count"/>
                        </xsl:if>

                        <!-- no sortable variables means an empty order-by dropdown, so the sort controls stay out of the toolbar altogether -->
                        <xsl:if test="map:size($var-predicates) gt 0">
                            <div class="facet sort-facet">
                                <button type="button" class="facet-pill sort-key" aria-haspopup="true" aria-expanded="false">
                                    <span class="pred">
                                        <xsl:apply-templates select="key('resources', 'sort', ldh:translations())" mode="ac:label"/>
                                    </span>
                                    <span class="val">
                                        <xsl:choose>
                                            <xsl:when test="$order-by-var-name">
                                                <xsl:value-of select="ldh:sort-key-label($order-by-var-name, $var-predicates, $property-metadata)"/>
                                            </xsl:when>
                                            <xsl:otherwise>
                                                <xsl:apply-templates select="key('resources', 'none', ldh:translations())" mode="ac:label"/>
                                            </xsl:otherwise>
                                        </xsl:choose>
                                    </span>
                                    <span class="msi sm caret" aria-hidden="true">expand_more</span>
                                </button>
                                <!-- pre-rendered, unlike the lazily built facet value lists: the keys are known at render
                                     time, so the popover rides the generic facet open/close machinery as already loaded -->
                                <div class="facet-pop sort-pop" role="menu" aria-label="{ac:label(key('resources', 'sort', ldh:translations()))}">
                                    <div class="head">
                                        <span class="pname">
                                            <xsl:apply-templates select="key('resources', 'sort', ldh:translations())" mode="ac:label"/>
                                        </span>
                                    </div>
                                    <div class="facet-values">
                                        <xsl:for-each select="map:keys($var-predicates)">
                                            <xsl:sort select="."/>
                                            <xsl:variable name="var-name" select="." as="xs:string"/>
                                            <xsl:variable name="on" select="$var-name = $order-by-var-name" as="xs:boolean"/>

                                            <!-- single-selection: no leading check box (that is the facet menu's multi-select
                                                 affordance) - the chosen key shows as the row highlight plus a trailing tick -->
                                            <button type="button" role="menuitemradio" aria-checked="{$on}" class="opt sort-opt{if ($on) then ' is-on' else ()}" data-var-name="{$var-name}">
                                                <span class="nm">
                                                    <xsl:value-of select="ldh:sort-key-label($var-name, $var-predicates, $property-metadata)"/>
                                                </span>
                                                <xsl:if test="$on">
                                                    <span class="msi sm tick" aria-hidden="true">check</span>
                                                </xsl:if>
                                            </button>
                                        </xsl:for-each>
                                    </div>
                                </div>
                            </div>
                            <span class="sort-dir-slot">
                                <xsl:call-template name="ldh:SortDirectionPill">
                                    <xsl:with-param name="desc" select="boolean($desc)"/>
                                </xsl:call-template>
                            </span>
                        </xsl:if>

                        <!-- block-level actions (links, copy, edit) live in the card's own header; the
                             toolbar's right zone is the view controls alone (count, sort, view mode) -->
                        <xsl:call-template name="ldh:ViewModeSwitcher">
                            <xsl:with-param name="active-mode" select="$active-mode"/>
                        </xsl:call-template>
                    </div>
                </div>

                <!-- Parallax row: the second row of the view's control header. Query inputs (filters,
                     sort, modes) stay in the toolbar above; onward pivots derived from the current
                     result set land here, filled by ldh:ParallaxNav after every results render.

                     It stopped being a disclosure when the card header's ldh:ControlsToggle took that
                     job over. Closed-by-default was the answer to a full pill row pushing the results
                     below the fold; with the whole control header now off the card until it is asked
                     for, a second disclosure inside the first only meant asking twice. What is left is
                     what a bar of pills needs: a lead glyph naming the row, laid out on the same
                     padding as the toolbar above so the two leads line up down the card's left edge,
                     and the pills. Hidden by CSS while it has no chips. -->
                <div class="ldh-pivot-bar{' is-collapsed'[$controls-collapsed]}">
                    <!-- the pills carry their own direction arrows, so the row's own glyph stays neutral -->
                    <span class="pivot-lead">
                        <xsl:attribute name="title">
                            <xsl:apply-templates select="key('resources', 'related-results', ldh:translations())" mode="ac:label"/>
                        </xsl:attribute>

                        <span class="msi sm outline" aria-hidden="true">alt_route</span>
                    </span>

                    <!-- the group keeps the name the row no longer spells out: the glyph beside it is
                         aria-hidden, so without this the pills would reach a screen reader unlabelled -->
                    <div id="{$container-id}-parallax-properties" class="ldh-pivot-pills" role="group">
                        <xsl:attribute name="aria-label">
                            <xsl:apply-templates select="key('resources', 'related-results', ldh:translations())" mode="ac:label"/>
                        </xsl:attribute>
                    </div>
                </div>

                <!-- persistent host for the 3d-force-graph canvas; lives for the lifetime of this view block so the WebGL context + simulation state survive re-renders. Hidden when active-mode is not GraphMode. -->
                <div id="{$container-id}-graph-host" class="graph-3d-host" style="display: none;"></div>
                <div id="{$container-results-id}" class="container-results"></div>

                <!-- the pager and the footer sit outside .container-results on purpose: ldh:RenderViewMode
                     replaces that div's content on every mode, facet, sort and page change, and anything
                     inside it goes with the rows. The pager used to be inside, emitted by each view-mode
                     template beside the rows, so every page flip removed the controls that drove it and the
                     block collapsed to the placeholder's height and back. It is the results region's sibling,
                     which is also the design system's anatomy for a paged view -->
                <div id="{$container-id}-pager" class="ldh-pager" role="navigation" aria-label="{ac:label(key('resources', 'pagination', ldh:translations()))}"></div>

                <xsl:sequence select="$form-actions"/>
            </xsl:result-document>

            <!-- the status line proper: the count element the toolbar gave up, and a sibling the applied
                 filters and pivot steps are written into. Two spans rather than one, because they have
                 two writers on two clocks - the count arrives asynchronously from its own COUNT query,
                 the applied state at the end of every render -->
            <xsl:for-each select="$status-slot">
                <xsl:result-document href="?." method="ixsl:replace-content">
                    <span id="{$result-count-container-id}" class="count"/>
                    <span class="ldh-view-applied"></span>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:if>

        <!-- the container a new solution of this projection would be stored in, asked once per view. Fired
             only on the initial load: the answer is a property of the query, so paging, sorting and faceting
             cannot change it. The slot it fills is the card header's, emitted by ac:BlockActions with the
             rest of the block's actions - a view rendered without a card header (a modal-hosted one) has no
             slot and no @data-property to link a new instance with either, so both say the same thing by being absent.
             A query that does not say which class it lists leaves that to its results: the one class they all have.
             The query spans the whole result set, so it is only asked when its answer could become a button:
             ldh:view-create-insert needs a class to construct, and an agent who can write - to this document as
             well, for a forward view. Only the container's own access, which the query has to find first, is
             left to ldh:view-create-insert -->
        <xsl:variable name="create-slot" select="$container/ancestor::div[contains-token(@class, 'block')][1]/div[contains-token(@class, 'ldh-block-head')]/div[contains-token(@class, 'actions')]/span[contains-token(@class, 'ldh-view-create')]" as="element()?"/>
        <xsl:variable name="create-block" select="$create-slot/ancestor::div[contains-token(@class, 'block')][1]" as="element()?"/>
        <xsl:if test="$initial-load and exists($create-block/@data-property) and exists($acl:agent) and (exists($create-block/@data-inverse) or $acl-modes = '&acl;Write')">
            <xsl:variable name="for-class" select="($create-block/@data-for-class/xs:anyURI(.), ldh:shared-class($results))[1]" as="xs:anyURI?"/>
            <xsl:if test="exists($for-class)">
                <ixsl:set-attribute name="data-for-class" select="string($for-class)" object="$create-block"/>
                <xsl:call-template name="ldh:ViewContainer">
                    <xsl:with-param name="create-slot" select="$create-slot"/>
                    <xsl:with-param name="focus-var-name" select="$focus-var-name"/>
                    <xsl:with-param name="acl-modes" select="$acl-modes"/>
                    <xsl:with-param name="endpoint" select="$endpoint"/>
                    <xsl:with-param name="select-xml" select="$select-xml"/>
                </xsl:call-template>
            </xsl:if>
        </xsl:if>

        <!-- result count: stays in sync with re-queried results (e.g. modal search keyword changes). Short-circuit the COUNT HTTP request when the entire result set fits in one page — typical for narrowed search queries. -->
        <xsl:variable name="limit" select="(ldh:query-limit($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="offset" select="(ldh:query-offset($select-xml/json:map), 0)[1]" as="xs:integer"/>
        <xsl:variable name="exact-count" select="count($results/rdf:RDF/rdf:Description)" as="xs:integer"/>

        <!-- ldh:showWhenEmpty (default true): when false, hide the whole injected view block while the query returns no results and un-hide it when results appear on a later refresh. Only evaluated on the first page: at offset 0 an empty page means an empty result set, while a non-zero offset implies interaction with a visible block -->
        <xsl:if test="$offset = 0">
            <xsl:variable name="view-block" select="$container/ancestor::div[contains-token(@class, 'block')][1]" as="element()?"/>
            <xsl:variable name="show-when-empty" select="not(($view-block/@data-show-when-empty, $container/descendant::*[@property = '&ldh;showWhenEmpty']/text()[normalize-space()])[1] = ('false', '0'))" as="xs:boolean"/>
            <xsl:if test="not($show-when-empty)">
                <xsl:for-each select="$view-block">
                    <ixsl:set-style name="display" select="if ($exact-count = 0) then 'none' else ''" object="."/>
                </xsl:for-each>
            </xsl:if>
        </xsl:if>

        <xsl:choose>
            <!-- an empty first page is the exception: nothing described may be nothing matched, or rows that bind no
                 resources, and only the count tells the two apart (ldh:result-count-response) -->
            <xsl:when test="$offset = 0 and ($limit = 0 or $exact-count lt $limit) and $exact-count gt 0">
                <!-- the whole result set fits on one page, so its size is the total -->
                <ixsl:set-property name="result-count" select="$exact-count" object="$cache"/>

                <xsl:for-each select="id($result-count-container-id, ixsl:page())">
                    <xsl:result-document href="?." method="ixsl:replace-content">
                        <xsl:apply-templates select="key('resources', 'total-results', ldh:translations())" mode="ac:label"/>
                        <xsl:text> </xsl:text>
                        <b><xsl:value-of select="$exact-count"/></b>
                    </xsl:result-document>
                </xsl:for-each>
                <xsl:sequence select="ldh:update-progress-counter($cache, map{ 'container': $container }, 'complete', ())"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:for-each select="id($result-count-container-id, ixsl:page())">
                    <xsl:call-template name="ldh:ResultCount">
                        <xsl:with-param name="container-id" select="$container-id"/>
                        <xsl:with-param name="focus-var-name" select="$focus-var-name"/>
                        <xsl:with-param name="endpoint" select="$endpoint"/>
                        <xsl:with-param name="select-xml" select="$select-xml"/>
                        <xsl:with-param name="cache" select="$cache"/>
                    </xsl:call-template>
                </xsl:for-each>
            </xsl:otherwise>
        </xsl:choose>

        <xsl:call-template name="ldh:RenderViewMode">
            <xsl:with-param name="container" select=".//div[contains-token(@class, 'container-results')]"/>
            <xsl:with-param name="container-id" select="$container-id"/>
            <xsl:with-param name="endpoint" select="$endpoint"/>
            <xsl:with-param name="local-endpoint" select="$local-endpoint"/>
            <xsl:with-param name="results" select="$results"/>
            <xsl:with-param name="object-metadata" select="$object-metadata"/>
            <xsl:with-param name="property-metadata" select="$property-metadata"/>
            <xsl:with-param name="active-mode" select="$active-mode"/>
            <xsl:with-param name="select-xml" select="$select-xml"/>
            <xsl:with-param name="var-predicates" select="$var-predicates"/>
            <xsl:with-param name="order-by-var-name" select="$order-by-var-name"/>
            <xsl:with-param name="order-by-desc" select="$desc"/>
            <xsl:with-param name="cache" select="$cache"/>
        </xsl:call-template>
    </xsl:template>
    
    <!-- facets -->

    <xsl:template name="ldh:RenderFacets">
        <xsl:context-item as="element()" use="required"/>
        <xsl:param name="select-string" as="xs:string"/>
        <xsl:param name="property-metadata" as="document-node()?"/>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ]) ])" as="xs:string"/>
        <xsl:variable name="select-xml" select="json-to-xml($select-json-string)" as="document-node()"/>
        <!-- use the first SELECT variable as the facet variable name (so that we do not generate facets based on other variables) -->
        <xsl:variable name="initial-var-name" select="ldh:first-var-name($select-xml/json:map)" as="xs:string"/>
        
        <!-- use the BGPs where the predicate is a URI value and the subject and object are variables -->
        <xsl:variable name="bgp-triples-map" select="ldh:subject-var-triples($select-xml/json:map, $initial-var-name)[json:map[@key = 'predicate'][json:string[@key = 'subType'] = 'namedNode']][json:map[@key = 'object'][json:string[@key = 'subType'] = 'variable']]" as="element()*"/>

        <!-- only append facets if they are not already present and there are BGP triples to facet on -->
        <xsl:if test="not(child::div[contains-token(@class, 'facet')]) and exists($bgp-triples-map)">
            <xsl:variable name="sub-container" select="." as="element()"/>

            <xsl:for-each select="$bgp-triples-map">
                <!-- only simple properties in the BGP are supported, not property paths etc. -->
                <xsl:if test="json:map[@key = 'predicate'][json:string[@key = 'subType'] = 'namedNode']">
                    <xsl:variable name="id" select="generate-id()" as="xs:string"/>
                    <xsl:variable name="subject-var-name" select="json:map[@key = 'subject']/json:string[@key = 'value']" as="xs:string"/>
                    <xsl:variable name="predicate" select="json:map[@key = 'predicate']/json:string[@key = 'value']" as="xs:anyURI"/>
                    <xsl:variable name="object-var-name" select="json:map[@key = 'object']/json:string[@key = 'value']" as="xs:string"/>
                    <!-- render the facet header synchronously from the /ns property-metadata; fall back to the predicate's local name when it is not in the closure -->
                    <xsl:variable name="predicate-desc" as="element()">
                        <xsl:sequence select="$property-metadata!key('resources', $predicate, .)"/>
                        <xsl:on-empty>
                            <rdf:Description rdf:about="{$predicate}">
                                <rdfs:label><xsl:value-of select="tokenize($predicate, '[/#]')[last()]"/></rdfs:label>
                            </rdf:Description>
                        </xsl:on-empty>
                    </xsl:variable>
                    <xsl:for-each select="$sub-container">
                        <xsl:result-document href="?." method="ixsl:append-content">
                            <xsl:apply-templates select="$predicate-desc" mode="ldh:FilterIn">
                                <xsl:with-param name="subject-var-name" select="$subject-var-name"/>
                                <xsl:with-param name="object-var-name" select="$object-var-name"/>
                            </xsl:apply-templates>
                        </xsl:result-document>
                    </xsl:for-each>
                </xsl:if>
            </xsl:for-each>
        </xsl:if>
    </xsl:template>
    
    <!-- the view's empty body: the design system's blank state plus the one recovery action a view can
         offer. Shared by the list, grid and table view blocks - it was written out once in each of them,
         which is three places for one decision about what an empty view says. The action is conditional on
         a facet actually being selected, so an empty result set that no filter caused offers nothing to undo -->

    <xsl:template match="rdf:RDF" mode="ldh:ViewBlockBlank" use-when="system-property('xsl:product-name') eq 'SaxonJS'">
        <xsl:param name="container-id" as="xs:string?"/>
        <!-- the correlation id rides @data-view-id, never @id: id() looked it up as an element id, found
             nothing whatever the facets held, and the recovery action never rendered -->
        <xsl:variable name="container" select="ixsl:page()//*[@data-view-id = $container-id]" as="element()?"/>

        <xsl:apply-templates select="." mode="ldh:BlockBlank">
            <xsl:with-param name="action" as="item()*">
                <!-- with filters active the empty state is recoverable: the same control the toolbar's Clear-all carries -->
                <xsl:if test="$container//div[contains-token(@class, 'facet')][ldh:facet-filters(.)]">
                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm facet-clear-all">
                        <span class="msi outline sm" aria-hidden="true">filter_alt_off</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'clear-filters', ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:if>
            </xsl:with-param>
        </xsl:apply-templates>
    </xsl:template>

    <!-- block list -->

    <xsl:template match="rdf:RDF" mode="ldh:ListViewBlock" use-when="system-property('xsl:product-name') eq 'SaxonJS'">
        <xsl:param name="container-id" as="xs:string?"/>
        <xsl:param name="total-count" as="xs:integer?"/>
        <xsl:variable name="result-count" select="count(rdf:Description)" as="xs:integer"/>

        <xsl:choose>
            <xsl:when test="($total-count, $result-count)[1] = 0">
                <xsl:apply-templates select="." mode="ldh:ViewBlockBlank">
                    <xsl:with-param name="container-id" select="$container-id"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:otherwise>
                <ul class="ldh-list-block">
                    <xsl:apply-templates select="." mode="ac:List"/>
                </ul>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- override Web-Client's template to select the resources only: the list is a ul, which admits nothing but its li rows -->
    <xsl:template match="rdf:RDF" mode="ac:List">
        <xsl:apply-templates select="*" mode="#current"/>
    </xsl:template>

    <!-- a result renders as one row carrying its own label, description and type: a document is a
         document, not the thing it is about, which its own page shows. URI-named rows are the link to
         their document; blank-node rows render the same anatomy inert -->
    <xsl:template match="*[*][@rdf:about or @rdf:nodeID]" mode="ac:List" priority="0.8">
        <xsl:param name="service" as="element()?" tunnel="yes"/>

        <li>
            <xsl:element name="{if (@rdf:about) then 'a' else 'div'}" namespace="http://www.w3.org/1999/xhtml">
                <xsl:attribute name="class" select="'row'"/>
                <xsl:if test="@rdf:about">
                    <xsl:attribute name="href" select="ldh:resource-href(xs:anyURI(@rdf:about), (), $service)"/>
                    <xsl:attribute name="title" select="@rdf:about"/>
                </xsl:if>

                <span class="ic">
                    <span class="msi sm" aria-hidden="true">
                        <xsl:value-of select="ldh:class-icon(., 'description')"/>
                    </span>
                </span>
                <!-- the unclassed span is the grid cell: title and description stack inside it -->
                <span>
                    <span class="ti">
                        <xsl:apply-templates select="." mode="ac:label"/>
                    </span>
                    <xsl:where-populated>
                        <span class="desc">
                            <xsl:apply-templates select="." mode="ac:description"/>
                        </span>
                    </xsl:where-populated>
                </span>

                <xsl:apply-templates select="." mode="ldh:ListRowTimestamp"/>
                <xsl:apply-templates select="." mode="ldh:ListRowType"/>
            </xsl:element>
        </li>
    </xsl:template>

    <!-- .ts cell: the latest of dct:created/dct:modified as a short date. The cell always renders,
         empty when undated - the row is a fixed four-track grid, and a missing cell would shift its
         neighbours into the wrong tracks -->
    <xsl:template match="*" mode="ldh:ListRowTimestamp">
        <span class="ts">
            <xsl:for-each select="ldh:latest-date-time(.)">
                <xsl:value-of select="format-date(xs:date(ldh:date-time(string(.))), '[D] [MNn] [Y]', ac:langs()[1], (), ())"/>
            </xsl:for-each>
        </span>
    </xsl:template>

    <!-- a document's .type cell stays empty: its icon already says item or container, and a document carries
         no type chip, as in the block header (ac:ResourceTypes) -->
    <xsl:template match="*[sioc:has_parent] | *[sioc:has_container]" mode="ldh:ListRowType" priority="1">
        <span class="type"/>
    </xsl:template>

    <!-- .type cell: the first type by label, rendered as the core type Tag through the single pill
         rule - linkless, because the row itself is the anchor -->
    <xsl:template match="*" mode="ldh:ListRowType">
        <span class="type">
            <xsl:for-each select="rdf:type/@rdf:resource">
                <xsl:sort select="ac:object-label(.)" order="ascending" lang="{ac:langs()[1]}"/>

                <xsl:if test="position() = 1">
                    <xsl:apply-templates select=".">
                        <xsl:with-param name="link" select="false()" tunnel="yes"/>
                    </xsl:apply-templates>
                </xsl:if>
            </xsl:for-each>
        </span>
    </xsl:template>

    <!-- grid -->

    <!-- override Web-Client's template to avoid sort by ac:label(); the design-system grid lays items out itself, so no row chunking -->
    <xsl:template match="rdf:RDF" mode="ac:Grid">
        <xsl:apply-templates select="*" mode="#current"/>
    </xsl:template>

    <!-- a result renders as one card carrying its own image, label and description. URI-named cards are the
         link to their document; blank-node cards render the same anatomy inert -->
    <xsl:template match="*[*][@rdf:about or @rdf:nodeID]" mode="ac:Grid" priority="0.8">
        <xsl:param name="service" as="element()?" tunnel="yes"/>
        <xsl:variable name="pos" select="position()" as="xs:integer"/>

        <li>
            <xsl:element name="{if (@rdf:about) then 'a' else 'div'}" namespace="http://www.w3.org/1999/xhtml">
                <xsl:attribute name="class" select="'card'"/>
                <xsl:if test="@rdf:about">
                    <xsl:attribute name="href" select="ldh:resource-href(xs:anyURI(@rdf:about), (), $service)"/>
                    <xsl:attribute name="title" select="@rdf:about"/>
                </xsl:if>

                <xsl:choose>
                    <xsl:when test="ac:image(.)">
                        <div class="img">
                            <img src="{ac:image(.)[1]}" alt="{ac:label(.)}"/>
                        </div>
                    </xsl:when>
                    <xsl:otherwise>
                        <div class="img {('img-sky', 'img-mint', 'img-peach', 'img-lavender', 'img-blush', 'img-sand')[($pos - 1) mod 6 + 1]}">
                            <span class="msi" aria-hidden="true">
                                <xsl:value-of select="ldh:class-icon(., 'description')"/>
                            </span>
                        </div>
                    </xsl:otherwise>
                </xsl:choose>
                <div class="card-body">
                    <span class="ti">
                        <xsl:apply-templates select="." mode="ac:label"/>
                    </span>

                    <xsl:where-populated>
                        <span class="meta">
                            <xsl:apply-templates select="." mode="ac:description"/>
                        </span>
                    </xsl:where-populated>
                </div>
                <!-- the design's hover action pin: a control inside the card anchor, so a span with its own click template.
                     A grid card is a result of the view's query, not the document the editor writes back to: the card is
                     one projection of a resource whose document may hold much more, and the view's own query decides
                     which resources appear at all. Editing is reached by following the card to that document, where the
                     whole resource and its authorization are in view, so the card offers no edit pin - to any agent,
                     however privileged. The list, table and grid renderers are all handed show-edit-button=false by
                     ldh:ViewModeChoice for the same reason. -->
                <xsl:if test="@rdf:about">
                    <span class="pin">
                        <span class="ldh-pin-ic pin-copy" role="button" tabindex="0" title="{ac:label(key('resources', 'copy-uri', ldh:translations()))}">
                            <span class="msi sm outline" aria-hidden="true">content_copy</span>
                        </span>
                    </span>
                </xsl:if>
            </xsl:element>
        </li>
    </xsl:template>

    <!-- card pin control: copy takes the resource URI to the clipboard and cancels the card anchor's own navigation -->
    <xsl:template match="a[contains-token(@class, 'card')]//span[contains-token(@class, 'pin-copy')]" mode="ixsl:onclick" priority="1">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="uri" select="ancestor::a[contains-token(@class, 'card')][1]/@title" as="xs:string"/>
        <xsl:sequence select="ixsl:call(ixsl:get(ixsl:get(ixsl:window(), 'navigator'), 'clipboard'), 'writeText', [ $uri ])[current-date() lt xs:date('2000-01-01')]"/>
    </xsl:template>

    <xsl:template match="rdf:RDF" mode="ldh:GridViewBlock" use-when="system-property('xsl:product-name') eq 'SaxonJS'">
        <xsl:param name="container-id" as="xs:string?"/>
        <xsl:param name="total-count" as="xs:integer?"/>
        <xsl:variable name="result-count" select="count(rdf:Description)" as="xs:integer"/>

        <xsl:choose>
            <xsl:when test="($total-count, $result-count)[1] = 0">
                <xsl:apply-templates select="." mode="ldh:ViewBlockBlank">
                    <xsl:with-param name="container-id" select="$container-id"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:otherwise>
                <ul class="ldh-grid-block">
                    <xsl:apply-templates select="." mode="ac:Grid"/>
                </ul>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- table -->

    <xsl:template match="rdf:RDF" mode="ldh:TableViewBlock" use-when="system-property('xsl:product-name') eq 'SaxonJS'">
        <xsl:param name="container-id" as="xs:string?"/>
        <xsl:param name="total-count" as="xs:integer?"/>
        <xsl:variable name="result-count" select="count(rdf:Description)" as="xs:integer"/>

        <xsl:choose>
            <xsl:when test="($total-count, $result-count)[1] = 0">
                <xsl:apply-templates select="." mode="ldh:ViewBlockBlank">
                    <xsl:with-param name="container-id" select="$container-id"/>
                </xsl:apply-templates>
            </xsl:when>
            <xsl:otherwise>
                <xsl:apply-templates select="." mode="ac:ResultsTable"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- a result set's table: its rows, as the results table draws them -->
    <xsl:template match="srx:sparql" mode="ldh:TableViewBlock" use-when="system-property('xsl:product-name') eq 'SaxonJS'">
        <xsl:apply-templates select="." mode="ac:ResultsTable"/>
    </xsl:template>

    <!-- sortable column header: in view tables the column's predicate reverse-maps to a SELECT variable via $var-predicates, so the th carries the var name for the onclick sort. Columns outside the query's BGP (and non-view tables, where no $var-predicates is tunneled) fall through to the plain th -->
    <xsl:template match="*[@rdf:about or @rdf:nodeID]/*" mode="ac:ResultsTableHeaderCell">
        <xsl:param name="var-predicates" as="map(xs:string, xs:anyURI*)?" tunnel="yes"/>
        <xsl:param name="order-by-var-name" as="xs:string?" tunnel="yes"/>
        <xsl:param name="order-by-desc" as="xs:boolean?" tunnel="yes"/>
        <xsl:variable name="predicate" select="concat(namespace-uri(), local-name())" as="xs:string"/>
        <xsl:variable name="var-name" select="if (exists($var-predicates)) then sort(map:keys($var-predicates))[$predicate = $var-predicates(.)][1] else ()" as="xs:string?"/>

        <xsl:choose>
            <xsl:when test="exists($var-name)">
                <th scope="col" class="sortable" data-var-name="{$var-name}">
                    <xsl:if test="$var-name = $order-by-var-name">
                        <xsl:attribute name="aria-sort" select="if ($order-by-desc) then 'descending' else 'ascending'"/>
                    </xsl:if>

                    <xsl:apply-templates select="."/>
                    <span class="msi sm sort-arrow" aria-hidden="true">
                        <xsl:value-of select="if ($var-name = $order-by-var-name and $order-by-desc) then 'arrow_downward' else 'arrow_upward'"/>
                    </span>
                </th>
            </xsl:when>
            <xsl:otherwise>
                <xsl:next-match/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- graph -->

    <xsl:template match="rdf:RDF" mode="ac:Graph">
        <xsl:param name="canvas-id" as="xs:string"/>

        <div id="{$canvas-id}" class="graph-3d-canvas"/>
    </xsl:template>
    
    <!-- parallax -->
    
    <!-- Loads the chips for the parallax row: the predicates linking the result set to the rest of
         the graph, both outgoing and incoming. Discovery asks the endpoint over the whole result
         set (LIMIT/OFFSET/ORDER stripped off the subquery) rather than reading the loaded page, so
         properties held only by resources on other pages are found too, and objects that are dead
         ends - never subjects themselves - are excluded by the query. -->
    <xsl:template name="ldh:ParallaxNav">
        <xsl:param name="properties-container-id" as="xs:string"/>
        <xsl:param name="empty-results" as="xs:boolean"/>
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="focus-var-name" as="xs:string"/>
        <xsl:param name="property-metadata" as="document-node()?"/>
        <xsl:param name="cache" as="item()"/>

        <!-- the chips container is emitted with the parallax row by ldh:RenderViewResults' initial markup -->
        <xsl:for-each select="id($properties-container-id, ixsl:page())">
            <!-- a SELECT * view has no named focus variable to pivot on -->
            <xsl:if test="not($empty-results) and $focus-var-name != ''">
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit"/>
                    </xsl:document>
                </xsl:variable>
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
                    </xsl:document>
                </xsl:variable>
                <!-- an ordered subquery has to be materialized in full and defeats the outer LIMIT -->
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$select-xml" mode="ldh:strip-order-by"/>
                    </xsl:document>
                </xsl:variable>
                <!-- deduplicate the focus resources before the property fan-out, unless the query aggregates (re-projecting a GROUP BY query onto a non-grouping variable is invalid SPARQL) -->
                <xsl:variable name="select-xml" as="document-node()">
                    <xsl:choose>
                        <xsl:when test="$select-xml/json:map/json:map[@key = 'solutionModifiers']/json:map[@key = 'group'] or $select-xml/json:map/json:array[@key = 'variables']/*[json:string[@key = 'subType'] = 'bind']">
                            <xsl:sequence select="$select-xml"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:document>
                                <xsl:apply-templates select="$select-xml" mode="ldh:replace-variables">
                                    <xsl:with-param name="var-names" select="$focus-var-name" tunnel="yes"/>
                                </xsl:apply-templates>
                            </xsl:document>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:variable>

                <!-- paging, sorting and mode switches re-render the view without changing the result set - only re-discover when the stripped query actually differs -->
                <xsl:variable name="parallax-key" select="serialize($select-xml)" as="xs:string"/>
                <xsl:if test="not(ixsl:contains($cache, 'parallax-key') and ixsl:get($cache, 'parallax-key') = $parallax-key)">
                    <ixsl:set-property name="parallax-key" select="$parallax-key" object="$cache"/>

                    <!-- clear chips from the previous result set, and the count that described them: a result
                         set with no pivots at all never reaches ldh:render-parallax-chips to overwrite it -->
                    <xsl:result-document href="?." method="ixsl:replace-content"/>

                    <xsl:for-each select="../summary/span[contains-token(@class, 'cnt')]">
                        <xsl:result-document href="?." method="ixsl:replace-content"/>
                    </xsl:for-each>

                    <xsl:variable name="suffix" select="ldh:fresh-var-suffix($select-xml/json:map, ('predicate', 'inverse', 'object', 'subject'))" as="xs:string"/>
                    <xsl:variable name="query-xml" as="document-node()">
                        <xsl:document>
                            <xsl:apply-templates select="$select-xml" mode="ldh:link-predicates">
                                <xsl:with-param name="suffix" select="$suffix" tunnel="yes"/>
                            </xsl:apply-templates>
                        </xsl:document>
                    </xsl:variable>
                    <xsl:variable name="query-json-string" select="xml-to-json($query-xml)" as="xs:string"/>
                    <xsl:variable name="query-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $query-json-string ])"/>
                    <xsl:variable name="query-string" select="ixsl:call($ldh:sparql-generator, 'generate', [ $query-json ])" as="xs:string"/>
                    <xsl:variable name="request-uri" select="ldh:href($endpoint, map{})" as="xs:anyURI"/>
                    <xsl:variable name="request" select="map{ 'method': 'POST', 'href': $request-uri, 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/sparql-results+xml' } }" as="map(*)"/>
                    <xsl:variable name="context" as="map(*)" select="
                      map{
                        'request': $request,
                        'container': .,
                        'predicate-var-name': 'predicate' || $suffix,
                        'inverse-var-name': 'inverse' || $suffix,
                        'property-metadata': $property-metadata
                      }"/>

                    <!-- discovery runs only while the pivot bar is open, so someone is waiting on it, and the bar
                         stays hidden until its first chip arrives: the cursor is all that says it is underway -->
                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <ixsl:promise select="ixsl:http-request($context('request')) =>
                        ixsl:then(ldh:rethread-response($context, ?)) =>
                        ixsl:then(ldh:handle-response#1) =>
                        ixsl:then(ldh:parallax-response#1) =>
                        ixsl:finally(ldh:reset-cursor#0)"
                        on-failure="ldh:promise-failure(., 'block-query-failed', ?)"/>
                </xsl:if>
            </xsl:if>
        </xsl:for-each>
    </xsl:template>

    <!-- A view under a collapsed pivot bar renders without discovering its chips (ldh:render-view), so opening
         the bar is what discovers them, from the result set the view last rendered. The block's own toggle runs
         first and stays ignorant of views; this rule only reads which bars it left open. A view that has not
         rendered yet has nothing cached to discover from, and discovers in ldh:render-view instead, where the
         bar is then found open. Toggling again does not re-query: ldh:ParallaxNav skips an unchanged result set -->
    <xsl:template match="div[contains-token(@class, 'block')]//button[contains-token(@class, 'tb-controls')]" mode="ixsl:onclick" priority="1">
        <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()"/>

        <xsl:next-match/>

        <xsl:for-each select="$block//div[contains-token(@class, 'ldh-pivot-bar')][not(contains-token(@class, 'is-collapsed'))]/div[contains-token(@class, 'ldh-pivot-pills')]">
            <xsl:variable name="cache" select="ldh:view-cache(.)" as="item()?"/>

            <xsl:if test="exists($cache) and ixsl:contains($cache, 'results') and ixsl:contains($cache, 'focus-var-name')">
                <xsl:call-template name="ldh:ParallaxNav">
                    <xsl:with-param name="empty-results" select="empty(ixsl:get($cache, 'results')/rdf:RDF/*)"/>
                    <xsl:with-param name="select-xml" select="ixsl:get($cache, 'select-xml')"/>
                    <xsl:with-param name="endpoint" select="ixsl:get($cache, 'endpoint')"/>
                    <xsl:with-param name="focus-var-name" select="ixsl:get($cache, 'focus-var-name')"/>
                    <xsl:with-param name="property-metadata" select="if (ixsl:contains($cache, 'property-metadata')) then ixsl:get($cache, 'property-metadata') else ()"/>
                    <xsl:with-param name="cache" select="$cache"/>
                    <xsl:with-param name="properties-container-id" select="@id"/>
                </xsl:call-template>
            </xsl:if>
        </xsl:for-each>
    </xsl:template>

    <!-- resolves the view's client-side cache entry: block-hosted views are keyed by the host block's @about, modal-hosted views (geo/latest/search/class instances) by the container's @id -->
    <xsl:function name="ldh:view-cache" as="item()">
        <xsl:param name="container" as="element()"/>

        <xsl:variable name="key" select="($container/ancestor::div[@about][contains-token(@class, 'block')][1]/@about, $container/@id)[1]" as="xs:string"/>
        <xsl:sequence select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $key || '`')"/>
    </xsl:function>

    <!-- EVENT LISTENERS -->

    <!-- create view onclick: inserts a row form for a new view block after the query block, bound to the same
         query resource. Its chart counterpart is the btn-create-chart handler in chart.xsl; both hand off to
         ldh:CreateBlock (client/block.xsl), which is the document-level create-instance chain. Unlike the
         chart, a view has no presentation settings to read off the results, so the query is all it carries. -->

    <xsl:template match="div[contains-token(@class, 'block')][@about]//button[contains-token(@class, 'btn-create-view')]" mode="ixsl:onclick">
        <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'block')][@about][1]" as="element()"/>
        <xsl:variable name="for-class" select="xs:anyURI('&ldh;View')" as="xs:anyURI"/>

        <xsl:call-template name="ldh:CreateBlock">
            <xsl:with-param name="block" select="$block"/>
            <xsl:with-param name="for-class" select="$for-class"/>
            <xsl:with-param name="properties" as="element()*">
                <spin:query rdf:resource="{$block/@about}"/>
            </xsl:with-param>
        </xsl:call-template>
    </xsl:template>

    <!-- View pagination - previous page (generic handler for all Views) -->
    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'ldh-pager')]//button[contains-token(@class, 'pager-prev')]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ViewPage">
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="direction" select="'previous'"/>
            </xsl:call-template>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- View pagination - next page (generic handler for all Views) -->
    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'ldh-pager')]//button[contains-token(@class, 'pager-next')]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ViewPage">
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="direction" select="'next'"/>
            </xsl:call-template>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- View page size - rows per page (generic handler for all Views) -->
    <xsl:template match="div[@typeof = '&ldh;View']//select[contains-token(@class, 'pager-size')]" mode="ixsl:onchange">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="limit" select="xs:integer(ixsl:get(., 'value'))" as="xs:integer"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ViewLimit">
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="limit" select="$limit"/>
            </xsl:call-template>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- keeps the toolbar sort controls in agreement with the query state, whichever control drove the
         change (key pick, direction toggle, column-header sort): the popover highlights the chosen key,
         the trigger names it, and the direction slot re-renders -->
    <xsl:template match="div[@typeof = '&ldh;View']" mode="ldh:SortControlsState">
        <xsl:param name="var-name" as="xs:string?"/>
        <xsl:param name="desc" as="xs:boolean"/>

        <xsl:for-each select=".//div[contains-token(@class, 'sort-facet')]">
            <xsl:for-each select=".//button[contains-token(@class, 'sort-opt')]">
                <xsl:variable name="on" select="string(@data-var-name) = $var-name" as="xs:boolean"/>

                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-on', $on)"/>
                <ixsl:set-attribute name="aria-checked" select="if ($on) then 'true' else 'false'" object="."/>
                <xsl:choose>
                    <xsl:when test="$on and not(span[contains-token(@class, 'tick')])">
                        <xsl:result-document href="?." method="ixsl:append-content">
                            <span class="msi sm tick" aria-hidden="true">check</span>
                        </xsl:result-document>
                    </xsl:when>
                    <xsl:when test="not($on)">
                        <xsl:for-each select="span[contains-token(@class, 'tick')]">
                            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
                        </xsl:for-each>
                    </xsl:when>
                    <xsl:otherwise/>
                </xsl:choose>
            </xsl:for-each>

            <xsl:variable name="on-label" select=".//button[contains-token(@class, 'sort-opt')][string(@data-var-name) = $var-name]/span[contains-token(@class, 'nm')]/string()" as="xs:string?"/>
            <xsl:for-each select="button[contains-token(@class, 'sort-key')]/span[contains-token(@class, 'val')]">
                <xsl:result-document href="?." method="ixsl:replace-content">
                    <xsl:choose>
                        <xsl:when test="exists($on-label)">
                            <xsl:value-of select="$on-label"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:apply-templates select="key('resources', 'none', ldh:translations())" mode="ac:label"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:for-each>

        <xsl:for-each select=".//span[contains-token(@class, 'sort-dir-slot')]">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <xsl:call-template name="ldh:SortDirectionPill">
                    <xsl:with-param name="desc" select="$desc"/>
                </xsl:call-template>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:template>

    <!-- sort-key trigger: its popover is pre-rendered, so this runs only the open/close lifecycle -
         the generic facet-pill handler this button would otherwise match also loads facet values off
         hidden inputs the sort pill does not carry -->
    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'sort-facet')]/button[contains-token(@class, 'sort-key')]" mode="ixsl:onclick" priority="1">
        <xsl:variable name="facet-container" select="parent::div[contains-token(@class, 'facet')]" as="element()"/>

        <!-- one popover at a time: any other facet's open list yields to this one -->
        <xsl:apply-templates select="$facet-container/../div[contains-token(@class, 'facet')][contains-token(@class, 'is-open')][not(. is $facet-container)]/div[contains-token(@class, 'facet-pop')]" mode="ldh:CloseFacetPopover"/>

        <!-- visibility is the is-open state alone (ldh.css shows the popover off it) -->
        <xsl:variable name="open" select="not(contains-token($facet-container/@class, 'is-open'))" as="xs:boolean"/>
        <ixsl:set-attribute name="class" select="ldh:set-token($facet-container/@class, 'is-open', $open)" object="$facet-container"/>
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', $open)"/>
        <ixsl:set-property name="ariaExpanded" select="if ($open) then 'true' else 'false'" object="."/>
    </xsl:template>

    <!-- View sort-key option handler (generic handler for all Views): single-selection, so a pick also
         closes the popover. Priority outranks the facet opt handler this button would otherwise match -->
    <xsl:template match="div[@typeof = '&ldh;View']//button[contains-token(@class, 'sort-opt')]" mode="ixsl:onclick" priority="1">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="var-name" select="string(@data-var-name)" as="xs:string?"/>

        <xsl:apply-templates select="ancestor::div[contains-token(@class, 'facet-pop')][1]" mode="ldh:CloseFacetPopover"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ViewOrder">
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="var-name" select="$var-name"/>
            </xsl:call-template>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:apply-templates select="$container" mode="ldh:SortControlsState">
            <xsl:with-param name="var-name" select="$var-name"/>
            <xsl:with-param name="desc" select="boolean(ldh:order-desc($select-xml/json:map, 1))"/>
        </xsl:apply-templates>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- View sort-direction handler (generic handler for all Views) -->
    <xsl:template match="div[@typeof = '&ldh;View']//button[contains-token(@class, 'sort-dir')]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="desc" select="contains-token(@class, 'is-desc')" as="xs:boolean"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ViewOrderDirection">
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="desc" select="$desc"/>
            </xsl:call-template>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:apply-templates select="$container" mode="ldh:SortControlsState">
            <xsl:with-param name="var-name" select="ldh:order-var-name($select-xml/json:map, 1)"/>
            <xsl:with-param name="desc" select="not($desc)"/>
        </xsl:apply-templates>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>

        <!-- toggle the arrow direction -->
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'btn-order-by-desc', not(contains-token(@class, 'btn-order-by-desc')))"/>
    </xsl:template>

    <!-- View sortable column header handler (generic handler for all Views): the active column toggles direction, any other column becomes the sort key -->
    <xsl:template match="div[@typeof = '&ldh;View']//th[contains-token(@class, 'sortable')]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="var-name" select="@data-var-name" as="xs:string"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>
        <xsl:variable name="order-by-var-name" select="ldh:order-var-name($select-xml/json:map, 1)" as="xs:string?"/>
        <xsl:variable name="desc" select="boolean(ldh:order-desc($select-xml/json:map, 1))" as="xs:boolean"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:choose>
                <xsl:when test="$var-name = $order-by-var-name">
                    <xsl:call-template name="ldh:ViewOrderDirection">
                        <xsl:with-param name="select-xml" select="$select-xml"/>
                        <xsl:with-param name="desc" select="$desc"/>
                    </xsl:call-template>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:call-template name="ldh:ViewOrder">
                        <xsl:with-param name="select-xml" select="$select-xml"/>
                        <xsl:with-param name="var-name" select="$var-name"/>
                    </xsl:call-template>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <!-- keep the toolbar sort controls in agreement with the column-driven state -->
        <xsl:variable name="new-desc" select="boolean(ldh:order-desc($select-xml/json:map, 1))" as="xs:boolean"/>
        <xsl:apply-templates select="$container" mode="ldh:SortControlsState">
            <xsl:with-param name="var-name" select="$var-name"/>
            <xsl:with-param name="desc" select="$new-desc"/>
        </xsl:apply-templates>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- View mode handler (generic handler for all Views) -->
    <xsl:template match="div[@typeof = '&ldh;View']//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][not(contains-token(@class, 'is-active'))]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="active-class" select="tokenize(@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <!-- the pick dismisses the menu and the switcher re-renders around the mode just chosen, so the
             trigger's icon and label, the items' is-active, aria-checked and tick all move together. The
             class alone is not a cosmetic detail: every other view handler (pager, sort, facets, parallax)
             reads the active mode back off the item carrying it -->
        <xsl:for-each select="ancestor::*[contains-token(@class, 'ac-menu-anchor')][1]">
            <xsl:variable name="id" select="(*[contains-token(@class, 'drop-toggle')]/@id)[1]!string()" as="xs:string?"/>

            <xsl:apply-templates select="." mode="ldh:CloseMenu"/>

            <xsl:result-document href="?." method="ixsl:replace-content">
                <xsl:apply-templates select="key('resources', $active-mode, document(ac:document-uri('&ac;')))" mode="ldh:ViewModeSwitcher">
                    <xsl:with-param name="id" select="$id"/>
                </xsl:apply-templates>
            </xsl:result-document>
        </xsl:for-each>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- facet header onclick -->
    
    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'facet')]/button[contains-token(@class, 'facet-pill')]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="facet-container" select="parent::div[contains-token(@class, 'facet')]" as="element()"/>
        <xsl:variable name="subject-var-name" select="input[@name = 'subject']/@value" as="xs:string"/>
        <xsl:variable name="predicate" select="input[@name = 'predicate']/@value" as="xs:anyURI"/>
        <xsl:variable name="object-var-name" select="input[@name = 'object']/@value" as="xs:string"/>
        <!-- load facet values using the initial (not the current transformed) SELECT query, so that one facet's selection does not constrain another facet's value list -->
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ]) ])" as="xs:string"/>
        <xsl:variable name="select-xml" select="json-to-xml($select-json-string)" as="document-node()"/>
        <!-- TO-DO: can we get multiple BGPs here with the same ?s/p/?o ? -->
        <xsl:variable name="bgp-triples-map" select="ldh:subject-var-triples($select-xml/json:map, $subject-var-name)[json:map[@key = 'predicate']/json:string[@key = 'value'] = $predicate][json:map[@key = 'object'][json:string[@key = 'subType'] = 'variable']/json:string[@key = 'value'] = $object-var-name]" as="element()"/>

        <!-- opening one facet closes the others in the same toolbar -->
        <xsl:apply-templates select="$facet-container/../div[contains-token(@class, 'facet')][contains-token(@class, 'is-open')][not(. is $facet-container)]/div[contains-token(@class, 'facet-pop')]" mode="ldh:CloseFacetPopover"/>

        <!-- is the current facet loaded? -->
        <xsl:variable name="loaded" select="exists(following-sibling::div[contains-token(@class, 'facet-pop')])" as="xs:boolean"/>
        <xsl:choose>
            <!-- if not, load and render its values -->
            <xsl:when test="not($loaded)">
                <!-- open the popover immediately with a loading state; the response replaces it with the value list.
                     'is-open' elevates the host .ldh-block (app.css :has() rule) so the popover paints above subsequent blocks -->
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', true())"/>
                <ixsl:set-property name="ariaExpanded" select="'true'" object="."/>

                <xsl:for-each select="$facet-container">
                    <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', true())"/>
                    <xsl:result-document href="?." method="ixsl:append-content">
                        <div class="facet-pop" role="menu" aria-label="{string(button[contains-token(@class, 'facet-pill')]/span[contains-token(@class, 'pred')])}">
                            <div class="head">
                                <span class="pname">
                                    <xsl:value-of select="button[contains-token(@class, 'facet-pill')]/span[contains-token(@class, 'pred')]"/>
                                </span>
                                <button type="button" class="clear">
                                    <xsl:apply-templates select="key('resources', 'clear-facet', ldh:translations())" mode="ac:label"/>
                                </button>
                            </div>
                            <div class="facet-values">
                                <div class="facet-loading">
                                    <xsl:apply-templates select="." mode="ldh:ProgressBar">
                                        <xsl:with-param name="class" select="'ac-pbar ht-sm is-indeterminate'"/>
                                        <xsl:with-param name="width" select="()"/>
                                    </xsl:apply-templates>
                                </div>
                            </div>
                        </div>
                    </xsl:result-document>
                </xsl:for-each>

                <xsl:for-each select="$container">
                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <!-- the subject is a variable - trim the leading question mark -->
                    <xsl:variable name="subject-var-name" select="$bgp-triples-map/json:map[@key = 'subject']/json:string[@key = 'value']" as="xs:string"/>
                    <!-- predicate is a URI -->
                    <xsl:variable name="predicate" select="$bgp-triples-map/json:map[@key = 'predicate']/json:string[@key = 'value']" as="xs:anyURI"/>
                    <!-- the object is a variable - trim the leading question mark -->
                    <xsl:variable name="object-var-name" select="$bgp-triples-map/json:map[@key = 'object']/json:string[@key = 'value']" as="xs:string"/>
                    <!-- generate unique variable name for COUNT(?subject) -->
                    <xsl:variable name="count-var-name" select="'count' || $subject-var-name || generate-id()" as="xs:string"/>
                    <!-- generate unique variable name for ?label -->
                    <xsl:variable name="label-var-name" select="'label' || $object-var-name || generate-id()" as="xs:string"/>
                    <xsl:variable name="label-sample-var-name" select="$label-var-name || 'sample'" as="xs:string"/>
                    <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>

                    <!-- strip LIMIT and OFFSET from the query - we want facet counts for the entire dataset, not just the current page -->
                    <xsl:variable name="select-xml" as="document-node()">
                        <xsl:document>
                            <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit"/>
                        </xsl:document>
                    </xsl:variable>
                    <xsl:variable name="select-xml" as="document-node()">
                        <xsl:document>
                            <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset"/>
                        </xsl:document>
                    </xsl:variable>

                    <!-- generate the XML structure of a SPARQL query which is used to load facet values, their counts and labels -->
                    <xsl:variable name="select-xml" as="document-node()">
                        <xsl:document>
                            <xsl:apply-templates select="$select-xml" mode="ldh:bgp-value-counts">
                                <xsl:with-param name="bgp-triples-map" select="$bgp-triples-map" tunnel="yes"/>
                                <xsl:with-param name="subject-var-name" select="$subject-var-name" tunnel="yes"/>
                                <xsl:with-param name="object-var-name" select="$object-var-name" tunnel="yes"/>
                                <xsl:with-param name="count-var-name" select="$count-var-name" tunnel="yes"/>
                                <xsl:with-param name="label-var-name" select="$label-var-name" tunnel="yes"/>
                                <xsl:with-param name="label-sample-var-name" select="$label-sample-var-name" tunnel="yes"/>
                            </xsl:apply-templates>
                        </xsl:document>
                    </xsl:variable>
                    <xsl:variable name="select-json-string" select="xml-to-json($select-xml)" as="xs:string"/>
                    <xsl:variable name="select-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $select-json-string ])"/>
                    <xsl:variable name="query-string" select="ixsl:call($ldh:sparql-generator, 'generate', [ $select-json ])" as="xs:string"/>
                    <xsl:variable name="request-uri" select="ldh:href($endpoint, map{})" as="xs:anyURI"/>
                    <xsl:variable name="request" select="map{ 'method': 'POST', 'href': $request-uri, 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/sparql-results+xml' } }" as="map(*)"/>
                    <xsl:variable name="context" as="map(*)" select="
                      map{
                        'request': $request,
                        'container': $facet-container,
                        'predicate': $predicate,
                        'object-var-name': $object-var-name,
                        'count-var-name': $count-var-name,
                        'label-sample-var-name': $label-sample-var-name
                      }"/>

                    <ixsl:promise select="ixsl:http-request($context('request')) =>
                        ixsl:then(ldh:rethread-response($context, ?)) =>
                        ixsl:then(ldh:handle-response#1) =>
                        ixsl:then(ldh:facet-value-response#1) =>
                        ixsl:finally(ldh:reset-cursor#0)"
                        on-failure="ldh:promise-failure($facet-container, 'block-values-failed', ?)"/>
                </xsl:for-each>
            </xsl:when>
            <xsl:otherwise>
                <!-- visibility is the is-open state alone (ldh.css shows the popover off it) -->
                <xsl:variable name="open" select="not(contains-token($facet-container/@class, 'is-open'))" as="xs:boolean"/>
                <ixsl:set-attribute name="class" select="ldh:set-token($facet-container/@class, 'is-open', $open)" object="$facet-container"/>
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', $open)"/>
                <ixsl:set-property name="ariaExpanded" select="if ($open) then 'true' else 'false'" object="."/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>
    
    <!-- closes a facet popover: hides the value list, drops the container's 'is-open' state and resets its pill's caret -->

    <xsl:template match="div[contains-token(@class, 'facet-pop')]" mode="ldh:CloseFacetPopover">
        <ixsl:set-attribute name="class" select="ldh:set-token(../@class, 'is-open', false())" object=".."/>
        <xsl:for-each select="preceding-sibling::button[contains-token(@class, 'facet-pill')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>
            <ixsl:set-property name="ariaExpanded" select="'false'" object="."/>
        </xsl:for-each>
    </xsl:template>

    <!-- clicks that no other handler claims bubble up to body: dismiss any open facet and block links popovers.
         Drop-downs are not dismissed here - the pointerdown rule in client.xsl reaches every press, including
         the ones a specific handler takes, so this rule never saw a case it had left to close -->

    <xsl:template match="body" mode="ixsl:onclick">
        <xsl:apply-templates select="ixsl:page()//div[contains-token(@class, 'facet')][contains-token(@class, 'is-open')]/div[contains-token(@class, 'facet-pop')]" mode="ldh:CloseFacetPopover"/>
        <xsl:apply-templates select="ixsl:page()//div[contains-token(@class, 'links-nav')][contains-token(@class, 'is-open')]" mode="ldh:CloseLinksPopover"/>
    </xsl:template>

    <!-- clicks inside the popover that no option or control claims stop here instead of bubbling to
         body and dismissing it -->

    <xsl:template match="div[contains-token(@class, 'facet')]/div[contains-token(@class, 'facet-pop')]" mode="ixsl:onclick"/>

    <!-- the pill's summary of its facet's selection: 'Any' with nothing picked, the value's own label
         for a single pick, a count otherwise. The pill also carries the selection as 'is-active' -->

    <xsl:template match="div[contains-token(@class, 'facet')]" mode="ldh:UpdateFacetPill">
        <xsl:param name="selected" select="child::div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]/button[contains-token(@class, 'opt')][contains-token(@class, 'is-on')]" as="element()*"/>
        <!-- what the pill says the facet holds, when that is not a pick of its values (a text facet's text) -->
        <xsl:param name="summary" as="xs:string?"/>
        <xsl:variable name="active" select="exists($selected) or exists($summary)" as="xs:boolean"/>

        <xsl:for-each select="button[contains-token(@class, 'facet-pill')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', $active)"/>

            <xsl:for-each select="span[contains-token(@class, 'val')]">
                <xsl:result-document href="?." method="ixsl:replace-content">
                    <xsl:choose>
                        <xsl:when test="exists($summary)">
                            <xsl:value-of select="$summary"/>
                        </xsl:when>
                        <xsl:when test="empty($selected)">
                            <xsl:apply-templates select="key('resources', 'facet-any', ldh:translations())" mode="ac:label"/>
                        </xsl:when>
                        <xsl:when test="count($selected) eq 1">
                            <xsl:value-of select="$selected/span[contains-token(@class, 'nm')]"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:value-of select="count($selected)"/>
                            <xsl:text> </xsl:text>
                            <xsl:apply-templates select="key('resources', 'facet-selected', ldh:translations())" mode="ac:label"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:result-document>
            </xsl:for-each>

            <!-- with a selection the caret yields to the design's inline clear; the x is a span control
                 inside the pill button, so its own click template intercepts before the pill's -->
            <xsl:for-each select="(span[contains-token(@class, 'caret')], span[contains-token(@class, 'x')])[1]">
                <xsl:result-document href="?." method="ixsl:replace-element">
                    <xsl:choose>
                        <xsl:when test="$active">
                            <span class="x" role="button" tabindex="0" aria-label="{ac:label(key('resources', 'clear-facet', ldh:translations()))} {string(../span[contains-token(@class, 'pred')])}">
                                <span class="msi sm" aria-hidden="true">close</span>
                            </span>
                        </xsl:when>
                        <xsl:otherwise>
                            <span class="msi sm caret" aria-hidden="true">expand_more</span>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:for-each>
    </xsl:template>

    <!-- a text facet's pill says the text it matches -->
    <xsl:template match="div[contains-token(@class, 'facet')][div[contains-token(@class, 'facet-pop')]//input[@name = 'contains']]" mode="ldh:UpdateFacetPill" priority="1">
        <xsl:next-match>
            <xsl:with-param name="selected" select="()"/>
            <xsl:with-param name="summary" select="ldh:facet-text(.)"/>
        </xsl:next-match>
    </xsl:template>

    <!-- a facet set back to filtering nothing: its options off, its text gone -->
    <xsl:template match="div[contains-token(@class, 'facet')]" mode="ldh:ResetFacet">
        <xsl:for-each select=".//button[contains-token(@class, 'opt')][contains-token(@class, 'is-on')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-on', false())"/>
            <ixsl:set-property name="ariaChecked" select="'false'" object="."/>
        </xsl:for-each>
        <xsl:for-each select=".//input[@name = 'contains']">
            <ixsl:set-property name="value" select="''" object="."/>
            <ixsl:set-attribute name="value" select="''"/>
        </xsl:for-each>
    </xsl:template>

    <!-- clearing a facet is the same rebuild as unchecking its last value, so both reach ldh:FilterFacet -->

    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'head')]/button[contains-token(@class, 'clear')]" mode="ixsl:onclick">
        <xsl:variable name="facet" select="ancestor::div[contains-token(@class, 'facet')][1]" as="element()"/>

        <xsl:apply-templates select="$facet" mode="ldh:ResetFacet"/>
        <xsl:apply-templates select="$facet" mode="ldh:FilterFacet"/>
    </xsl:template>

    <!-- the pill's inline clear (the x that replaces the caret while values are picked): the same
         rebuild as the popover's Clear -->
    <xsl:template match="div[@typeof = '&ldh;View']//button[contains-token(@class, 'facet-pill')]/span[contains-token(@class, 'x')]" mode="ixsl:onclick" priority="1">
        <xsl:variable name="facet" select="ancestor::div[contains-token(@class, 'facet')][1]" as="element()"/>

        <xsl:apply-templates select="$facet" mode="ldh:ResetFacet"/>
        <xsl:apply-templates select="$facet" mode="ldh:FilterFacet"/>
    </xsl:template>

    <!-- Clear all: every facet's selection goes and one rebuild re-filters from the (now empty) state.
         Also reached from the blank state's recovery action, which carries the same class -->
    <xsl:template match="div[@typeof = '&ldh;View']//button[contains-token(@class, 'facet-clear-all')]" mode="ixsl:onclick">
        <xsl:variable name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:variable name="facets" select="$container//div[contains-token(@class, 'facet')][ldh:facet-filters(.)]" as="element()*"/>

        <xsl:apply-templates select="$facets" mode="ldh:ResetFacet"/>
        <xsl:apply-templates select="$facets" mode="ldh:UpdateFacetPill"/>
        <xsl:apply-templates select="$facets[1]" mode="ldh:FilterFacet"/>
    </xsl:template>

    <!-- facet value picked: the option carries its own selected state, so the click toggles it and the
         facet is re-filtered from whatever is on. Picking does not dismiss the popover - several values
         of one predicate are meant to be picked in one pass -->

    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'facet-values')]/button[contains-token(@class, 'opt')]" mode="ixsl:onclick">
        <xsl:variable name="on" select="not(contains-token(@class, 'is-on'))" as="xs:boolean"/>

        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-on', $on)"/>
        <ixsl:set-property name="ariaChecked" select="if ($on) then 'true' else 'false'" object="."/>

        <xsl:apply-templates select="ancestor::div[contains-token(@class, 'facet')][1]" mode="ldh:FilterFacet"/>
    </xsl:template>

    <xsl:template match="div[contains-token(@class, 'facet')]" mode="ldh:FilterFacet">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:param name="var-name" select="button[contains-token(@class, 'facet-pill')]/input[@name = 'object']/@value" as="xs:string"/>
        <!-- the view's query with this facet's filter put in its place: the values of the options that are on, unless the
             facet filters some other way -->
        <xsl:param name="select-xml" as="document-node()">
            <!-- collect the values/types/datatypes/languages of the options that are on and build an array of maps -->
            <xsl:variable name="options" select="child::div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]/button[contains-token(@class, 'opt')][contains-token(@class, 'is-on')]" as="element()*"/>
            <xsl:variable name="values" select="array { for $option in $options return map { 'value' : string($option/@data-value), 'type': string($option/@data-type), 'datatype': string($option/@data-datatype), 'lang': string($option/@data-lang) } }" as="array(map(xs:string, xs:string))"/>

            <xsl:call-template name="ldh:ViewFilter">
                <xsl:with-param name="select-xml" select="ixsl:get($cache, 'select-xml')"/>
                <xsl:with-param name="var-name" select="$var-name"/>
                <xsl:with-param name="values" select="$values"/>
            </xsl:call-template>
        </xsl:param>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

        <xsl:apply-templates select="." mode="ldh:UpdateFacetPill"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <!-- store the transformed query XML -->
        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- a text facet filters by the text it holds -->
    <xsl:template match="div[contains-token(@class, 'facet')][div[contains-token(@class, 'facet-pop')]//input[@name = 'contains']]" mode="ldh:FilterFacet" priority="1">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="var-name" select="button[contains-token(@class, 'facet-pill')]/input[@name = 'object']/@value" as="xs:string"/>

        <xsl:next-match>
            <xsl:with-param name="container" select="$container"/>
            <xsl:with-param name="cache" select="$cache"/>
            <xsl:with-param name="var-name" select="$var-name"/>
            <xsl:with-param name="select-xml" as="document-node()">
                <xsl:call-template name="ldh:ViewFilterText">
                    <xsl:with-param name="select-xml" select="ixsl:get($cache, 'select-xml')"/>
                    <xsl:with-param name="var-name" select="$var-name"/>
                    <xsl:with-param name="text" select="ldh:facet-text(.)"/>
                </xsl:call-template>
            </xsl:with-param>
        </xsl:next-match>
    </xsl:template>

    <!-- facet text entered (Enter, or leaving the field): kept on @value, where the facet's state is read back from, and
         the view re-filtered. Text the facet already holds asks for nothing -->
    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'facet')]/div[contains-token(@class, 'facet-pop')]//input[@name = 'contains']" mode="ixsl:onchange">
        <xsl:variable name="text" select="replace(ixsl:get(., 'value'), '^\s+|\s+$', '')" as="xs:string"/>

        <xsl:if test="$text ne string(@value)">
            <ixsl:set-attribute name="value" select="$text"/>

            <xsl:apply-templates select="ancestor::div[contains-token(@class, 'facet')][1]" mode="ldh:FilterFacet"/>
        </xsl:if>
    </xsl:template>

    <!-- parallax onclick -->

    <xsl:template match="div[@typeof = '&ldh;View']//div[contains-token(@class, 'ldh-pivot-bar')]//button[contains-token(@class, 'ldh-pivot-pill')]" mode="ixsl:onclick">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>
        <xsl:variable name="predicate" select="input/@value" as="xs:anyURI"/>
        <xsl:variable name="label" select="string(span[contains-token(@class, 'lbl')])" as="xs:string"/>
        <xsl:variable name="inverse" select="@data-dir = 'in'" as="xs:boolean"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ViewParallax">
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="predicate" select="$predicate"/>
                <xsl:with-param name="inverse" select="$inverse"/>
            </xsl:call-template>
        </xsl:variable>

        <!-- store the transformed query XML -->
        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <!-- record the applied step and re-render the toolbar's step chips -->
        <xsl:variable name="steps-json" select="if (ixsl:contains($cache, 'parallax-steps')) then string(ixsl:get($cache, 'parallax-steps')) else '[]'" as="xs:string"/>
        <xsl:variable name="steps" select="array:append(parse-json($steps-json), map{ 'predicate': string($predicate), 'label': $label, 'inverse': $inverse })" as="array(*)"/>
        <ixsl:set-property name="parallax-steps" select="serialize($steps, map{ 'method': 'json' })" object="$cache"/>
        <xsl:apply-templates select="$container" mode="ldh:RenderParallaxSteps">
            <xsl:with-param name="steps" select="$steps"/>
        </xsl:apply-templates>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- The view's status line, restating what a collapsed toolbar has stopped showing. It reads the
         toolbar rather than the query: the facet pills and the step chips have just been rendered from
         that state and carry their labels resolved, so reading them back is what keeps the line and the
         pills incapable of disagreeing - and costs no second label lookup. Both chip kinds are
         .facet-pill with .pred and .val, which is why one loop serves them. The count is NOT touched
         here; it has its own element and its own writer. -->
    <xsl:template name="ldh:ViewStatus">
        <xsl:param name="container" as="element()"/>

        <xsl:variable name="toolbar" select="($container//div[contains-token(@class, 'ldh-view-toolbar')])[1]" as="element()?"/>
        <xsl:variable name="applied-slot" select="($container/ancestor::div[contains-token(@class, 'block')][1]/div[contains-token(@class, 'ldh-block-head')]//span[contains-token(@class, 'ldh-view-applied')])[1]" as="element()?"/>
        <xsl:variable name="chips" select="$toolbar/div[contains-token(@class, 'left')]//button[contains-token(@class, 'facet-pill')][contains-token(@class, 'is-active') or contains-token(@class, 'parallax-step')]" as="element()*"/>

        <xsl:for-each select="$applied-slot">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <xsl:if test="exists($chips)">
                    <xsl:text> &#183; </xsl:text>
                    <xsl:apply-templates select="key('resources', 'filtered-by', ldh:translations())" mode="ac:label"/>
                    <xsl:text> </xsl:text>

                    <xsl:for-each select="$chips">
                        <xsl:if test="position() gt 1">
                            <xsl:text>, </xsl:text>
                        </xsl:if>

                        <b>
                            <xsl:value-of select="span[contains-token(@class, 'pred')]"/>
                        </b>
                        <xsl:text> </xsl:text>
                        <xsl:value-of select="span[contains-token(@class, 'val')]"/>
                    </xsl:for-each>
                </xsl:if>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:template>

    <!-- applied parallax steps render as removable chips in the toolbar, next to the facet pills -->

    <xsl:template match="*" mode="ldh:RenderParallaxSteps">
        <xsl:param name="steps" as="array(*)"/>

        <xsl:for-each select="descendant::span[contains-token(@class, 'parallax-steps')][1]">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <xsl:for-each select="1 to array:size($steps)">
                    <xsl:variable name="step" select="array:get($steps, .)" as="map(*)"/>
                    <xsl:variable name="inverse" select="($step('inverse'), false())[1]" as="xs:boolean"/>

                    <button type="button" class="facet-pill parallax-step" title="{$step('predicate')}">
                        <input name="ou" type="hidden" value="{$step('predicate')}"/>
                        <!-- the arrow is what distinguishes a step taken backwards from the same predicate followed forwards -->
                        <span class="msi xs" aria-hidden="true">
                            <xsl:value-of select="if ($inverse) then 'arrow_back' else 'arrow_forward'"/>
                        </span>
                        <span class="pred">
                            <xsl:apply-templates select="key('resources', if ($inverse) then 'via-incoming' else 'via', ldh:translations())" mode="ac:label"/>
                        </span>
                        <span class="val">
                            <xsl:value-of select="$step('label')"/>
                        </span>
                        <span class="x">
                            <span class="msi xs" aria-hidden="true">close</span>
                        </span>
                    </button>
                </xsl:for-each>
            </xsl:result-document>
        </xsl:for-each>

        <!-- the chips change on the click, ahead of the re-query that will refresh the line again;
             without this the status line lags one interaction behind while the results are in flight -->
        <xsl:call-template name="ldh:ViewStatus">
            <xsl:with-param name="container" select="."/>
        </xsl:call-template>
    </xsl:template>

    <!-- removing an applied step rewinds the view: the query is rebuilt from the initial SELECT string and the steps before the removed one are replayed -->

    <xsl:template match="div[@typeof = '&ldh;View']//span[contains-token(@class, 'parallax-steps')]/button[contains-token(@class, 'parallax-step')]" mode="ixsl:onclick">
        <xsl:apply-templates select="." mode="ldh:RemoveParallaxStep"/>
    </xsl:template>

    <!-- the chip's x removes the same step as a click on the chip body. It has to claim the event before the
         facet pill's inline clear, which the chip matches too (it carries 'facet-pill') but cannot serve: that
         handler binds the div.facet the pill sits in, and a step chip has no facet ancestor -->

    <xsl:template match="div[@typeof = '&ldh;View']//span[contains-token(@class, 'parallax-steps')]/button[contains-token(@class, 'parallax-step')]/span[contains-token(@class, 'x')]" mode="ixsl:onclick" priority="2">
        <xsl:apply-templates select="parent::button" mode="ldh:RemoveParallaxStep"/>
    </xsl:template>

    <xsl:template match="div[@typeof = '&ldh;View']//span[contains-token(@class, 'parallax-steps')]/button[contains-token(@class, 'parallax-step')]" mode="ldh:RemoveParallaxStep">
        <xsl:param name="container" select="ancestor::div[@typeof = '&ldh;View'][1]" as="element()"/>
        <xsl:param name="cache" select="ldh:view-cache($container)" as="item()"/>
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
        <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>
        <xsl:variable name="position" select="count(preceding-sibling::button[contains-token(@class, 'parallax-step')]) + 1" as="xs:integer"/>
        <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
        <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
        <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
        <xsl:variable name="steps" select="parse-json(string(ixsl:get($cache, 'parallax-steps')))" as="array(*)"/>
        <xsl:variable name="kept" select="array:subarray($steps, 1, $position - 1)" as="array(*)"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <!-- rebuild the initial query XML from the cached SELECT string -->
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ]) ])" as="xs:string"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:call-template name="ldh:ReplayParallaxSteps">
                <xsl:with-param name="select-xml" select="json-to-xml($select-json-string)"/>
                <xsl:with-param name="steps" select="$kept"/>
            </xsl:call-template>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>
        <ixsl:set-property name="parallax-steps" select="serialize($kept, map{ 'method': 'json' })" object="$cache"/>
        <xsl:apply-templates select="$container" mode="ldh:RenderParallaxSteps">
            <xsl:with-param name="steps" select="$kept"/>
        </xsl:apply-templates>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:variable>
        <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

        <ixsl:promise select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:view-results-thunk#1) =>
                ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
    </xsl:template>

    <!-- re-applies parallax steps to the query XML one at a time, each in its recorded direction -->

    <xsl:template name="ldh:ReplayParallaxSteps">
        <xsl:param name="select-xml" as="document-node()"/>
        <xsl:param name="steps" as="array(*)"/>

        <xsl:choose>
            <xsl:when test="array:size($steps) = 0">
                <xsl:sequence select="$select-xml"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="step" select="array:head($steps)" as="map(*)"/>
                <xsl:variable name="stepped" as="document-node()">
                    <xsl:call-template name="ldh:ViewParallax">
                        <xsl:with-param name="select-xml" select="$select-xml"/>
                        <xsl:with-param name="predicate" select="xs:anyURI($step('predicate'))"/>
                        <xsl:with-param name="inverse" select="($step('inverse'), false())[1]"/>
                    </xsl:call-template>
                </xsl:variable>

                <xsl:call-template name="ldh:ReplayParallaxSteps">
                    <xsl:with-param name="select-xml" select="$stepped"/>
                    <xsl:with-param name="steps" select="array:tail($steps)"/>
                </xsl:call-template>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- CALLBACKS -->
    
    <xsl:function name="ldh:view-query-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="this" select="$context('this')" as="xs:anyURI"/>
        <xsl:variable name="about" select="$context('about')" as="xs:anyURI"/>
        <xsl:variable name="block" select="$context('block')" as="element()"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="mode" select="$context('mode')" as="xs:anyURI?"/>
        <xsl:variable name="refresh-content" select="$context('refresh-content')" as="xs:boolean?"/>
        <xsl:variable name="query-uri" select="$context('query-uri')" as="xs:anyURI"/>
        <xsl:variable name="block-uri" select="$block/@about" as="xs:anyURI"/>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block-uri || '`')" as="item()"/>

        <xsl:message>ldh:view-query-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="select-query" select="key('resources', $query-uri)" as="element()"/>
                        <xsl:variable name="service-uri" select="xs:anyURI($select-query/ldh:service/@rdf:resource)" as="xs:anyURI?"/>
                        <!-- set $this variable value unless getting the query string from state -->
                        <xsl:variable name="select-string" select="replace($select-query/sp:text, '$this', '&lt;' || $this || '&gt;', 'q')" as="xs:string"/>
                        <xsl:variable name="select-string" select="replace($select-string, '$about', '&lt;' || $about || '&gt;', 'q')" as="xs:string"/>
                        <xsl:variable name="select-xml" as="document-node()">
                            <xsl:variable name="select-json" as="item()">
                                <xsl:sequence select="ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ])"/>
                            </xsl:variable>
                            <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ $select-json ])" as="xs:string"/>
                            <xsl:sequence select="json-to-xml($select-json-string)"/>
                        </xsl:variable>
                        <xsl:variable name="initial-var-name" select="ldh:first-var-name($select-xml/json:map)" as="xs:string"/>
                        <xsl:variable name="focus-var-name" select="$initial-var-name" as="xs:string"/>
                        <!-- what Create writes for a view the ontology attached to the resource it is shown about: read once, off
                             the view's own query, before paging, filters and pivots rewrite it -->
                        <xsl:variable name="create" select="if ($block/@data-view) then ldh:view-create($select-xml/json:map, $about) else ()" as="map(xs:string, item())?"/>
                        <xsl:if test="exists($create)">
                            <ixsl:set-attribute name="data-property" select="string($create?property)" object="$block"/>
                            <xsl:if test="$create?inverse">
                                <ixsl:set-attribute name="data-inverse" select="'true'" object="$block"/>
                            </xsl:if>
                            <xsl:if test="exists($create?class)">
                                <ixsl:set-attribute name="data-for-class" select="string($create?class)" object="$block"/>
                            </xsl:if>
                        </xsl:if>
                        <!-- service can be explicitly specified on content using ldh:service; ldh:load-query-service loaded it -->
                        <xsl:variable name="service" select="$context('service')" as="element()?"/>
                        <xsl:variable name="endpoint" select="ldh:query-endpoint($service, $block)" as="xs:anyURI"/>

                        <xsl:choose>
                            <!-- service URI is not specified or specified and can be loaded -->
                            <xsl:when test="not($service-uri) or ($service-uri and exists($service))">
                                <!-- create window.LinkedDataHub.contents[{$block-uri}] object if it's not already created -->
                                <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block-uri || '`'))">
                                    <!-- create new cache entry using content URI as key -->
                                    <ixsl:set-property name="{'`' || $block-uri || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
                                </xsl:if>

                                <!-- store the initial SELECT query (without modifiers) -->
                                <ixsl:set-property name="select-string" select="$select-string" object="$cache"/>
                                <!-- store the first var name of the initial SELECT query -->
                                <ixsl:set-property name="initial-var-name" select="$initial-var-name" object="$cache"/>
                                <!-- store the endpoint -->
                                <ixsl:set-property name="endpoint" select="$endpoint" object="$cache"/>
                                <!-- and the service it belongs to, whose description says how the results' resources are linked -->
                                <xsl:if test="exists($service)">
                                    <ixsl:set-property name="service" select="$service" object="$cache"/>
                                </xsl:if>

                                <xsl:variable name="select-xml" as="document-node()">
                                    <xsl:document>
                                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit">
                                            <xsl:with-param name="limit" select="$ldh:page-size" tunnel="yes"/>
                                        </xsl:apply-templates>
                                    </xsl:document>
                                </xsl:variable>
                                <xsl:variable name="select-xml" as="document-node()">
                                    <xsl:document>
                                        <xsl:apply-templates select="$select-xml" mode="ldh:replace-offset">
                                            <xsl:with-param name="offset" select="0" tunnel="yes"/>
                                        </xsl:apply-templates>
                                    </xsl:document>
                                </xsl:variable>

                                <!-- store the transformed query XML -->
                                <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

                                <xsl:variable name="view-context" as="map(*)">
                                    <xsl:call-template name="ldh:RenderView">
                                        <xsl:with-param name="container" select="$container"/>
                                        <xsl:with-param name="select-string" select="$select-string"/>
                                        <xsl:with-param name="select-xml" select="$select-xml"/>
                                        <xsl:with-param name="endpoint" select="$endpoint"/>
                                        <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                                        <xsl:with-param name="focus-var-name" select="$focus-var-name"/>
                                        <xsl:with-param name="active-mode" select="if ($mode) then $mode else xs:anyURI('&ac;ListMode')"/>
                                        <xsl:with-param name="refresh-content" select="$refresh-content"/>
                                        <xsl:with-param name="cache" select="$cache"/>
                                        <xsl:with-param name="form-actions" select="$context('form-actions')"/>
                                    </xsl:call-template>
                                </xsl:variable>
                                <!-- Mark query response as complete -->
                                <xsl:sequence select="ldh:update-progress-counter($cache, $context, 'complete', ())"/>

                                <xsl:sequence select="map:merge((map{ 'block': $block }, $view-context))"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:sequence select="ldh:show-view-block($container)"/>

                                <!-- the query document loaded (200); the service resource is simply absent from it, so there is no
                                     HTTP failure to report and passing $response here would head the detail with a misleading 'HTTP 200' -->
                                <xsl:sequence select="ldh:render-block-error($container//div[contains-token(@class, 'main')], 'block-service-not-loaded', 'block-resource-not-described-explanation', $service-uri, ())"/>

                                <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:sequence select="ldh:show-view-block($container)"/>

                    <xsl:sequence select="ldh:render-block-error($container//div[contains-token(@class, 'main')], 'block-query-not-loaded', ldh:http-error-key($response), $query-uri, $response)"/>

                    <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>

                    <xsl:sequence select="
                      error(
                        QName('&ldh;', 'ldh:HTTPError'),
                        concat('HTTP ', ?status, ' returned: ', ?message),
                        $response
                      )
                    "/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>
    
    <!-- the lexical sort key of a result: COALESCEs across $predicates in path order, preferring values whose @xml:lang primary subtag matches the reader's first accepted language -->

    <xsl:function name="ldh:sort-key-lexical" as="xs:string?">
        <xsl:param name="resource" as="element()"/>
        <xsl:param name="predicates" as="xs:anyURI*"/>

        <xsl:variable name="children" select="for $p in $predicates return $resource/*[concat(namespace-uri(), local-name()) = $p]" as="element()*"/>
        <xsl:sequence select="(($children[tokenize(@xml:lang, '-')[1] = tokenize(ac:langs()[1], '-')[1]]/string(text()))[1], ($children[not(@xml:lang)]/string(text()))[1], ($children/string((text(), @rdf:resource, @rdf:nodeID)[1]))[1])[. ne ''][1]"/>
    </xsl:function>

    <!-- the RDF datatype shared by a sort column's literals, or () when the column carries none (plain or language-tagged literals, resources) or mixes several. The wrapped DESCRIBE returns an unordered graph, so the view re-sorts the page client-side; keying off the datatype is what keeps that order agreeing with the SPARQL ORDER BY that chose the page's members. -->

    <xsl:function name="ldh:sort-datatype" as="xs:anyURI?">
        <xsl:param name="resources" as="element()*"/>
        <xsl:param name="predicates" as="xs:anyURI*"/>

        <xsl:variable name="datatypes" select="distinct-values(for $p in $predicates return $resources/*[concat(namespace-uri(), local-name()) = $p]/@rdf:datatype/string(.))" as="xs:string*"/>
        <xsl:sequence select="if (count($datatypes) eq 1) then xs:anyURI($datatypes) else ()"/>
    </xsl:function>

    <!-- casts a lexical sort key to the XSD type that orders it. Returns () for datatypes XPath does not order (strings and their subtypes, xs:anyURI, binaries, gregorians, QNames) and for values that fail to cast - those tie here and are ordered by the lexical key instead. -->

    <xsl:function name="ldh:sort-key" as="xs:anyAtomicType?">
        <xsl:param name="key" as="xs:string?"/>
        <xsl:param name="datatype" as="xs:anyURI?"/>

        <xsl:choose>
            <!-- exact rather than promoted to xs:double, so integers beyond double's 2^53 keep their order -->
            <xsl:when test="ldh:datatype-family($datatype) = 'integer'">
                <xsl:sequence select="if ($key castable as xs:integer) then xs:integer($key) else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'decimal'">
                <xsl:sequence select="if ($key castable as xs:decimal) then xs:decimal($key) else ()"/>
            </xsl:when>
            <!-- 'NaN' is a valid xs:double lexical form, and a NaN sort key freezes SaxonJS's comparison outright - the remaining keys are never consulted and the results fall back to document order - so it is filtered back out to () here -->
            <xsl:when test="ldh:datatype-family($datatype) = 'double'">
                <xsl:sequence select="if ($key castable as xs:double) then xs:double($key)[. eq .] else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'dateTime'">
                <xsl:sequence select="if ($key castable as xs:dateTime) then xs:dateTime($key) else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'date'">
                <xsl:sequence select="if ($key castable as xs:date) then xs:date($key) else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'time'">
                <xsl:sequence select="if ($key castable as xs:time) then xs:time($key) else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'yearMonthDuration'">
                <xsl:sequence select="if ($key castable as xs:yearMonthDuration) then xs:yearMonthDuration($key) else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'dayTimeDuration'">
                <xsl:sequence select="if ($key castable as xs:dayTimeDuration) then xs:dayTimeDuration($key) else ()"/>
            </xsl:when>
            <!-- xs:duration is only partially ordered (P1M and P30D do not compare), so only its two ordered subtypes get a typed key -->
            <xsl:when test="ldh:datatype-family($datatype) = 'duration'">
                <xsl:sequence select="if ($key castable as xs:yearMonthDuration) then xs:yearMonthDuration($key) else if ($key castable as xs:dayTimeDuration) then xs:dayTimeDuration($key) else ()"/>
            </xsl:when>
            <xsl:when test="ldh:datatype-family($datatype) = 'boolean'">
                <xsl:sequence select="if ($key castable as xs:boolean) then xs:boolean($key) else ()"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="()"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- the one class every resource described by the results has, if there is exactly one: with none in common, or more than
         one, the results do not say what a new instance would be. Blank nodes are parts of the resources, not results -->
    <xsl:function name="ldh:shared-class" as="xs:anyURI?">
        <xsl:param name="results" as="document-node()"/>
        <xsl:variable name="resources" select="$results/rdf:RDF/*[@rdf:about]" as="element()*"/>
        <xsl:variable name="shared" select="distinct-values($resources[1]/rdf:type/@rdf:resource)[every $resource in $resources satisfies . = $resource/rdf:type/@rdf:resource]" as="xs:anyAtomicType*"/>

        <xsl:sequence select="if (count($shared) = 1) then xs:anyURI($shared) else ()"/>
    </xsl:function>

    <!-- when view RDF/XML results load, render them -->
    <xsl:function name="ldh:render-view" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="results" select="$context('view-results-response')?body" as="document-node()"/>
        <xsl:variable name="block" select="$context('block')" as="element()"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="container-id" select="$context('container-id')" as="xs:string"/>
        <xsl:variable name="active-mode" select="$context('active-mode')" as="xs:anyURI"/>
        <xsl:variable name="select-xml" select="$context('select-xml')" as="document-node()"/>
        <xsl:variable name="initial-var-name" select="$context('initial-var-name')" as="xs:string"/>
        <xsl:variable name="focus-var-name" select="$context('focus-var-name')" as="xs:string"/>
        <xsl:variable name="select-string" select="$context('select-string')" as="xs:string"/>
        <xsl:variable name="endpoint" select="$context('endpoint')" as="xs:anyURI"/>
        <xsl:variable name="object-metadata" select="$context('object-metadata')" as="document-node()?"/>
        <xsl:variable name="property-metadata" select="$context('property-metadata')" as="document-node()?"/>
        <xsl:variable name="cache" select="$context('cache')" as="item()"/>
        <xsl:variable name="form-actions" select="$context('form-actions')" as="element()?"/>
        <xsl:variable name="result-count-container-id" select="$container-id || '-result-count'" as="xs:string"/>

        <xsl:message>ldh:render-view</xsl:message>

        <xsl:for-each select="$results">
            <!-- map { object-var-name -> candidate predicate URIs } from BGP triples whose subject is the focus variable; deduped per var. SPARQL ORDER BY uses variables, but the wrapped DESCRIBE returns an unordered RDF graph, so the view sorts by predicates client-side - this map bridges the two. -->
            <xsl:variable name="var-predicates" as="map(xs:string, xs:anyURI*)">
                <xsl:map>
                    <xsl:for-each-group select="ldh:subject-var-triples($select-xml/json:map, $initial-var-name)[json:map[@key = 'object'][json:string[@key = 'subType'] = 'variable']]" group-by="string(json:map[@key = 'object']/json:string[@key = 'value'])">
                        <xsl:variable name="predicates" as="xs:anyURI*">
                            <xsl:for-each select="current-group()">
                                <xsl:sequence select="ldh:alt-path-uris(json:map[@key = 'predicate'])"/>
                            </xsl:for-each>
                        </xsl:variable>
                        <xsl:if test="exists($predicates)">
                            <xsl:map-entry key="current-grouping-key()" select="distinct-values($predicates) ! xs:anyURI(.)"/>
                        </xsl:if>
                    </xsl:for-each-group>
                </xsl:map>
            </xsl:variable>

            <xsl:variable name="order-by-var-name" select="ldh:order-var-name($select-xml/json:map, 1)" as="xs:string?"/>
            <xsl:variable name="order-by-predicates" select="if ($order-by-var-name and map:contains($var-predicates, $order-by-var-name)) then $var-predicates($order-by-var-name) else ()" as="xs:anyURI*"/>
            <xsl:variable name="desc" select="ldh:order-desc($select-xml/json:map, 1)" as="xs:boolean?"/>
            <xsl:variable name="default-order-by-var-name" select="ldh:order-var-name($select-xml/json:map, 2)" as="xs:string?"/>
            <!-- empty unless distinct from the primary, so the secondary keys below collapse to () when both ORDER BY conditions resolve to the same predicates -->
            <xsl:variable name="default-order-by-predicates" select="if ($default-order-by-var-name and map:contains($var-predicates, $default-order-by-var-name) and not(deep-equal($order-by-predicates, $var-predicates($default-order-by-var-name)))) then $var-predicates($default-order-by-var-name) else ()" as="xs:anyURI*"/>
            <xsl:variable name="default-desc" select="ldh:order-desc($select-xml/json:map, 2)" as="xs:boolean?"/>
            <!-- each column's datatype is resolved once over the whole result set, not per row: xsl:sort requires every key to be mutually comparable, so the type has to be a property of the column rather than of the value -->
            <xsl:variable name="order-by-datatype" select="ldh:sort-datatype(/rdf:RDF/*, $order-by-predicates)" as="xs:anyURI?"/>
            <xsl:variable name="default-order-by-datatype" select="ldh:sort-datatype(/rdf:RDF/*, $default-order-by-predicates)" as="xs:anyURI?"/>
            <xsl:variable name="sorted-results" as="document-node()">
                <xsl:document>
                    <xsl:for-each select="/rdf:RDF">
                        <xsl:copy>
                            <!-- the typed key orders the column by its XSD datatype and the lexical key breaks its ties, which is also where untyped columns and values that fail to cast are ordered -->
                            <xsl:perform-sort select="*">
                                <xsl:sort select="ldh:sort-key(ldh:sort-key-lexical(., $order-by-predicates), $order-by-datatype)" order="{if ($desc) then 'descending' else 'ascending'}"/>
                                <xsl:sort select="ldh:sort-key-lexical(., $order-by-predicates)" order="{if ($desc) then 'descending' else 'ascending'}"/>
                                <xsl:sort select="ldh:sort-key(ldh:sort-key-lexical(., $default-order-by-predicates), $default-order-by-datatype)" order="{if ($default-desc) then 'descending' else 'ascending'}"/>
                                <xsl:sort select="ldh:sort-key-lexical(., $default-order-by-predicates)" order="{if ($default-desc) then 'descending' else 'ascending'}"/>
                                <!-- soft by URI/bnode ID otherwise -->
                                <xsl:sort select="if (@rdf:about) then @rdf:about else @rdf:nodeID" order="{if ($default-desc) then 'descending' else 'ascending'}"/>
                            </xsl:perform-sort>
                        </xsl:copy>
                    </xsl:for-each>
                </xsl:document>
            </xsl:variable>

            <xsl:for-each select="$container/div[contains-token(@class, 'main')]">
                <xsl:call-template name="ldh:RenderViewResults">
                    <xsl:with-param name="container" select="$container"/>
                    <xsl:with-param name="results" select="$sorted-results"/>
                    <xsl:with-param name="select-xml" select="$select-xml"/>
                    <xsl:with-param name="var-predicates" select="$var-predicates"/>
                    <xsl:with-param name="container-id" select="$container-id"/>
                    <xsl:with-param name="endpoint" select="$endpoint"/>
                    <xsl:with-param name="focus-var-name" select="$focus-var-name"/>
                    <xsl:with-param name="desc" select="$desc"/>
                    <xsl:with-param name="order-by-var-name" select="$order-by-var-name"/>
                    <xsl:with-param name="result-count-container-id" select="$result-count-container-id"/>
                    <xsl:with-param name="active-mode" select="$active-mode"/>
                    <xsl:with-param name="object-metadata" select="$object-metadata"/>
                    <xsl:with-param name="property-metadata" select="$property-metadata"/>
                    <xsl:with-param name="cache" select="$cache"/>
                    <xsl:with-param name="form-actions" select="$form-actions"/>
                </xsl:call-template>
            </xsl:for-each>

            <!-- use the initial (not the current transformed) SELECT query and focus var name for facet rendering. Facets render as dropdown pills in the view toolbar's left zone -->
            <xsl:for-each select="$container/descendant::div[contains-token(@class, 'ldh-view-toolbar')][1]/div[contains-token(@class, 'left')]">
                <xsl:call-template name="ldh:RenderFacets">
                    <xsl:with-param name="select-string" select="$select-string"/>
                    <xsl:with-param name="property-metadata" select="$property-metadata"/>
                </xsl:call-template>
            </xsl:for-each>

            <!-- what a pivot bar opened later discovers from, beside the select-xml, endpoint and results the
                 cache already holds (the tb-controls rule beside ldh:ParallaxNav) -->
            <ixsl:set-property name="focus-var-name" select="$focus-var-name" object="$cache"/>
            <xsl:if test="exists($property-metadata)">
                <ixsl:set-property name="property-metadata" select="$property-metadata" object="$cache"/>
            </xsl:if>

            <!-- discovery runs over the whole result set and is the costliest query a view sends, so it runs
                 only while its chips can be seen: a collapsed pivot bar defers it to the controls toggle -->
            <xsl:if test="($container//div[contains-token(@class, 'ldh-pivot-bar')])[1][not(contains-token(@class, 'is-collapsed'))]">
                <xsl:call-template name="ldh:ParallaxNav">
                    <xsl:with-param name="empty-results" select="empty($sorted-results/rdf:RDF/*)"/>
                    <xsl:with-param name="select-xml" select="$select-xml"/>
                    <xsl:with-param name="endpoint" select="$endpoint"/>
                    <xsl:with-param name="focus-var-name" select="$focus-var-name"/>
                    <xsl:with-param name="property-metadata" select="$property-metadata"/>
                    <xsl:with-param name="cache" select="$cache"/>
                    <xsl:with-param name="properties-container-id" select="$container-id || '-parallax-properties'"/>
                </xsl:call-template>
            </xsl:if>

            <!-- last, so it reads a toolbar whose facet pills and step chips are already current -->
            <xsl:call-template name="ldh:ViewStatus">
                <xsl:with-param name="container" select="$container"/>
            </xsl:call-template>

            <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>
        </xsl:for-each>

        <!-- loading is done - restore the default mouse cursor -->
        <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>

        <!-- Mark main view query as complete -->
        <xsl:sequence select="ldh:update-progress-counter($cache, $context, 'complete', ())"/>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- the discovered predicates arrive as (predicate, direction) pairs - one chip each, so a predicate
         used both ways yields two. Their labels live in the ontology rather than the end-user dataset,
         so they are fetched from the /ns endpoint in a single batched request. -->
    <xsl:function name="ldh:parallax-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="predicate-var-name" select="$context('predicate-var-name')" as="xs:string"/>
        <xsl:variable name="inverse-var-name" select="$context('inverse-var-name')" as="xs:string"/>

        <xsl:message>ldh:parallax-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/sparql-results+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="links" as="map(*)*">
                            <xsl:for-each select="//srx:result[srx:binding[@name = $predicate-var-name]/srx:uri]">
                                <xsl:sequence select="map{ 'predicate': xs:anyURI(srx:binding[@name = $predicate-var-name]/srx:uri), 'inverse': xs:boolean(srx:binding[@name = $inverse-var-name]/srx:literal) }"/>
                            </xsl:for-each>
                        </xsl:variable>

                        <xsl:if test="exists($links)">
                            <!-- render synchronously with whatever labels are already known, then re-render when the batch arrives -->
                            <xsl:sequence select="ldh:render-parallax-chips($container, $links, $context('property-metadata'))"/>

                            <xsl:variable name="values" select="' VALUES $this { ' || string-join(distinct-values($links ! ('&lt;' || ?predicate || '&gt;')), ' ') || ' }'" as="xs:string"/>
                            <xsl:variable name="query-string" select="$ldh:object-metadata-ns-query || $values" as="xs:string"/>
                            <xsl:variable name="request" select="map{ 'method': 'POST', 'href': ldh:href(resolve-uri('ns', lds:base())), 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                            <xsl:variable name="context" select="map:merge((
                              $context,
                              map{
                                'request': $request,
                                'container': $container,
                                'links': $links
                              }
                            ), map{ 'duplicates': 'use-last' })"/>
                            <ixsl:promise select="ixsl:http-request($context('request')) =>
                                ixsl:then(ldh:rethread-response($context, ?)) =>
                                ixsl:then(ldh:handle-response#1) =>
                                ixsl:then(ldh:parallax-property-response#1)"
                                on-failure="ldh:promise-failure($container, 'block-query-failed', ?)"/>
                        </xsl:if>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:variable name="response" select="." as="map(*)"/>
                    <!-- error response - could not load parallax results -->
                    <xsl:for-each select="$container">
                        <xsl:result-document href="?." method="ixsl:append-content">
                            <!-- appended beside the parallax rows rather than filling a block body, so the bare alert
                                 without the ldh-block-error wrapper - it must not ring the view card it sits in -->
                            <xsl:sequence select="ldh:error-alert('block-query-failed', ldh:http-error-key($response), ())"/>
                        </xsl:result-document>
                    </xsl:for-each>

                    <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- re-renders the chip strip once the batched labels arrive -->
    <xsl:function name="ldh:parallax-property-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="links" select="$context('links')" as="map(*)*"/>

        <xsl:message>ldh:parallax-property-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:variable name="metadata" select="if (?status = 200 and ?media-type = 'application/rdf+xml') then ?body else ()" as="document-node()?"/>

            <xsl:sequence select="ldh:render-parallax-chips($container, $links, $metadata)"/>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- the whole strip renders at once from the complete link list: outgoing chips first, then incoming, each group by label -->
    <xsl:function name="ldh:render-parallax-chips" ixsl:updating="yes">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="links" as="map(*)*"/>
        <xsl:param name="metadata" as="document-node()?"/>

        <xsl:variable name="chips" as="element()*">
            <xsl:for-each select="$links">
                <xsl:sort select="number(?inverse)"/>
                <xsl:sort select="ldh:predicate-label(?predicate, $metadata)" lang="{ac:langs()[1]}"/>

                <button type="button" class="ldh-pivot-pill{if (?inverse) then ' is-in' else ()}" title="{?predicate}" data-dir="{if (?inverse) then 'in' else 'out'}">
                    <input name="ou" type="hidden" value="{?predicate}"/>
                    <span class="msi sm" aria-hidden="true">
                        <xsl:value-of select="if (?inverse) then 'arrow_back' else 'arrow_forward'"/>
                    </span>
                    <span class="lbl">
                        <xsl:value-of select="ldh:predicate-label(?predicate, $metadata)"/>
                    </span>
                </button>
            </xsl:for-each>
        </xsl:variable>

        <xsl:for-each select="$container">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <xsl:sequence select="$chips"/>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:function>

    <!-- the ontology's label for a predicate, falling back to its fragment, then its last path segment, then the URI itself -->
    <xsl:function name="ldh:predicate-label" as="xs:string">
        <xsl:param name="predicate" as="xs:anyURI"/>
        <xsl:param name="metadata" as="document-node()?"/>
        <xsl:variable name="resource" select="if ($metadata) then key('resources', $predicate, $metadata) else ()" as="element()?"/>

        <xsl:choose>
            <xsl:when test="$resource">
                <xsl:value-of>
                    <xsl:apply-templates select="$resource" mode="ac:label"/>
                </xsl:value-of>
            </xsl:when>
            <xsl:when test="contains($predicate, '#') and not(ends-with($predicate, '#'))">
                <xsl:value-of select="substring-after($predicate, '#')"/>
            </xsl:when>
            <xsl:when test="string-length(tokenize($predicate, '/')[last()]) &gt; 0">
                <xsl:value-of select="translate(tokenize($predicate, '/')[last()], '_', ' ')"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:value-of select="$predicate"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>
    
    <xsl:function name="ldh:facet-value-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="predicate" select="$context('predicate')" as="xs:anyURI"/>
        <xsl:variable name="object-var-name" select="$context('object-var-name')" as="xs:string"/>
        <xsl:variable name="count-var-name" select="$context('count-var-name')" as="xs:string"/>
        <xsl:variable name="label-sample-var-name" select="$context('label-sample-var-name')" as="xs:string"/>

        <xsl:message>ldh:facet-value-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:variable name="response" select="." as="map(*)"/>
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/sparql-results+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="results" select="." as="document-node()"/>
                        <xsl:choose>
                            <xsl:when test="$results//srx:result[srx:binding[@name = $object-var-name]]">
                                <xsl:choose>
                                    <!-- special case for rdf:type - we expect its values to be in the ontology (classes), not in the instance data -->
                                    <xsl:when test="$predicate = '&rdf;type'">
                                        <xsl:for-each select="$results//srx:result[srx:binding[@name = $object-var-name]]">
                                            <xsl:variable name="object-type" select="srx:binding[@name = $object-var-name]/srx:uri" as="xs:anyURI"/>
                                            <xsl:variable name="value-result" select="." as="element()"/>
                                            <!-- DESCRIBE the class over the application's /ns ontology endpoint (ACL-enforced) instead of proxying its vocab document -->
                                            <xsl:variable name="query-string" select="$ldh:property-metadata-query || ' VALUES $Type { &lt;' || $object-type || '&gt; }'" as="xs:string"/>
                                            <xsl:variable name="request" select="map{ 'method': 'POST', 'href': ldh:href(resolve-uri('ns', lds:base())), 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                                            <xsl:variable name="context" as="map(*)" select="
                                              map{
                                                'request': $request,
                                                'container': $container,
                                                'object-var-name': $object-var-name,
                                                'count-var-name': $count-var-name,
                                                'object-type': $object-type,
                                                'value-result': $value-result
                                              }"/>
                                            <ixsl:promise select="ixsl:http-request($context('request')) =>
                                                ixsl:then(ldh:rethread-response($context, ?)) =>
                                                ixsl:then(ldh:handle-response#1) =>
                                                ixsl:then(ldh:facet-value-type-response#1)"
                                                on-failure="ldh:promise-failure($container, 'block-values-failed', ?)"/>
                                        </xsl:for-each>
                                    </xsl:when>
                                    <xsl:otherwise>
                                        <!-- replace the loading state with the value list -->
                                        <xsl:for-each select="$container/div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]">
                                            <xsl:result-document href="?." method="ixsl:replace-content">
                                                <xsl:apply-templates select="$results//srx:result[srx:binding[@name = $object-var-name]]" mode="ldh:FacetValueItem">
                                                    <!-- order by count first -->
                                                    <xsl:sort select="xs:integer(srx:binding[@name = $count-var-name]/srx:literal)" order="descending"/>
                                                    <!-- order by label second -->
                                                    <xsl:sort select="srx:binding[@name = $label-sample-var-name]/srx:literal"/>
                                                    <xsl:sort select="srx:binding[@name = $object-var-name]/srx:*"/>

                                                    <xsl:with-param name="object-var-name" select="$object-var-name"/>
                                                    <xsl:with-param name="count-var-name" select="$count-var-name"/>
                                                    <xsl:with-param name="label-sample-var-name" select="$label-sample-var-name"/>
                                                </xsl:apply-templates>

                                                <xsl:if test="empty($results//srx:result[srx:binding[@name = $object-var-name]])">
                                                    <div class="facet-empty">
                                                        <xsl:apply-templates select="key('resources', 'no-facet-values', ldh:translations())" mode="ac:label"/>
                                                    </div>
                                                </xsl:if>
                                            </xsl:result-document>
                                        </xsl:for-each>
                                    </xsl:otherwise>
                                </xsl:choose>
                            </xsl:when>
                            <xsl:otherwise>
                                <!-- no values - replace the loading state with the empty state -->
                                <xsl:for-each select="$container/div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]">
                                    <xsl:result-document href="?." method="ixsl:replace-content">
                                        <div class="facet-empty">
                                            <xsl:apply-templates select="key('resources', 'no-values', ldh:translations())" mode="ac:label"/>
                                        </div>
                                    </xsl:result-document>
                                </xsl:for-each>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <!-- error response - could not load facet results -->
                    <xsl:for-each select="$container/div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]">
                        <xsl:result-document href="?." method="ixsl:replace-content">
                            <div>
                                <xsl:sequence select="ldh:error-alert('block-values-failed', ldh:http-error-key($response), ())"/>
                            </div>
                        </xsl:result-document>
                    </xsl:for-each>
                </xsl:otherwise>
            </xsl:choose>

        </xsl:for-each>
        
        <xsl:sequence select="$context"/>
    </xsl:function>
    
    <xsl:function name="ldh:facet-value-type-response" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="object-var-name" select="$context('object-var-name')" as="xs:string"/>
        <xsl:variable name="count-var-name" select="$context('count-var-name')" as="xs:string"/>
        <xsl:variable name="object-type" select="$context('object-type')" as="xs:anyURI"/>
        <xsl:variable name="value-result" select="$context('value-result')" as="element()"/>

        <xsl:message>ldh:facet-value-type-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:variable name="results" select="if (?status = 200 and ?media-type = 'application/rdf+xml') then ?body else ()" as="document-node()?"/>
            <xsl:variable name="existing-items" select="$container/div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]/button[contains-token(@class, 'opt')]" as="element()*"/>
            <xsl:variable name="new-item" as="element()">
                <xsl:apply-templates select="$value-result" mode="ldh:FacetValueItem">
                    <xsl:with-param name="object-var-name" select="$object-var-name"/>
                    <xsl:with-param name="count-var-name" select="$count-var-name"/>
                    <xsl:with-param name="label">
                        <xsl:choose>
                            <xsl:when test="$results">
                                <xsl:apply-templates select="key('resources', $object-type, $results)" mode="ac:label"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:value-of select="$object-type"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:with-param>
                </xsl:apply-templates>
            </xsl:variable>
            <xsl:variable name="items" as="element()*">
                <!-- sort the existing <li> items together with the new item -->
                <xsl:perform-sort select="($existing-items, $new-item)">
                    <!-- sort by the count the option carries first -->
                    <xsl:sort select="xs:integer(@data-count)" order="descending"/>
                    <!-- sort by the value label second -->
                    <xsl:sort select="span[contains-token(@class, 'nm')]" lang="{ac:langs()[1]}"/>
                </xsl:perform-sort>
            </xsl:variable>

            <xsl:for-each select="$container/div[contains-token(@class, 'facet-pop')]/div[contains-token(@class, 'facet-values')]">
                <xsl:result-document href="?." method="ixsl:replace-content">
                    <xsl:sequence select="$items"/>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:for-each>
        
        <xsl:sequence select="$context"/>
    </xsl:function>
    
    <xsl:function name="ldh:result-count-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="count-var-name" select="$context('count-var-name')" as="xs:string"/>

        <xsl:message>ldh:result-count-response</xsl:message>

        <!-- Mark result count response as complete -->
        <xsl:sequence select="ldh:update-progress-counter($context('cache'), $context, 'complete', ())"/>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/sparql-results+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="results" select="." as="document-node()"/>
                        <xsl:for-each select="$container">
                            <xsl:result-document href="?." method="ixsl:replace-content">
                                <xsl:apply-templates select="$results" mode="ldh:ViewResultCount">
                                    <xsl:with-param name="count-var-name" select="$count-var-name" tunnel="yes"/>
                                </xsl:apply-templates>
                            </xsl:result-document>
                        </xsl:for-each>

                        <!-- cache the total so pagers rendered on later page flips know it immediately, and refresh the pager already on the page with it -->
                        <xsl:variable name="total-count" select="xs:integer(($results//srx:binding[@name = $count-var-name]/srx:literal)[1])" as="xs:integer?"/>
                        <xsl:variable name="container-id" select="$context('container-id')" as="xs:string?"/>
                        <xsl:if test="exists($total-count)">
                            <ixsl:set-property name="result-count" select="$total-count" object="$context('cache')"/>

                            <!-- rows were counted, yet the first page described no resources: the query's first variable binds
                                 values - a literal, a computed (YEAR(NOW()) AS ?year) - and a view shows resources. Said in the
                                 results region, where the empty state would have claimed that nothing matched -->
                            <xsl:variable name="described" select="if (ixsl:contains($context('cache'), 'results')) then ixsl:get($context('cache'), 'results')/rdf:RDF/rdf:Description else ()" as="element()*"/>
                            <xsl:variable name="offset" select="(ldh:query-offset(ixsl:get($context('cache'), 'select-xml')/json:map), 0)[1]" as="xs:integer"/>
                            <xsl:if test="$container-id and $total-count gt 0 and empty($described) and $offset = 0">
                                <xsl:sequence select="ldh:render-block-error(id($container-id || '-container-results', ixsl:page()), 'view-no-resources', 'view-no-resources-explanation', (), ())"/>
                            </xsl:if>

                            <xsl:if test="$container-id">
                                <xsl:variable name="view-results" select="if (ixsl:contains($context('cache'), 'results')) then ixsl:get($context('cache'), 'results') else ()" as="document-node()?"/>
                                <!-- the pager has its own id: it is no longer reachable by descending into the results
                                     region, and no longer needs to be. [*] keeps the total a refresh of controls that
                                     are already showing rather than a reason to show them - whether this view pages at
                                     all is ldh:RenderPager's decision, and an unpaged or non-row mode leaves the host
                                     empty for exactly that reason -->
                                <xsl:for-each select="id($container-id || '-pager', ixsl:page())[*]">
                                    <xsl:result-document href="?." method="ixsl:replace-content">
                                        <xsl:call-template name="ldh:PagerControls">
                                            <xsl:with-param name="container-id" select="$container-id"/>
                                            <xsl:with-param name="result-count" select="count($view-results/rdf:RDF/rdf:Description)"/>
                                            <xsl:with-param name="select-xml" select="ixsl:get($context('cache'), 'select-xml')"/>
                                            <xsl:with-param name="total-count" select="$total-count"/>
                                        </xsl:call-template>
                                    </xsl:result-document>
                                </xsl:for-each>
                            </xsl:if>
                        </xsl:if>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:for-each select="$container">
                        <xsl:result-document href="?." method="ixsl:replace-content">
                            <!-- the count sits inline in the view toolbar, where a full alert would outweigh the row it
                                 reports on - the design system's compact negative tag is the status marker at this size -->
                            <xsl:sequence select="ldh:failure-tag('block-count-failed', ldh:http-error-key($response))"/>
                        </xsl:result-document>
                    </xsl:for-each>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- INLINE CREATION -->

    <!-- update template for the forward linking triple, substituted with the same replace() idiom as the constructor update strings. INSERT/WHERE form: PATCH only accepts INSERT/WHERE and DELETE WHERE (DocumentHierarchyGraphStoreImpl) -->
    <xsl:variable name="ldh:view-instance-link-string" as="xs:string">
        <![CDATA[
            INSERT
              { $about  $property  $this }
            WHERE
              {}
        ]]>
    </xsl:variable>

    <!-- The two constructors a creation from a view instantiates, as one pair list the first render and the violation
         re-render load alike: the entity's, of the class the view constructs, and the document's, a dh:Item's, with
         the entity's shapes. The loaders are the shared ones called under another key: the context's own for-class and
         types are the entity's on the first path and both resources' on the second, so each wrapper names what it
         loads for and keeps the rest of the context as it was -->
    <xsl:variable name="ldh:view-instance-constructor-pairs" as="array(*)" select="[
        [ ldh:load-view-entity-constructed-doc#1,   'entity-constructed-doc-request',   'entity-constructed-doc-response',   ldh:set-view-entity-constructed-doc#1 ],
        [ ldh:load-view-document-constructed-doc#1, 'document-constructed-doc-request', 'document-constructed-doc-response', ldh:set-view-document-constructed-doc#1 ],
        [ ldh:load-view-entity-shapes#1,            'entity-shapes-request',            'entity-shapes-response',            ldh:set-view-entity-shapes#1 ]
    ]"/>

    <xsl:function name="ldh:load-view-entity-constructed-doc" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:sequence select="map:put($context, 'entity-constructed-doc-request', ldh:load-constructed-doc(map:put($context, 'for-class', $context('entity-class')))('constructed-doc-request'))"/>
    </xsl:function>

    <xsl:function name="ldh:set-view-entity-constructed-doc" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:sequence select="map:put($context, 'constructed-doc', ldh:set-constructed-doc(map:merge(($context, map{ 'for-class': $context('entity-class'), 'constructed-doc-response': $context('entity-constructed-doc-response') }), map{ 'duplicates': 'use-last' }))('constructed-doc'))"/>
    </xsl:function>

    <xsl:function name="ldh:load-view-document-constructed-doc" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:sequence select="map:put($context, 'document-constructed-doc-request', ldh:load-constructed-doc(map:put($context, 'for-class', xs:anyURI('&dh;Item')))('constructed-doc-request'))"/>
    </xsl:function>

    <!-- the constructors' markers are labelled by position within each constructed document, so the document's are
         prefixed as soon as it is built: a marker of the one must not answer for the other's once the two share one
         form, and the form resolves a value's class by looking a constructor's marker up under the same label -->
    <xsl:function name="ldh:set-view-document-constructed-doc" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="constructed-doc" select="ldh:set-constructed-doc(map:merge(($context, map{ 'for-class': xs:anyURI('&dh;Item'), 'constructed-doc-response': $context('document-constructed-doc-response') }), map{ 'duplicates': 'use-last' }))('constructed-doc')" as="document-node()"/>
        <xsl:variable name="prefixed" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$constructed-doc" mode="ldh:PrefixBnodes">
                    <xsl:with-param name="prefix" select="'document-'" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>

        <xsl:sequence select="map:put($context, 'document-constructed-doc', $prefixed)"/>
    </xsl:function>

    <xsl:function name="ldh:load-view-entity-shapes" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:sequence select="map:put($context, 'entity-shapes-request', ldh:load-shapes(map:put($context, 'types', $context('entity-class')))('shapes-request'))"/>
    </xsl:function>

    <xsl:function name="ldh:set-view-entity-shapes" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:sequence select="map:put($context, 'shapes', ldh:set-shapes(map:put($context, 'shapes-response', $context('entity-shapes-response')))('shapes'))"/>
    </xsl:function>

    <xsl:mode name="ldh:PrefixBnodes" on-no-match="shallow-copy"/>

    <xsl:template match="@rdf:nodeID" mode="ldh:PrefixBnodes">
        <xsl:param name="prefix" as="xs:string" tunnel="yes"/>

        <xsl:attribute name="rdf:nodeID" select="$prefix || ."/>
    </xsl:template>

    <!-- The document the entity is written into, instantiated at its URI from dh:Item's constructors with what the flow
         already knows written in: the entity as its topic, and the container the view's rows determined, when they
         did. Both resources' types and properties go on to the metadata loads -->
    <xsl:function name="ldh:set-view-instance-document" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="instantiated" select="ldh:instantiate-constructor($context('document-constructed-doc'), xs:anyURI('&dh;Item'), $doc-uri, ())" as="document-node()"/>
        <xsl:variable name="with-topic" select="ldh:set-object($instantiated, $doc-uri, xs:anyURI('&foaf;primaryTopic'), $context('this'))" as="document-node()"/>
        <xsl:variable name="document-doc" select="if (map:contains($context, 'container-uri')) then ldh:set-object($with-topic, $doc-uri, xs:anyURI('&sioc;has_container'), $context('container-uri')) else $with-topic" as="document-node()"/>
        <xsl:variable name="document" select="key('resources', $doc-uri, $document-doc)" as="element()"/>

        <xsl:sequence select="map:merge(($context, map{
            'document-doc': $document-doc,
            'types': distinct-values(($context('types'), $document/rdf:type/@rdf:resource)),
            'property-uris': distinct-values(($context('property-uris'), $document/*/concat(namespace-uri(), local-name()))),
            'object-uris': (if (map:contains($context, 'container-uri')) then $context('container-uri') else ())
        }), map{ 'duplicates': 'use-last' })"/>
    </xsl:function>

    <!-- open the instance creation modal form. @data-container was written by ldh:view-create-insert from the container
         determination, when there was one, @data-for-class from the class the view's query or results name -->
    <xsl:template match="div[contains-token(@class, 'block')]//button[contains-token(@class, 'add-instance')][@data-for-class]" mode="ixsl:onclick">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])[current-date() lt xs:date('2000-01-01')]"/>
        <xsl:variable name="view-block" select="ancestor::div[contains-token(@class, 'block')][@data-property][1]" as="element()"/>
        <xsl:variable name="content-body" select="ancestor::div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="for-class" select="xs:anyURI(@data-for-class)" as="xs:anyURI"/>
        <xsl:variable name="container-uri" select="@data-container/xs:anyURI(.)" as="xs:anyURI?"/>
        <!-- the container's child document; under the page, as a placeholder the container field replaces, when no container is known -->
        <xsl:variable name="doc-uri" select="resolve-uri(ac:uuid() || '/', ($container-uri, ac:absolute-path(ldh:base-uri(.)))[1])" as="xs:anyURI"/>
        <xsl:variable name="this" select="xs:anyURI($doc-uri || '#id' || ac:uuid())" as="xs:anyURI"/> <!-- the instance is a fragment resource within the new document, same minting as the type-combobox flow -->

        <xsl:sequence select="ldh:busy-cursor()"/>

        <!-- 'types' is initially set to ($for-class) so the shape fetch targets the right class, same as the type-combobox flow; 'view-*' keys carry the linkage metadata through the chain -->
        <xsl:variable name="context" as="map(*)" select="map:merge((map{
            'content-body': $content-body,
            'for-class': $for-class,
            'entity-class': $for-class,
            'types': ($for-class),
            'endpoint': sd:endpoint(),
            'doc-uri': $doc-uri,
            'this': $this,
            'view-property': xs:anyURI($view-block/@data-property),
            'view-inverse': exists($view-block/@data-inverse),
            'view-about': xs:anyURI($view-block/ancestor::*[@about][1]/@about),
            'view-block-id': string($view-block/@id)
        }, if (exists($container-uri)) then map{ 'container-uri': $container-uri } else map{}))"/>

        <ixsl:promise select="ixsl:resolve($context) =>
            ixsl:then(ldh:fire-load-set-parallel(?, $ldh:view-instance-constructor-pairs)) =>
            ixsl:then(ldh:set-combobox-form-resource#1) =>
            ixsl:then(ldh:set-view-instance-document#1) =>
            ixsl:then(ldh:fire-load-set-parallel(?, [
              [ ldh:load-constructors#1,      'constructors-request',      'constructors-response',      ldh:set-constructors#1 ],
              [ ldh:load-type-metadata#1,     'type-metadata-request',     'type-metadata-response',     ldh:set-type-metadata#1 ],
              [ ldh:load-property-metadata#1, 'property-metadata-request', 'property-metadata-response', ldh:set-property-metadata#1 ],
              [ ldh:load-constraints#1,       'constraints-request',       'constraints-response',       ldh:set-constraints#1 ],
              [ ldh:load-object-metadata#1,   'metadata-request',          'metadata-response',          ldh:set-object-metadata#1 ],
              [ ldh:load-object-metadata#1,   'ns-metadata-request',       'ns-metadata-response',       ldh:set-object-metadata-ns#1 ]
            ])) =>
            ixsl:then(ldh:merge-object-metadata#1) =>
            ixsl:then(ldh:render-view-instance-modal-form#1) =>
            ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure(($view-block//div[contains-token(@class, 'main')])[1], 'form-not-loaded', ?)"/>
    </xsl:template>

    <!-- The one form of both resources, for the first render and the violation re-render alike: the document's fieldset
         first, with its containment as a field, the entity's below it, each with its own constructor so each shows the
         fields its class declares. $doc holds the two resources and whatever stands beside them - the constructors'
         markers on the first render, the response's violations on the second; $context the URIs, the constructors and
         the metadata. The shell's own body is replaced, as it would order the two by label. -->
    <xsl:function name="ldh:view-instance-form" as="element()*">
        <xsl:param name="doc" as="document-node()"/>
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="this" select="$context('this')" as="xs:anyURI"/>
        <xsl:variable name="object-metadata" select="if (map:contains($context, 'object-metadata')) then $context('object-metadata') else ()" as="document-node()?"/>

        <xsl:apply-templates select="$doc" mode="ac:ResourceForm">
            <xsl:with-param name="method" select="'put'"/>
            <xsl:with-param name="action" select="ldh:href($doc-uri)" as="xs:anyURI" tunnel="yes"/>
            <xsl:with-param name="form-actions-class" select="'ldh-form-bar'" as="xs:string?"/>
            <xsl:with-param name="show-close-button" select="true()"/>
            <xsl:with-param name="classes" select="()"/>
            <xsl:with-param name="type-metadata" select="$context('type-metadata')" tunnel="yes"/>
            <xsl:with-param name="property-metadata" select="$context('property-metadata')" tunnel="yes"/>
            <xsl:with-param name="constructors" select="$context('constructors')" tunnel="yes"/>
            <xsl:with-param name="constraints" select="$context('constraints')" tunnel="yes"/>
            <xsl:with-param name="shapes" select="$context('shapes')" tunnel="yes"/>
            <xsl:with-param name="base-uri" select="$doc-uri" tunnel="yes"/>
            <xsl:with-param name="body" as="node()*">
                <xsl:apply-templates select="$doc/rdf:RDF/*" mode="ldh:Exception"/>

                <xsl:for-each select="($doc/rdf:RDF/*[@rdf:about = $doc-uri], $doc/rdf:RDF/*[@rdf:about = $this])">
                    <xsl:apply-templates select="." mode="ac:ResourceForm">
                        <!-- the shell's tunnel parameters do not reach a body given to it, so the ones the fieldsets read are passed here too -->
                        <xsl:with-param name="action" select="ldh:href($doc-uri)" as="xs:anyURI" tunnel="yes"/>
                        <xsl:with-param name="base-uri" select="$doc-uri" tunnel="yes"/>
                        <xsl:with-param name="inline" select="false()" tunnel="yes"/>
                        <xsl:with-param name="constructor" select="if (@rdf:about = $doc-uri) then $context('document-constructed-doc') else $context('constructed-doc')" tunnel="yes"/>
                        <xsl:with-param name="constructors" select="$context('constructors')" tunnel="yes"/>
                        <xsl:with-param name="constraints" select="$context('constraints')" tunnel="yes"/>
                        <xsl:with-param name="shapes" select="$context('shapes')" tunnel="yes"/>
                        <xsl:with-param name="type-metadata" select="$context('type-metadata')" tunnel="yes"/>
                        <xsl:with-param name="property-metadata" select="$context('property-metadata')" tunnel="yes"/>
                        <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                        <xsl:with-param name="required" select="true()" tunnel="yes"/>
                        <xsl:with-param name="containment-editable" select="boolean(@rdf:about = $doc-uri)" tunnel="yes"/>
                    </xsl:apply-templates>
                </xsl:for-each>
            </xsl:with-param>
        </xsl:apply-templates>
    </xsl:function>

    <!-- Terminal callback for the add-instance onclick chain. Renders the document and the entity as one form, method='put' targeting the new document: the RDF/POST body then describes both, and the PUT creates the document around the entity. Stamps the linkage metadata on the modal element so the submit and response handlers (separate events) can read it. -->
    <xsl:function name="ldh:render-view-instance-modal-form" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="content-body" select="$context('content-body')" as="element()"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="this" select="$context('this')" as="xs:anyURI"/>
        <xsl:variable name="for-class" select="$context('for-class')" as="xs:anyURI"/>
        <xsl:variable name="instance-doc" select="$context('instance-doc')" as="document-node()"/>
        <xsl:variable name="document-doc" select="$context('document-doc')" as="document-node()"/>

        <xsl:message>ldh:render-view-instance-modal-form</xsl:message>

        <xsl:for-each select="$content-body">
            <!-- the two instances and their constructors' markers in one document; prototype-only object bnodes are suppressed by resource.xsl -->
            <xsl:variable name="form-doc" as="document-node()">
                <xsl:document>
                    <rdf:RDF>
                        <xsl:copy-of select="$document-doc/rdf:RDF/*"/>
                        <xsl:copy-of select="$instance-doc/rdf:RDF/*"/>
                    </rdf:RDF>
                </xsl:document>
            </xsl:variable>
            <xsl:variable name="form" select="ldh:view-instance-form($form-doc, $context)" as="element()*"/>


            <!-- a modal takes over from the chrome that opened it: a drop-down the pick came from is dismissed here, once its own handler has run -->
            <xsl:apply-templates select="ixsl:page()//*[contains-token(@class, 'ac-menu-anchor')][contains-token(@class, 'is-open')] | ixsl:page()//*[contains-token(@class, 'ldh-form-actions-wrap')][contains-token(@class, 'is-open')]" mode="ldh:CloseMenu"/>
            <xsl:result-document href="?." method="ixsl:append-content">
                <div class="ac-backdrop pos-top modal modal-constructor" about="{$doc-uri}" typeof="{$for-class}"> <!-- @about identifies the new document URL (uniform with the other modals so submit handlers can read $block/@about); the instance URI travels on @data-instance -->
                    <xsl:apply-templates select="." mode="ldh:Modal">
                        <xsl:with-param name="body" as="item()*">

                            <xsl:copy-of select="$form"/>
                        
                        </xsl:with-param>
                    </xsl:apply-templates>
                </div>
            </xsl:result-document>

            <xsl:for-each select="./div[contains-token(@class, 'modal-constructor')][@about = $doc-uri]">
                <ixsl:set-attribute name="data-property" select="string($context('view-property'))" object="."/>
                <xsl:if test="$context('view-inverse')">
                    <ixsl:set-attribute name="data-inverse" select="'true'" object="."/>
                </xsl:if>
                <ixsl:set-attribute name="data-about" select="string($context('view-about'))" object="."/>
                <ixsl:set-attribute name="data-instance" select="string($this)" object="."/>
                <ixsl:set-attribute name="data-block-id" select="$context('view-block-id')" object="."/>
            </xsl:for-each>

            <!-- add event listeners to the descendants of the form -->
            <xsl:if test="id($form/@id, ixsl:page())">
                <xsl:apply-templates select="id($form/@id, ixsl:page())" mode="ldh:RenderRowForm"/>
            </xsl:if>
        </xsl:for-each>
    </xsl:function>

    <!-- Submit the creation modal form. The PUT creates the document around the entity, and the form describes both:
         the document's type, title, description, topic and containment are its fields (the graph store strips the
         containment and asserts it from the URI, with the created/creator/owner provenance). What the form does not
         supply is the title, when left empty: it is derived from the entity's label, so the common case stays one
         field. A document with no container named has nowhere to go and is not sent: the containment field is marked.

         An inverse view additionally ships its linking triple <new> <property> <about> here, because that
         triple belongs in the new document's graph; a forward view's <about> <property> <new> belongs in
         the current document and is PATCHed there by the response callback. -->
    <xsl:template match="div[contains-token(@class, 'modal-constructor')][@data-property]//form[tokenize(@class, ' ') = ('ldh-prop-form', 'ldh-edit-form')][upper-case(@method) = 'PUT']" mode="ixsl:onsubmit" priority="3"> <!-- prioritize over modal.xsl -->
        <xsl:param name="elements" select=".//input | .//textarea | .//select" as="element()*"/>
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="modal" select="ancestor::div[contains-token(@class, 'modal-constructor')][1]" as="element()"/>
        <xsl:variable name="doc-uri" select="xs:anyURI($modal/@about)" as="xs:anyURI"/>
        <xsl:variable name="instance" select="xs:anyURI($modal/@data-instance)" as="xs:anyURI"/>
        <!-- the document's containment field, and whether a container is committed in it (a chip, not text in the lookup) -->
        <xsl:variable name="containment" select="(.//div[contains-token(@class, 'ldh-prop-group')][input[@name = 'pu'][@value = '&sioc;has_container']])[1]" as="element()?"/>

        <xsl:choose>
            <xsl:when test="exists($containment) and not($containment//span[contains-token(@class, 'ac-cb-committed')]//input[@name = 'ou'])">
                <ixsl:set-attribute name="class" select="ldh:set-token($containment/@class, 'is-violation', true())" object="$containment"/>
                <xsl:for-each select="($containment//input[contains-token(@class, 'resource-combobox')])[1]">
                    <xsl:sequence select="ixsl:call(., 'focus', [])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>
            </xsl:when>
            <xsl:otherwise>
                <!-- pre-process form before submitting it: syncs input values, so it must precede ldh:parse-rdf-post -->
                <xsl:apply-templates select="." mode="ldh:FormPreSubmit"/>
                <xsl:variable name="triples" select="ldh:parse-rdf-post($elements)" as="element()*"/>
                <xsl:variable name="descriptions" select="ldh:triples-to-descriptions($triples)" as="element()*"/>
                <xsl:variable name="link-triple" as="element()?">
                    <xsl:if test="$modal/@data-inverse">
                        <xsl:sequence select="ldh:triple-node(ldh:typed-term-node('namedNode', string($instance), ()), ldh:typed-term-node('namedNode', string($modal/@data-property), ()), ldh:typed-term-node('namedNode', string($modal/@data-about), ()))"/>
                    </xsl:if>
                </xsl:variable>

                <!-- The title left empty is derived from the topic, read with the same ac:label chain that renders the
                     entity everywhere else. That chain answers for any URI resource, falling back to the '#id…'
                     fragment when no label property is there to read, so it is applied to the properties alone:
                     the vocabulary templates are then the only ones that can match and an unlabelled topic
                     yields no title rather than a minted one. Untagged, as document titles are throughout the
                     platform, even where the topic's own label carries a language. -->
                <xsl:variable name="topic" as="document-node()">
                    <xsl:document>
                        <xsl:for-each select="$descriptions[@rdf:about = $instance]">
                            <xsl:copy>
                                <xsl:copy-of select="*"/>
                            </xsl:copy>
                        </xsl:for-each>
                    </xsl:document>
                </xsl:variable>
                <xsl:variable name="title" as="xs:string*">
                    <xsl:apply-templates select="$topic/*" mode="ac:label"/>
                </xsl:variable>

                <xsl:variable name="doc-triples" as="element()*">
                    <xsl:if test="not($descriptions[@rdf:about = $doc-uri]/dct:title) and exists($title)">
                        <xsl:sequence select="ldh:triple-node(ldh:typed-term-node('namedNode', string($doc-uri), ()), ldh:typed-term-node('namedNode', '&dct;title', ()), ldh:typed-term-node('literal', string($title[1]), ()))"/>
                    </xsl:if>
                </xsl:variable>

                <xsl:next-match>
                    <xsl:with-param name="callback" select="ldh:view-instance-form-response#1"/>
                    <!-- append the derived title and the inverse linking triple to the $request-body sent with the request, but not to the $resources rendered afterwards -->
                    <xsl:with-param name="request-body" as="document-node()">
                        <xsl:document>
                            <rdf:RDF>
                                <xsl:sequence select="ldh:triples-to-descriptions(($triples, $link-triple, $doc-triples))"/>
                            </rdf:RDF>
                        </xsl:document>
                    </xsl:with-param>
                </xsl:next-match>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- Per-flow callback for the inline creation PUT response. On 201 Created: close the modal, establish the forward linking triple (inverse ones shipped in the PUT body), refresh the view. Everything else delegates to the plain constructor modal flow (violation re-render, error alert). -->
    <xsl:function name="ldh:view-instance-form-response" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>

        <xsl:message>ldh:view-instance-form-response</xsl:message>

        <xsl:choose>
            <xsl:when test="$response?status = 201 and map:contains($response?headers, 'location')">
                <xsl:variable name="modal" select="$context('block')" as="element()"/>
                <!-- read the linkage metadata off the modal before removing it -->
                <xsl:variable name="property" select="$modal/@data-property" as="xs:string"/>
                <xsl:variable name="inverse" select="exists($modal/@data-inverse)" as="xs:boolean"/>
                <xsl:variable name="about" select="$modal/@data-about" as="xs:string"/>
                <xsl:variable name="instance" select="$modal/@data-instance" as="xs:string"/>
                <xsl:variable name="block-id" select="$modal/@data-block-id" as="xs:string"/>
                <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
                <!-- the container the new document went in: the view's next Create prefills it, where the rows had not
                     determined one when the button was rendered (the first concept of an empty scheme). The container
                     chain runs on the initial load alone and a refresh re-queries the rows only, so without this the
                     second form opened on an empty lookup again -->
                <xsl:variable name="created-container" select="xs:anyURI(replace($modal/@about, '[^/]+/$', ''))" as="xs:anyURI"/>
                <xsl:sequence select="ixsl:call($modal, 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
                <xsl:for-each select="id($block-id, ixsl:page())//button[contains-token(@class, 'add-instance')][not(@data-container)]">
                    <ixsl:set-attribute name="data-container" select="$created-container"/>
                </xsl:for-each>

                <xsl:choose>
                    <!-- inverse linking triple already shipped inside the PUT body: refresh straight away. The cursor stays 'progress' (set on form submit) until ldh:render-view restores it -->
                    <xsl:when test="$inverse">
                        <xsl:sequence select="ldh:refresh-view($block-id)"/>
                    </xsl:when>
                    <!-- forward: INSERT the linking triple into the current document, then refresh -->
                    <xsl:otherwise>
                        <xsl:variable name="update-string" select="replace($ldh:view-instance-link-string, '$about', '&lt;' || $about || '&gt;', 'q')" as="xs:string"/>
                        <xsl:variable name="update-string" select="replace($update-string, '$property', '&lt;' || $property || '&gt;', 'q')" as="xs:string"/>
                        <xsl:variable name="update-string" select="replace($update-string, '$this', '&lt;' || $instance || '&gt;', 'q')" as="xs:string"/>
                        <xsl:variable name="etag" select="ldh:document-etag($doc-uri)" as="xs:string"/>
                        <!-- If-Match header checks preconditions, i.e. that the graph has not been modified in the meanwhile -->
                        <xsl:variable name="link-request" select="map{ 'method': 'PATCH', 'href': ldh:href($doc-uri, map{}), 'media-type': 'application/sparql-update', 'body': $update-string, 'headers': map{ 'If-Match': $etag, 'Accept': 'application/rdf+xml', 'Cache-Control': 'no-cache' } }" as="map(*)"/>
                        <xsl:variable name="link-context" as="map(*)" select="map{ 'request': $link-request, 'doc-uri': $doc-uri, 'block-id': $block-id }"/>

                        <ixsl:promise select="
                            ixsl:http-request($link-context('request')) =>
                                ixsl:then(ldh:rethread-response($link-context, ?)) =>
                                ixsl:then(ldh:handle-response#1) =>
                                ixsl:then(ldh:view-instance-link-response#1)
                            "
                            on-failure="ldh:promise-failure((id($block-id, ixsl:page())//div[contains-token(@class, 'main')])[1], 'resource-not-linked', ?)"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>
            <!-- a refused save: the whole form again, both resources, which the plain modal flow would not keep -->
            <xsl:when test="$response?status = (400, 422) and starts-with($response?media-type, 'application/rdf+xml') and not(ldh:is-uri-syntax-violation($response))">
                <xsl:sequence select="ldh:view-instance-form-violation($context)"/>
            </xsl:when>
            <!-- 200/204 and errors take the same path as the plain constructor modal flow -->
            <xsl:otherwise>
                <xsl:sequence select="ldh:constructor-form-response($context)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- The refused save's re-render, from what was submitted and what the response says about it. The shared
         ldh:modal-form-submit-violation reads the types off the response body, which describes the violating resources
         alone, so a violation of the entity would come back as a form of the entity alone, the document's half and
         its typed-in title gone. This one asks the metadata for both resources, reloads both constructors, and renders
         the submitted form again with the violations beside it. -->
    <xsl:function name="ldh:view-instance-form-violation" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="modal" select="$context('block')" as="element()"/>
        <xsl:variable name="body" select="$context('response')?body" as="document-node()"/>
        <xsl:variable name="resources" select="$context('resources')" as="document-node()"/>
        <xsl:variable name="doc-uri" select="xs:anyURI($modal/@about)" as="xs:anyURI"/>
        <xsl:variable name="this" select="xs:anyURI($modal/@data-instance)" as="xs:anyURI"/>
        <xsl:variable name="entity-class" select="xs:anyURI($modal/@typeof)" as="xs:anyURI"/>
        <xsl:variable name="submitted" select="$resources/rdf:RDF/*[@rdf:about = ($doc-uri, $this)]" as="element()*"/>

        <xsl:message>ldh:view-instance-form-violation</xsl:message>

        <xsl:variable name="new-context" as="map(*)" select="map:merge((
            $context,
            map{
                'doc-uri': $doc-uri,
                'this': $this,
                'entity-class': $entity-class,
                'for-class': $entity-class,
                'body': $body,
                'types': distinct-values($submitted/rdf:type/@rdf:resource),
                'endpoint': sd:endpoint(),
                'property-uris': distinct-values($submitted/*/concat(namespace-uri(), local-name())),
                'object-uris': distinct-values($submitted/*/@rdf:resource[not(key('resources', ., $resources))]),
                'render-fn': ldh:render-view-instance-form-violation#2
            }
        ), map{ 'duplicates': 'use-last' })"/>
        <xsl:variable name="pairs" as="array(*)" select="array:join(($ldh:view-instance-constructor-pairs, [
              [ ldh:load-type-metadata#1,     'type-metadata-request',     'type-metadata-response',     ldh:set-type-metadata#1 ],
              [ ldh:load-property-metadata#1, 'property-metadata-request', 'property-metadata-response', ldh:set-property-metadata#1 ],
              [ ldh:load-constraints#1,       'constraints-request',       'constraints-response',       ldh:set-constraints#1 ],
              [ ldh:load-constructors#1,      'constructors-request',      'constructors-response',      ldh:set-constructors#1 ],
              [ ldh:load-object-metadata#1,   'metadata-request',          'metadata-response',          ldh:set-object-metadata#1 ],
              [ ldh:load-object-metadata#1,   'ns-metadata-request',       'ns-metadata-response',       ldh:set-object-metadata-ns#1 ]
            ]))"/>

        <ixsl:promise select="ixsl:resolve($new-context) =>
            ixsl:then(ldh:fire-load-set-parallel(?, $pairs)) =>
            ixsl:then(ldh:merge-object-metadata#1) =>
            ixsl:then(ldh:render-modal-form-violation#1) =>
            ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($context('form'), 'form-not-loaded', ?)"/>
    </xsl:function>

    <!-- the render ldh:render-modal-form-violation calls: the submitted resources, with what the response says beside
         them - its violations and their sources, never its copy of the resources, which the form as submitted describes better -->
    <xsl:function name="ldh:render-view-instance-form-violation" as="element()*">
        <xsl:param name="body" as="document-node()"/>
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="this" select="$context('this')" as="xs:anyURI"/>
        <xsl:variable name="form-doc" as="document-node()">
            <xsl:document>
                <rdf:RDF>
                    <xsl:copy-of select="$context('resources')/rdf:RDF/*[@rdf:about = ($doc-uri, $this)]"/>
                    <xsl:copy-of select="$body/rdf:RDF/*[not(@rdf:about = ($doc-uri, $this))]"/>
                </rdf:RDF>
            </xsl:document>
        </xsl:variable>

        <xsl:sequence select="ldh:view-instance-form($form-doc, $context)"/>
    </xsl:function>

    <!-- callback for the forward linking triple PATCH -->
    <xsl:function name="ldh:view-instance-link-response" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="block-id" select="$context('block-id')" as="xs:string"/>

        <xsl:message>ldh:view-instance-link-response</xsl:message>

        <xsl:choose>
            <xsl:when test="$response?status = (200, 204)">
                <xsl:variable name="etag" select="$response?headers?etag" as="xs:string?"/>
                <xsl:if test="$etag">
                    <!-- store ETag header value under window.LinkedDataHub.etags[$doc-uri] so subsequent edits of the current document don't fail preconditions -->
                    <xsl:sequence select="ldh:set-document-etag($doc-uri, $etag)"/>
                </xsl:if>

                <!-- the cursor stays 'progress' (set on form submit) until ldh:render-view restores it -->
                <xsl:sequence select="ldh:refresh-view($block-id)"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ldh:response-error($response)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Re-query the view block's results with fresh data (Cache-Control: no-cache). Rebuilds the request context from the contents cache like the pager/order/mode listeners do: the view's RDFa (spin:query) is replaced by the toolbar on the initial render, so re-entering ldh:RenderRow would no longer match the view template -->
    <xsl:function name="ldh:refresh-view" as="item()*" ixsl:updating="yes">
        <xsl:param name="block-id" as="xs:string"/>

        <xsl:message>ldh:refresh-view block-id: '<xsl:value-of select="$block-id"/>' matched views: <xsl:value-of select="count((id($block-id, ixsl:page())//div[@typeof = '&ldh;View'])[1])"/></xsl:message>

        <!-- shape-agnostic: the typed div sits at a different depth depending on whether the block is a row's card or an ldh:Object embed; document order keeps [1] on the block's own typed div even when sub-views are injected inside its results -->
        <xsl:for-each select="(id($block-id, ixsl:page())//div[@typeof = '&ldh;View'])[1]">
            <xsl:variable name="container" select="." as="element()"/>
            <xsl:variable name="cache" select="ldh:view-cache($container)" as="item()"/>
            <xsl:message>ldh:refresh-view cache found: <xsl:value-of select="exists($cache)"/></xsl:message>
            <xsl:variable name="select-string" select="ixsl:get($cache, 'select-string')" as="xs:string"/>
            <xsl:variable name="select-xml" select="ixsl:get($cache, 'select-xml')" as="document-node()"/>
            <xsl:variable name="initial-var-name" select="ixsl:get($cache, 'initial-var-name')" as="xs:string"/>
            <xsl:variable name="endpoint" select="ixsl:get($cache, 'endpoint')" as="xs:anyURI"/>
            <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string"/>
            <xsl:variable name="active-mode" select="map:get($ldh:class-modes, $active-class)" as="xs:anyURI"/>

            <xsl:variable name="view-context" as="map(*)">
                <xsl:call-template name="ldh:RenderView">
                    <xsl:with-param name="container" select="$container"/>
                    <xsl:with-param name="active-mode" select="$active-mode"/>
                    <xsl:with-param name="select-string" select="$select-string"/>
                    <xsl:with-param name="select-xml" select="$select-xml"/>
                    <xsl:with-param name="initial-var-name" select="$initial-var-name"/>
                    <xsl:with-param name="endpoint" select="$endpoint"/>
                    <xsl:with-param name="refresh-content" select="true()"/>
                    <xsl:with-param name="cache" select="$cache"/>
                </xsl:call-template>
            </xsl:variable>
            <xsl:variable name="context" select="map:merge((map{ 'block': $container }, $view-context))" as="map(*)"/>

            <ixsl:promise select="
                ixsl:resolve($context) =>
                    ixsl:then(ldh:view-results-thunk#1) =>
                    ixsl:finally(ldh:reset-cursor#0)"
                on-failure="ldh:promise-failure($container, 'results-not-loaded', ?)"/>
        </xsl:for-each>
    </xsl:function>

</xsl:stylesheet>
