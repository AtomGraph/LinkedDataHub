<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY rdfs   "http://www.w3.org/2000/01/rdf-schema#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY acl    "http://www.w3.org/ns/auth/acl#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY foaf   "http://xmlns.com/foaf/0.1/">
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
]>
<xsl:stylesheet version="3.0"
xmlns="http://www.w3.org/1999/xhtml"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:lds="&lds;"
xmlns:ixsl="http://saxonica.com/ns/interactiveXSLT"
xmlns:prop="http://saxonica.com/ns/html-property"
xmlns:xhtml="http://www.w3.org/1999/xhtml"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:array="http://www.w3.org/2005/xpath-functions/array"
xmlns:ac="&ac;"
xmlns:ldh="&ldh;"
xmlns:rdf="&rdf;"
xmlns:rdfs="&rdfs;"
xmlns:acl="&acl;"
xmlns:sd="&sd;"
xmlns:foaf="&foaf;"
extension-element-prefixes="ixsl"
exclude-result-prefixes="#all"
>

    <!-- TEMPLATES -->

    <!-- hide type control -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;Object']" mode="ldh:TypeControl" priority="1">
        <xsl:next-match>
            <xsl:with-param name="hidden" select="true()"/>
        </xsl:next-match>
    </xsl:template>
    
    <!-- provide a property label which otherwise would default to local-name() client-side (since $property-metadata is not loaded) -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;Object']/rdfs:label | *[rdf:type/@rdf:resource = '&ldh;Object']/ac:mode" mode="ac:FormControl">
        <xsl:next-match>
            <xsl:with-param name="label" select="ac:property-label(.)"/>
        </xsl:next-match>
    </xsl:template>
    
    <!-- object block (RDF resource) -->
    
    <xsl:template match="*[@typeof = '&ldh;Object'][descendant::*[@property = '&rdf;value'][@resource]]" mode="ldh:RowHook" as="function(item()?) as map(*)">
        <xsl:param name="block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()"/>
        <xsl:param name="about" select="$block/@about" as="xs:anyURI"/>
        <xsl:param name="block-uri" select="$about" as="xs:anyURI"/>
        <xsl:param name="container" select="." as="element()"/>
        <xsl:param name="resource-uri" select="descendant::*[@property = '&rdf;value']/@resource" as="xs:anyURI?"/>
        <xsl:param name="graph" select="descendant::*[@property = '&ldh;graph']/@resource" as="xs:anyURI?"/>
        <xsl:param name="mode" select="descendant::*[@property = '&ac;mode']/@resource" as="xs:anyURI?"/>
        <xsl:param name="refresh-content" as="xs:boolean?"/>
        <!-- empty by default: the loaded document's own acl:mode Link headers decide in ldh:block-object-value-response; a caller passes an explicit value only to force the button off (or on) -->
        <xsl:param name="show-edit-button" as="xs:boolean?"/>
        <!-- the pane's endpoint, carried in the context so the metadata fetch below does not read the window -->
        <xsl:param name="endpoint" select="(ancestor::div[contains-token(@class, 'ldh-pane')], ldh:active-pane())[1]/@data-endpoint/xs:anyURI(.)" as="xs:anyURI?"/>

        <xsl:variable name="base-uri" select="($graph, ac:document-uri($resource-uri))[1]" as="xs:anyURI"/>
        <!-- stamp the loaded document's URI on the persistent container: ldh:base-uri() resolves it for every
             descendant - the read rows and the edit form that later replaces them - so handlers fetch and PATCH
             the document (or ldh:graph) this content actually came from, not the page's -->
        <ixsl:set-attribute name="data-base-uri" select="$base-uri" object="$container"/>
        <xsl:variable name="request-uri" select="ldh:href($base-uri, map{})" as="xs:anyURI"/>

        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
        <xsl:variable name="context" as="map(*)" select="
          map{
            'request': $request,
            'block': $block,
            'container': $container,
            'resource-uri': $resource-uri,
            'mode': $mode,
            'show-edit-button': $show-edit-button,
            'endpoint': $endpoint
          }"/>
        
        <xsl:sequence select="
            ldh:load-block#3(
                $context,
                ldh:object-self-thunk#1,
                ?
            )
        "/>
    </xsl:template>
    
    <!-- this is the one thunk you hand to load-block#4 -->
    <xsl:function name="ldh:object-self-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:message>ldh:object-self-thunk</xsl:message>
        
        <!-- Check for self-reference and handle it early -->
        <xsl:variable name="resource-uri" select="$context('resource-uri')" as="xs:anyURI"/>
        <xsl:variable name="block" select="$context('block')" as="element()"/>
        <xsl:variable name="about" select="$block/@about" as="xs:anyURI"/>
        
        <xsl:choose>
            <xsl:when test="$resource-uri = $about">
                <!-- self-reference detected - render error and return resolved context -->
                <xsl:variable name="container" select="$context('container')" as="element()"/>
                <xsl:sequence select="ldh:render-block-error($container, 'block-self-reference', 'block-self-reference-explanation', $resource-uri, ())"/>
                <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
                <xsl:sequence select="ixsl:resolve($context)"/>
            </xsl:when>
            <xsl:otherwise>
                <!-- normal processing -->
                <xsl:sequence select="
                    ixsl:resolve($context) =>
                        ixsl:then(ldh:object-value-thunk#1) =>
                        ixsl:then(ldh:object-embed-thunk#1) =>
                        ixsl:then(ldh:object-metadata-thunk#1)
                "/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>
    
    <!-- only the first HTTP → query‐response lives here -->
    <xsl:function name="ldh:object-value-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:message>ldh:object-value-thunk</xsl:message>
        <xsl:sequence select="
            ixsl:http-request($context('request')) =>
                ixsl:then(ldh:rethread-response($context, ?)) =>
                ixsl:then(ldh:handle-response#1) =>
                ixsl:then(ldh:block-object-value-response#1)
        "/>
    </xsl:function>

    <!-- absence of 'object-metadata-request' is the contract signal from ldh:block-object-value-response that this block's content was already rendered (404/406/200-without-resource) and no metadata fetch is needed; resolve through so the outer ldh:load-block chain still completes -->
    <xsl:function name="ldh:object-metadata-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:message>ldh:object-metadata-thunk</xsl:message>
        <xsl:choose>
            <xsl:when test="map:contains($context, 'object-metadata-request')">
                <xsl:sequence select="
                    ixsl:http-request($context('object-metadata-request')) =>
                        ixsl:then(ldh:rethread-response($context, ?, 'object-metadata-response')) =>
                        ixsl:then(ldh:handle-response(?, 'object-metadata-response')) =>
                        ixsl:then(ldh:http-request-threaded(?, 'ns-object-metadata-request', 'ns-object-metadata-response')) =>
                        ixsl:then(ldh:handle-response(?, 'ns-object-metadata-response')) =>
                        ixsl:then(ldh:block-object-metadata-response#1) =>
                        ixsl:then(ldh:block-object-apply#1) =>
                        ixsl:then(ldh:invoke-factory#1)
                "/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ixsl:resolve($context)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>
    
    <!-- absence of 'embed-request' means the value was RDF (or failed) and ldh:block-object-value-response already decided the block; resolve through -->
    <xsl:function name="ldh:object-embed-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:message>ldh:object-embed-thunk</xsl:message>
        <xsl:choose>
            <xsl:when test="map:contains($context, 'embed-request')">
                <xsl:sequence select="
                    ixsl:http-request($context('embed-request')) =>
                        ixsl:then(ldh:rethread-response($context, ?, 'embed-response')) =>
                        ixsl:then(ldh:handle-response(?, 'embed-response')) =>
                        ixsl:then(ldh:block-object-embed-response#1)
                "/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ixsl:resolve($context)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- embeds a value with no RDF representation by its media type: an image as <img>, which the browser loads as a
         subresource, where an <object> is a nested browsing context that an origin's frame-ancestors or X-Frame-Options
         refuses (Firefox honours them for an image in an <object>). Anything else stays an <object>, typed when known -->
    <xsl:function name="ldh:block-object-embed-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('embed-response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="resource-uri" select="$context('resource-uri')" as="xs:anyURI"/>
        <!-- fetch() lower-cases header names; a failed HEAD leaves the type unknown, and the <object> to the browser -->
        <xsl:variable name="media-type" select="if ($response?status = 200) then $response?headers?('content-type') ! normalize-space(substring-before(. || ';', ';'))[.] else ()" as="xs:string?"/>
        <xsl:message>ldh:block-object-embed-response</xsl:message>

        <xsl:for-each select="$container">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <div class="main ldh-block-body">
                    <xsl:choose>
                        <xsl:when test="starts-with($media-type, 'image/')">
                            <img src="{$resource-uri}" alt="{$resource-uri}"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <object data="{$resource-uri}">
                                <xsl:if test="$media-type">
                                    <xsl:attribute name="type" select="$media-type"/>
                                </xsl:if>
                            </object>
                        </xsl:otherwise>
                    </xsl:choose>
                </div>
            </xsl:result-document>
        </xsl:for-each>

        <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
        <xsl:sequence select="map:remove($context, 'embed-request')"/>
    </xsl:function>

    <xsl:function name="ldh:invoke-factory" as="item()*" ixsl:updating="yes">
        <xsl:param name="factory" as="function(item()?) as item()*?"/>
        <xsl:message>ldh:invoke-factory</xsl:message>
        <xsl:sequence select="$factory(())"/>
    </xsl:function>

    <xsl:function name="ldh:block-object-value-response" as="item()" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="block" select="$context('block')" as="element()"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="resource-uri" select="$context('resource-uri')" as="xs:anyURI"/>
        <xsl:variable name="mode" select="$context('mode')" as="xs:anyURI?"/>
        <xsl:variable name="show-edit-button" select="$context('show-edit-button')" as="xs:boolean?"/>

        <xsl:message>ldh:block-object-value-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <!-- the loaded document's own acl:mode Link headers decide the edit affordance (same parsing as ldh:set-container-acl-modes; ProxyRequestFilter forwards them for remote documents) unless the caller forced a value -->
                    <xsl:variable name="acl-modes" select="ldh:link-targets(?headers?link, '&acl;mode')" as="xs:anyURI*"/>
                    <xsl:variable name="show-edit-button" select="($show-edit-button, $acl-modes = '&acl;Write')[1]" as="xs:boolean"/>
                    <!-- the loaded document's sd:endpoint Link header names the store its blocks query: a dataspace answers with one, the ontology (whence the built-in views come) with none. Stamped beside data-base-uri so ldh:query-endpoint() finds it from any descendant, and cleared when absent so a re-render cannot inherit a stale one -->
                    <xsl:variable name="endpoint" select="ldh:link-targets(?headers?link, '&sd;endpoint')[1]" as="xs:anyURI?"/>
                    <xsl:choose>
                        <xsl:when test="$endpoint">
                            <ixsl:set-attribute name="data-endpoint" select="$endpoint" object="$container"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <ixsl:remove-attribute name="data-endpoint" object="$container"/>
                        </xsl:otherwise>
                    </xsl:choose>

                    <xsl:for-each select="?body">
                        <xsl:variable name="resource" select="key('resources', $resource-uri)" as="element()?"/>
                        <xsl:choose>
                            <!-- only attempt to load object metadata for local resources -->
                            <xsl:when test="$resource">
                                <xsl:variable name="object-uris" select="distinct-values($resource/*/@rdf:resource[starts-with(., lds:base())][not(key('resources', ., root($resource)))])" as="xs:string*"/>
                                <xsl:variable name="values" select="' VALUES $this { ' || string-join(for $uri in $object-uris return '&lt;' || $uri || '&gt;', ' ') || ' }'" as="xs:string"/>
                                <xsl:variable name="query-string" select="$ldh:object-metadata-query || $values" as="xs:string"/>
                                <xsl:variable name="request" select="map{ 'method': 'POST', 'href': ldh:href($context('endpoint')), 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                                <!-- second request resolves ontology-term object labels (rdf:type/class values etc.) from the /ns endpoint; merged with the /sparql result in ldh:block-object-metadata-response -->
                                <xsl:variable name="ns-query-string" select="$ldh:object-metadata-ns-query || $values" as="xs:string"/>
                                <xsl:variable name="ns-request" select="map{ 'method': 'POST', 'href': ldh:href(resolve-uri('ns', lds:base())), 'media-type': 'application/sparql-query', 'body': $ns-query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                                <xsl:sequence select="map:put(map:merge(($context, map{
                                    'object-metadata-request': $request,
                                    'ns-object-metadata-request': $ns-request,
                                    'resource': $resource
                                })), 'show-edit-button', $show-edit-button)"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <!-- the fetch succeeded, so there is no HTTP failure to report in the technical detail -->
                                <xsl:sequence select="ldh:render-block-error($container, 'block-resource-not-described', 'block-resource-not-described-explanation', $resource-uri, ())"/>

                                <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
                                <xsl:sequence select="$context"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:for-each>
                </xsl:when>
                <xsl:when test="?status = 406">
                    <!-- no RDF representation: ask what the value is instead (the proxy forwards the upstream Content-Type to a HEAD that accepts anything), so ldh:block-object-embed-response can embed an image as one -->
                    <xsl:sequence select="map:put($context, 'embed-request', map{ 'method': 'HEAD', 'href': $context('request')?href, 'headers': map{ 'Accept': '*/*' } })"/>
                </xsl:when>
                <!-- the value may not be read: what to say is up to what the value is, as far as the page itself says - its
                     types in the document's RDFa carriers (ldh:DocumentMetadata, document.xsl) - so ldh:BlockValueRefused is
                     applied to the value as the page describes it, by default today's block error. A template that says
                     something else, and that the refusal is no failure, returns false() -->
                <xsl:when test="?status = 403">
                    <xsl:variable name="value" as="element()">
                        <rdf:Description rdf:about="{$resource-uri}">
                            <xsl:for-each select="distinct-values($block/ancestor::div[contains-token(@class, 'document-body')][1]/descendant::link[@about = $resource-uri][@property = '&rdf;type']/@resource)">
                                <rdf:type rdf:resource="{.}"/>
                            </xsl:for-each>
                        </rdf:Description>
                    </xsl:variable>
                    <xsl:variable name="failed" as="xs:boolean">
                        <xsl:apply-templates select="$value" mode="ldh:BlockValueRefused">
                            <xsl:with-param name="container" select="$container"/>
                            <xsl:with-param name="response" select="$response"/>
                        </xsl:apply-templates>
                    </xsl:variable>

                    <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:if test="$failed">
                        <xsl:sequence select="
                            error(
                              QName('&ldh;', 'ldh:HTTPError'),
                              concat('HTTP ', ?status, ' returned: ', ?message),
                              $response
                            )
                        "/>
                    </xsl:if>

                    <xsl:sequence select="$context"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:sequence select="ldh:render-block-error($container, 'block-resource-not-loaded', ldh:http-error-key($response), $resource-uri, $response)"/>

                    <xsl:sequence select="ldh:end-block-loading($context, ())[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="
                        error(
                          QName('&ldh;', 'ldh:HTTPError'),
                          concat('HTTP ', ?status, ' returned: ', ?message),
                          $response
                        )
                    "/>

                    <xsl:sequence select="$context"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>        
    </xsl:function>
    
    <!-- an object block whose value may not be read: the block's error, as for any other failed read. A stylesheet that
         knows the value's type may say something else (client/chat.xsl does for a conversation); a template returns whether
         the refusal is a failure of the block -->
    <xsl:template match="*" mode="ldh:BlockValueRefused" as="xs:boolean">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="response" as="map(*)"/>

        <xsl:sequence select="ldh:render-block-error($container, 'block-resource-not-loaded', ldh:http-error-key($response), xs:anyURI(@rdf:about), $response)"/>
        <xsl:sequence select="true()"/>
    </xsl:template>

 <!-- replaces the block with a row -->
    
    <xsl:function name="ldh:block-object-metadata-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('object-metadata-response')" as="map(*)"/>
        <xsl:variable name="block" select="$context('block')" as="element()"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="resource" select="$context('resource')" as="element()?"/>
        <xsl:variable name="mode" select="$context('mode')" as="xs:anyURI?"/>
        <xsl:variable name="show-edit-button" select="$context('show-edit-button')" as="xs:boolean?"/>

        <xsl:message>ldh:block-object-metadata-response $block/@about: <xsl:value-of select="$block/@about"/>

        </xsl:message>
        
        <xsl:choose>
            <xsl:when test="$resource">
                <xsl:for-each select="$response">
                    <!-- merge the /sparql object-metadata with the /ns ontology-term labels (ldh:MergeRDF via ldh:merge-metadata); only a 200 rdf+xml /ns response has a document-node body to merge -->
                    <xsl:variable name="ns-response" select="$context('ns-object-metadata-response')" as="map(*)?"/>
                    <xsl:variable name="ns-metadata" select="if ($ns-response?status = 200 and $ns-response?media-type = 'application/rdf+xml') then $ns-response?body else ()" as="document-node()?"/>
                    <!-- both are labels only, so either failing renders the block all the same, its objects labelled the way an undescribed one already is -->
                    <xsl:variable name="sparql-metadata" select="if (?status = 200 and ?media-type = 'application/rdf+xml') then ?body else ()" as="document-node()?"/>
                    <xsl:variable name="object-metadata" select="ldh:merge-metadata($sparql-metadata, $ns-metadata)" as="document-node()"/>

                    <xsl:variable name="row" as="node()*">
                        <xsl:apply-templates select="$resource" mode="ldh:BlockRow">
<!--                                    <xsl:with-param name="graph" select="$graph" tunnel="yes"/>-->
                            <xsl:with-param name="mode" select="$mode"/>
                            <xsl:with-param name="show-edit-button" select="$show-edit-button" tunnel="yes"/>
                            <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                            <xsl:with-param name="show-block-bar" select="false()"/> <!-- blocks nested within ldh:Object do not show their own block bars -->
                            <xsl:with-param name="show-drag-handle" select="false()" tunnel="yes"/> <!-- reorder needs rdf:_N membership in the host document, which an embedded block lacks -->
                            <xsl:with-param name="draggable" select="false()"/> <!-- blocks nested within ldh:Object are not draggable -->
                            <xsl:with-param name="embedded" select="true()" tunnel="yes"/> <!-- marks the card is-embedded: the hairline distinguishing a content-slot rendering from the same resource standalone -->
                        </xsl:apply-templates>
                    </xsl:variable>

                    <xsl:variable name="obj-value-id" select="'obj-value-' || generate-id($block)" as="xs:string"/>
                    <xsl:for-each select="$container">
                        <xsl:result-document href="?." method="ixsl:replace-content">
                            <!-- wrap the row: .ldh-obj-value marks the subtree as the host block's object rendering, so block-level tools (ldh:host-block) address the block instead of the object it renders -->
                            <div id="{$obj-value-id}" class="row-main ldh-obj-value">
                                <xsl:copy-of select="$row"/>
                            </div>
                        </xsl:result-document>
                    </xsl:for-each>

                    <xsl:sequence select="map:put($context, 'obj-value-id', $obj-value-id)"/>

                    <!-- we don't want any of the other resources that may be part of root($resource) document -->
                    <xsl:variable name="resource-doc" as="document-node()">
                        <xsl:document>
                            <rdf:RDF>
                                <xsl:sequence select="$resource"/>
                            </rdf:RDF>
                        </xsl:document>
                    </xsl:variable>

                    <!-- create the cache object if it doesn't exist -->
                    <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block/@about || '`'))">
                        <ixsl:set-property name="{'`' || $block/@about || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
                    </xsl:if>
                    
                    <!-- the canvas of the object's layout mode - a map, a chart or a 3D graph - drawn from the object, its
                         state kept with the block's. Only that mode's: a chart resource the object embeds renders a chart
                         canvas of its own, which its own block draws from its query. The graph shows the whole loaded
                         document, deliberately not the object alone: it matches the ac:Graph rendering in ldh:BlockRow -->
                    <xsl:apply-templates select="key('elements-by-class', $mode ! $ldh:canvas-classes(.), $block)" mode="ldh:InitCanvas">
                        <xsl:with-param name="results" select="$resource-doc" tunnel="yes"/>
                        <xsl:with-param name="graph-results" select="root($resource)" tunnel="yes"/>
                        <xsl:with-param name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $block/@about || '`')" tunnel="yes"/>
                    </xsl:apply-templates>
                </xsl:for-each>
            </xsl:when>
            <!-- do nothing since there is no RDF $resource in the $context map (maybe it was an non-RDF URI, e.g. an image) -->
            <xsl:otherwise>
                <xsl:sequence select="$context"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <xsl:function name="ldh:block-object-apply" as="item()" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="obj-value-id" select="$context('obj-value-id')" as="xs:string?"/>

        <xsl:choose>
            <xsl:when test="$obj-value-id">
                <xsl:message>ldh:block-object-apply</xsl:message>

                <!-- get the optional promise of the object value resource -->
                <xsl:variable name="rendered" as="(function(item()?) as map(*))?">
                    <xsl:apply-templates select="id($obj-value-id, ixsl:page())" mode="ldh:RenderRow"/>
                </xsl:variable>

                <xsl:sequence select="if (exists($rendered)) then $rendered else ldh:object-noop#2($context, ?)"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ldh:object-noop#2($context, ?)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>
    
    <xsl:function name="ldh:object-noop" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="ignored" as="item()?" />
        <!-- just return the context, doing nothing else -->
        <xsl:sequence select="$context"/>
    </xsl:function>

</xsl:stylesheet>