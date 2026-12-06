<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY rdfs   "http://www.w3.org/2000/01/rdf-schema#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY geo    "http://www.w3.org/2003/01/geo/wgs84_pos#">
    <!ENTITY acl    "http://www.w3.org/ns/auth/acl#">
    <!ENTITY dh     "https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY sioc   "http://rdfs.org/sioc/ns#">
    <!ENTITY sp     "http://spinrdf.org/sp#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY spin   "http://spinrdf.org/spin#">
    <!ENTITY dct    "http://purl.org/dc/terms/">
    <!ENTITY nfo    "http://www.semanticdesktop.org/ontologies/2007/03/22/nfo#">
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
xmlns:geo="&geo;"
xmlns:acl="&acl;"
xmlns:sioc="&sioc;"
xmlns:sd="&sd;"
xmlns:sp="&sp;"
xmlns:srx="&srx;"
xmlns:spin="&spin;"
xmlns:dct="&dct;"
xmlns:rdfae="https://w3id.org/atomgraph/rdfa-editor#"
extension-element-prefixes="ixsl"
exclude-result-prefixes="#all"
>

    <!-- the block bundle: this module is the base machinery (ldh:load-block, ldh:end-block-loading,
         the metadata loaders, ldh:CreateBlock, progress); chart.xsl is the shared renderer the others
         call down into (ldh:RenderChart); object/view/query sit above and call only downward - no
         circular dependency exists. xsl:include, not import: the sub-modules disambiguate against each
         other and this module by @priority, which only resolves at equal precedence. -->
    <xsl:include href="block/object.xsl"/>
    <xsl:include href="block/view.xsl"/>
    <xsl:include href="block/chart.xsl"/>
    <xsl:include href="block/query.xsl"/>

    <xsl:variable name="ldh:block-delete-string" as="xs:string">
        <!-- TO-DO: refactor to update the following index properties -->
        <![CDATA[
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>

            DELETE
            {
                $this ?seq $block .
                $block ?p ?o .
            }
            WHERE
            {
                $this ?seq $block .
                FILTER(strstarts(str(?seq), concat(str(rdf:), "_")))
                OPTIONAL
                {
                    $block ?p ?o
                }
            }
        ]]>
    </xsl:variable>
    <!-- moves ?source after ?target in ?doc's rdf:_N sequence, shifting the members between them by one.
         The VALUES row is substituted at the call site. The OPTIONAL re-derives the source/target indexes:
         BINDs inside the left join cannot see the outer bindings, so the duplication is required. -->
    <xsl:variable name="ldh:block-move-string" as="xs:string">
        <![CDATA[
            PREFIX  xsd:  <http://www.w3.org/2001/XMLSchema#>
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>

            DELETE {
              ?doc ?sourceSeq ?source .
              ?doc ?targetSeq ?target .
              ?doc ?seq ?block .
            }
            INSERT {
              ?doc ?newSourceSeq ?source .
              ?doc ?newTargetSeq ?target .
              ?doc ?newSeq ?block .
            }
            WHERE
              { VALUES (?doc ?source ?target) { ($doc $source $target) }
                ?doc  ?sourceSeq  ?source
                FILTER(strstarts(str(?sourceSeq), str(rdf:_)))
                BIND(xsd:integer(strafter(str(?sourceSeq), str(rdf:_))) AS ?sourceIndex)
                ?doc  ?targetSeq  ?target
                FILTER(strstarts(str(?targetSeq), str(rdf:_)))
                BIND(xsd:integer(strafter(str(?targetSeq), str(rdf:_))) AS ?targetIndex)
                BIND(if(( ?sourceIndex < ?targetIndex ), ( ?targetIndex - 1 ), ?targetIndex) AS ?newTargetIndex)
                BIND(if(( ?sourceIndex < ?targetIndex ), ?targetIndex, ( ?targetIndex + 1 )) AS ?newSourceIndex)
                BIND(IRI(concat(str(rdf:), "_", str(?newSourceIndex))) AS ?newSourceSeq)
                BIND(IRI(concat(str(rdf:), "_", str(?newTargetIndex))) AS ?newTargetSeq)
                OPTIONAL
                  { ?doc  ?sourceSeq  ?source
                    FILTER(strstarts(str(?sourceSeq), str(rdf:_)))
                    BIND(xsd:integer(strafter(str(?sourceSeq), str(rdf:_))) AS ?sourceIndex)
                    ?doc  ?targetSeq  ?target
                    FILTER(strstarts(str(?targetSeq), str(rdf:_)))
                    BIND(xsd:integer(strafter(str(?targetSeq), str(rdf:_))) AS ?targetIndex)
                    ?doc  ?seq  ?block
                    FILTER(strstarts(str(?seq), str(rdf:_)))
                    BIND(xsd:integer(strafter(str(?seq), str(rdf:_))) AS ?index)
                    BIND(( ( ?index > ?sourceIndex ) && ( ?index < ?targetIndex ) ) AS ?isBetweenSourceAndTarget)
                    BIND(( ( ?index < ?sourceIndex ) && ( ?index > ?targetIndex ) ) AS ?isBetweenTargetAndSource)
                    FILTER ( ?isBetweenSourceAndTarget || ?isBetweenTargetAndSource )
                    BIND(( ?index + if(?isBetweenSourceAndTarget, -1, +1) ) AS ?newIndex)
                    BIND(IRI(concat(str(rdf:), "_", str(?newIndex))) AS ?newSeq)
                  }
              }
        ]]>
    </xsl:variable>
    
    <!-- combined forward + inverse view-block lookup; substitutes VALUES ?type { ... } from the resource's rdf:types.
         Besides ?block, binds the attachment ?property, the ?inverse direction flag, the ?forClass to construct
         (property range for forward views, domain for inverse ones) and the view's ldh:showWhenEmpty.
         A domain or range that is a class expression of owl:unionOf names each of its member classes: a property that
         points at "a source or a service" gets its views on the pages of both. ?forClass is a named class or nothing,
         as a blank node class cannot be constructed.
         No container: where a view creates into is a property of its results rather than of its declaration,
         so it is determined per view by ldh:ViewContainer in block/view.xsl. -->
    <xsl:variable name="ldh:ontology-view-query" as="xs:string">
        <![CDATA[
            PREFIX  rdfs: <http://www.w3.org/2000/01/rdf-schema#>
            PREFIX  rdf:  <http://www.w3.org/1999/02/22-rdf-syntax-ns#>
            PREFIX  owl:  <http://www.w3.org/2002/07/owl#>
            PREFIX  ldh:  <https://w3id.org/atomgraph/linkeddatahub#>

            SELECT DISTINCT ?block ?property ?inverse ?forClass ?showWhenEmpty
            WHERE {
              {
                ?property  ldh:view  ?block .
                  { ?property  rdfs:domain  ?type }
                UNION
                  { ?property  rdfs:subPropertyOf+/rdfs:domain  ?type }
                UNION
                  { ?property  rdfs:subPropertyOf*/rdfs:domain/owl:unionOf/rdf:rest*/rdf:first  ?type }
                BIND(false AS ?inverse)
                OPTIONAL {
                    { ?property  rdfs:range  ?forClass }
                  UNION
                    { ?property  rdfs:subPropertyOf+/rdfs:range  ?forClass }
                  UNION
                    { ?property  rdfs:subPropertyOf*/rdfs:range/owl:unionOf/rdf:rest*/rdf:first  ?forClass }
                  FILTER isIRI(?forClass)
                }
              }
              UNION
              {
                ?property  ldh:inverseView  ?block .
                  { ?property  rdfs:range  ?type }
                UNION
                  { ?property  rdfs:subPropertyOf+/rdfs:range  ?type }
                UNION
                  { ?property  rdfs:subPropertyOf*/rdfs:range/owl:unionOf/rdf:rest*/rdf:first  ?type }
                BIND(true AS ?inverse)
                OPTIONAL {
                    { ?property  rdfs:domain  ?forClass }
                  UNION
                    { ?property  rdfs:subPropertyOf+/rdfs:domain  ?forClass }
                  UNION
                    { ?property  rdfs:subPropertyOf*/rdfs:domain/owl:unionOf/rdf:rest*/rdf:first  ?forClass }
                  FILTER isIRI(?forClass)
                }
              }
              OPTIONAL { ?block  ldh:showWhenEmpty  ?showWhenEmpty }
            }
        ]]>
        <!-- VALUES ?type goes here -->
    </xsl:variable>

    <xsl:key name="element-by-about" match="*[@about]" use="@about"/>

    <!-- FUNCTIONS -->

    <!-- the block a block-level tool (copy URI, backlinks) addresses: the stored block, never the rendering of
         its object. An ldh:Object block replaces its own row with the fetched description of its rdf:value, and
         that description is a .block[@about] of its own carrying the *object's* URI - ldh:ChildrenView for a
         select-children view - which would otherwise shadow the block for a nearest-.block lookup. Resolving
         from the innermost .ldh-obj-value wrapper instead of from the tool skips the injected blocks and lands
         on the block that hosts them. -->
    <xsl:function name="ldh:host-block" as="element()?">
        <xsl:param name="element" as="element()"/>

        <xsl:sequence select="($element/ancestor::div[contains-token(@class, 'ldh-obj-value')][1], $element)[1]/ancestor::div[contains-token(@class, 'block')][@about][1]"/>
    </xsl:function>

    <!-- the jobs rendered elements bring once they are on the page, as factories: the ldh:Hydrate walk asks every element
         what its ldh:HydrationHook rules schedule, and an element may bring none, one or several (a typed resource's row
         brings its views and, where the dataspace has an executor, its actions). The only place the walk is applied, so
         that no caller assumes how many jobs come back. A rule reads what it needs off the element and the page, never
         from the caller: what a caller knows and the page does not yet say, it renders first (the query block's view
         tab writes the view's RDFa and its footer into the results container, then hydrates that) -->
    <xsl:function name="ldh:hydration-jobs" as="(function(item()?) as item()*)*">
        <xsl:param name="elements" as="element()*"/>

        <xsl:apply-templates select="$elements" mode="ldh:Hydrate"/>
    </xsl:function>

    <!-- starts every job the elements bring, joined into one promise; called inside a promise chain or ixsl:promise, which
         gives ixsl:http-request the active promise it requires. The jobs are independent, each writing its own part of
         the page, so the join is ixsl:all: it rejects with the first failing job's own error for the caller to report, and
         the other jobs run on regardless. No jobs resolves at once -->
    <xsl:function name="ldh:hydrate" as="item()" ixsl:updating="yes">
        <xsl:param name="elements" as="element()*"/>

        <xsl:sequence select="ixsl:all(array { for $job in ldh:hydration-jobs($elements) return $job(()) })"/>
    </xsl:function>

    <!-- TEMPLATES -->

    <!-- hydrate -->

    <!-- work to schedule for one rendered element, as FACTORIES rather than work: the ldh:Hydrate walk
         below applies this mode to every element it visits, and ldh:hydrate (above) invokes the factories
         it collects inside the caller's promise, which is also what gives ixsl:http-request the active
         promise it requires. A rule takes no parameters from its caller: it reads what it needs off the
         element and the page, and a caller renders what a rule needs before it hydrates.

         The walk only ever descends; this mode is what it asks at each node. So a rule here can add
         work for a node and can never take the node's subtree out of the walk, which is exactly the
         failure that made this a separate mode. deep-skip: a node nobody claims contributes nothing.

         Sealed: a factory is control flow, and a package has none (it has no ixsl: at all, see
         hooks.xsl). A package's tree asks for its reveal with data instead (data-tree-reveal,
         client/tree.xsl), and the platform contributes the factory. -->
    <xsl:mode name="ldh:HydrationHook" on-no-match="deep-skip"/>

    <!-- the walk over rendered elements: it descends through every element and asks ldh:HydrationHook what to
         schedule for each one, contributing nothing itself - the platform's own view injection is a
         hook rule like the others. Splitting the two is what makes a hook safe: a rule that wins in
         ldh:HydrationHook adds work for its node and cannot take the node's subtree out of the walk, which
         a rule winning HERE would -->
    <xsl:template match="*" mode="ldh:Hydrate" as="(function(item()?) as map(*))*">
        <xsl:apply-templates select="." mode="ldh:HydrationHook"/>

        <xsl:apply-templates mode="#current"/>
    </xsl:template>

    <xsl:template match="text()" mode="ldh:Hydrate" as="(function(item()?) as map(*))*"/>

    <!-- ontology-driven view blocks for any row wrapper produced by resource.xsl - outer
         div.ldh-block-row[@about] whose div.row-main child contains the inner typed resource block
         (class='block ldh-block').

         Typed-block rows (Object/View/Query/Chart) are excluded automatically: their card carries no
         @typeof (the typeof rides the inner .block-row container), so the inner [@typeof] predicate
         excludes them. -->
    <xsl:template match="child::div[contains-token(@class, 'ldh-block-row')][@about][child::div[contains-token(@class, 'row-main')]/div[contains-token(@class, 'block')][@typeof]]" mode="ldh:HydrationHook" as="(function(item()?) as map(*))*">
        <xsl:variable name="block" select="child::div[contains-token(@class, 'row-main')]/div[contains-token(@class, 'block')][@typeof]" as="element()"/>
        <xsl:variable name="typeof-uris" select="tokenize($block/@typeof, ' ') ! xs:anyURI(.)" as="xs:anyURI*"/>
        <xsl:variable name="values-clause" select="' VALUES ?type { ' || string-join(for $t in $typeof-uris return '&lt;' || $t || '&gt;', ' ') || ' }'" as="xs:string"/>
        <xsl:variable name="request-uri" select="ldh:href(ac:build-uri(resolve-uri('ns', lds:base()), map{ 'query': $ldh:ontology-view-query || $values-clause }), map{})" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/sparql-results+xml' } }" as="map(*)"/>
        <xsl:variable name="context" as="map(*)" select="
            map{
                'request': $request,
                'container': .,
                'base-uri': ac:absolute-path(ldh:base-uri($block)),
                'endpoint': sd:endpoint()
            }"/>
        <xsl:sequence select="ldh:load-block#3($context, ldh:ontology-view-self-thunk#1, ?)"/>

        <!-- a hook contributes and passes the node on: the actions menu (client/action.xsl) is asked of the same row -->
        <xsl:next-match/>
    </xsl:template>

    <!-- hide type control -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;XHTML']" mode="ldh:TypeControl" priority="1">
        <xsl:next-match>
            <xsl:with-param name="hidden" select="true()"/>
        </xsl:next-match>
    </xsl:template>

    <!-- the editor is the block's whole face: no legend header above it -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;XHTML']" mode="ac:FormControl" priority="1">
        <xsl:next-match>
            <xsl:with-param name="legend" select="false()"/>
        </xsl:next-match>
    </xsl:template>

    <!-- provide a property label which otherwise would default to local-name() client-side (since $property-metadata is not loaded) -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;XHTML']/rdfs:label | *[rdf:type/@rdf:resource = '&ldh;XHTML']/ac:mode" mode="ac:FormControl">
        <xsl:next-match>
            <xsl:with-param name="label" select="ac:property-label(.)"/>
        </xsl:next-match>
    </xsl:template>

    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;XHTML']/rdf:value/xhtml:*" mode="ac:ValueAnnotations" priority="1"/>

    <!-- autosave via ixsl:onfocusout replaces the Save button; suppress form-actions for XHTML blocks.
        Non-tunnel params do not survive xsl:next-match, so the caller-passed ones (method='post' from the ADD flow etc.) are re-declared and forwarded — otherwise the ADD form falls back to the default method='patch', whose DELETE/INSERT/WHERE update is a no-op for a resource with no triples yet -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&ldh;XHTML']" mode="ldh:RowForm" priority="1">
        <xsl:param name="about" select="@rdf:about" as="xs:anyURI?"/>
        <xsl:param name="method" select="'patch'" as="xs:string"/>
        <xsl:param name="show-cancel-button" select="true()" as="xs:boolean"/>
        <xsl:next-match>
            <xsl:with-param name="about" select="$about"/>
            <xsl:with-param name="method" select="$method"/>
            <xsl:with-param name="show-cancel-button" select="$show-cancel-button"/>
            <xsl:with-param name="show-form-actions" select="false()"/>
        </xsl:next-match>
    </xsl:template>

    <!-- EVENT LISTENERS -->

    <!-- ARIA content tabs (design-system .ac-tabs with .ac-tabpanel panes, e.g. authored in XHTML content, and
         the RDFa annotation dialog's object/subject strip): move is-on/aria-selected to the clicked tab and
         unhide only the panel it aria-controls. Paneless tablists (the query block's mode tabs re-render results
         and carry their own priority-1 handlers) fail the panel guard.

         Pointer activation only. The design system's Tabs specifies a roving tabindex and arrow/Home/End
         navigation (ui_kits/core/Tabs.d.ts); that half is deliberately not ported here or at the query block's
         own tablist, because every tab is a natural <button> tab stop, so none is keyboard-unreachable and Enter
         reaches this rule. Porting it would have to happen at both call sites at once, or the convention splits. -->

    <xsl:template match="button[contains-token(@class, 'ac-tab')][@role = 'tab'][not(contains-token(@class, 'is-on'))]" mode="ixsl:onclick">
        <xsl:variable name="tab" select="." as="element()"/>
        <xsl:variable name="panels" select="ancestor::div[contains-token(@class, 'ac-tabs')][1]/div[contains-token(@class, 'ac-tabpanel')]" as="element()*"/>

        <xsl:if test="exists($panels)">
            <xsl:for-each select="../button[contains-token(@class, 'ac-tab')]">
                <ixsl:set-attribute name="aria-selected" select="'false'"/>
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-on', false())"/>
            </xsl:for-each>
            <xsl:for-each select="$panels">
                <ixsl:set-attribute name="hidden" select="'hidden'"/>
            </xsl:for-each>
            <xsl:for-each select="$tab">
                <ixsl:set-attribute name="aria-selected" select="'true'"/>
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-on', true())"/>
            </xsl:for-each>
            <xsl:for-each select="$panels[@id = $tab/@aria-controls]">
                <ixsl:remove-attribute name="hidden"/>
            </xsl:for-each>
        </xsl:if>
    </xsl:template>

    <!-- The block controls toggle. A view block's toolbar and pivot bar and a chart block's control
         grid all ship carrying is-collapsed; this is the single affordance that clears it, and it
         clears every band the block holds at once - a view in ChartMode has all three, and revealing
         its toolbar while leaving the chart's selects hidden would be half a gesture.

         One handler for both block types, because the gesture is the block's rather than the view's or
         the chart's: the bands are found by class under the block, not by knowing what kind of block
         this is. The state is read back off the first band, as the query block's editor toggle reads
         it off div.ldh-sparql, so aria-pressed stays a report of the DOM rather than a second copy of
         it that can drift. -->

    <xsl:template match="div[contains-token(@class, 'block')]//button[contains-token(@class, 'tb-controls')]" mode="ixsl:onclick">
        <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()"/>
        <xsl:variable name="bands" select="$block//div[contains-token(@class, 'ldh-view-toolbar')] | $block//div[contains-token(@class, 'ldh-pivot-bar')] | $block//div[contains-token(@class, 'chart-controls')]" as="element()*"/>

        <!-- nothing to reveal before the block has hydrated: a view's bars are rendered client-side,
             so the button can exist in the server's first paint while the bands do not yet -->
        <xsl:if test="exists($bands)">
            <xsl:variable name="show" select="contains-token($bands[1]/@class, 'is-collapsed')" as="xs:boolean"/>

            <xsl:for-each select="$bands">
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-collapsed', not($show))" object="."/>
            </xsl:for-each>

            <ixsl:set-attribute name="aria-pressed" select="if ($show) then 'true' else 'false'"/>
        </xsl:if>
    </xsl:template>

    <!-- toggle the block links popover (backlinks) from the header/toolbar links button -->

    <xsl:template match="div[contains-token(@class, 'links-nav')]/button[contains-token(@class, 'tb-links')]" mode="ixsl:onclick">
        <xsl:variable name="links-nav" select="ancestor::div[contains-token(@class, 'links-nav')][1]" as="element()"/>

        <xsl:choose>
            <xsl:when test="contains-token($links-nav/@class, 'is-open')">
                <xsl:apply-templates select="$links-nav" mode="ldh:CloseLinksPopover"/>
            </xsl:when>
            <xsl:otherwise>
                <!-- opening one popover closes the others -->
                <xsl:apply-templates select="ixsl:page()//div[contains-token(@class, 'links-nav')][contains-token(@class, 'is-open')]" mode="ldh:CloseLinksPopover"/>

                <ixsl:set-attribute name="class" select="ldh:set-token($links-nav/@class, 'is-open', true())" object="$links-nav"/>
                <ixsl:set-attribute name="aria-pressed" select="'true'"/>

                <!-- backlink row list is not rendered yet - load it -->
                <xsl:variable name="backlinks-container" select="$links-nav/descendant::div[contains-token(@class, 'backlinks-nav')][1]" as="element()"/>
                <xsl:if test="not($backlinks-container/div)">
                    <xsl:variable name="block-uri" select="ancestor::div[contains-token(@class, 'block')][1]/@about" as="xs:anyURI"/>
                    <xsl:variable name="query-string" select="replace($ldh:backlinks-string, '$this', '&lt;' || $block-uri || '&gt;', 'q')" as="xs:string"/>

                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <!-- no service is recorded for a block, so the backlinks query the local endpoint -->
                    <xsl:variable name="context" as="map(*)" select="
                      map{
                        'node': .,
                        'query-string': $query-string,
                        'backlinks-container': $backlinks-container
                      }"/>
                    <ixsl:promise select="ldh:load-service($context, ()) =>
                        ixsl:then(ldh:backlinks-request#1) =>
                        ixsl:then(ldh:backlinks-response#1) =>
                        ixsl:finally(ldh:reset-cursor#0)"
                        on-failure="ldh:promise-failure($backlinks-container, 'backlinks-not-loaded', ?)"/>
                </xsl:if>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <xsl:function name="ldh:backlinks-request" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="endpoint" select="ldh:query-endpoint($context('service'), $context('node'))" as="xs:anyURI"/>
        <xsl:variable name="results-uri" select="ac:build-uri($endpoint, map{ 'query': string($context('query-string')) })" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': ldh:href($results-uri, map{}), 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
        <xsl:variable name="context" select="map:put($context, 'request', $request)" as="map(*)"/>

        <xsl:sequence select="
          ixsl:http-request($request)
            => ixsl:then(ldh:rethread-response($context, ?))
            => ixsl:then(ldh:handle-response#1)
        "/>
    </xsl:function>

    <!-- closes a block links popover and resets its button state -->

    <xsl:template match="div[contains-token(@class, 'links-nav')]" mode="ldh:CloseLinksPopover">
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>

        <xsl:for-each select="button[contains-token(@class, 'tb-links')]">
            <ixsl:set-attribute name="aria-pressed" select="'false'"/>
        </xsl:for-each>
    </xsl:template>

    <!-- clicks inside the popover (e.g. on the group header) stop here instead of bubbling to body and dismissing it -->

    <xsl:template match="div[contains-token(@class, 'links-nav')]/div[contains-token(@class, 'links-pop')]" mode="ixsl:onclick"/>

    <!-- exit/save on click-outside is handled by the ixsl:onfocusout autosave below: the canvas holds
         focus throughout editing (toolbar/breadcrumb/find chrome all preventDefault on mousedown to keep
         it), so any exit click blurs the canvas and fires focusout. A separate onclick handler here would
         double-submit - focusout fires on mousedown, the click on mouseup - and the second PATCH 412s on
         the now-stale If-Match. -->

    <!-- click anywhere on XHTML content to enter edit mode (skip if text is selected) -->

    <xsl:template match="div[@typeof = '&ldh;XHTML'][not(descendant::form)][acl:mode() = '&acl;Write']//div[contains-token(@class, 'main')]" mode="ixsl:onclick">
        <xsl:if test="ixsl:call(ixsl:call(ixsl:window(), 'getSelection', []), 'toString', []) = ''">
            <xsl:variable name="main" select="." as="element()"/>
            <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()"/>
            <xsl:variable name="btn-edit" select="($block//button[contains-token(@class, 'btn-edit')][not(contains-token(@class, 'disabled'))])[1]" as="element()?"/>
            <xsl:if test="$btn-edit">
                <!-- Anchor the caret to the content structure, not pixels: record which content block the
                     click landed in and the char offset within it, re-resolved in the editor DOM after
                     render (ldh:focus-editable) - immune to the read/edit re-render and chrome. -->
                <xsl:variable name="ldh-state" select="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
                <xsl:variable name="caret" as="map(*)?" select="rdfae:caret-at-point(xs:double(ixsl:get(ixsl:event(), 'clientX')), xs:double(ixsl:get(ixsl:event(), 'clientY')))"/>
                <!-- the content block: a top-level element of the XHTML content (div.main > content-div > block) -->
                <xsl:variable name="content-block" as="element()?" select="$caret?node/ancestor-or-self::*[parent::*[parent::* is $main]][1]"/>
                <ixsl:set-property name="pendingCaretBlock" select="$content-block ! count(preceding-sibling::*)" object="$ldh-state"/>
                <ixsl:set-property name="pendingCaretOffset" select="$content-block ! ldh:char-offset-before(., $caret?node, $caret?offset)" object="$ldh-state"/>
                <xsl:sequence select="ixsl:call($btn-edit, 'click', [])"/>
            </xsl:if>
        </xsl:if>
    </xsl:template>

    <!-- autosave XMLLiteral when focus leaves the editor region (but not to the toolbar or other editor UI).
         Dirty-gated: the canonical form is compared against the baseline stashed at region activation
         (ldh:RenderRowForm). A click-in/click-out with no edits saves nothing - it neither rewrites the
         stored literal nor mints a version - and instead restores the read-mode block the way Cancel does,
         so leaving the editor always exits it. The baseline moves forward when a save is requested, so
         continued editing only saves further changes; a failed save leaves the form re-rendered with
         violations, which re-dirties on the fix -->

    <xsl:template match="div[contains-token(@class, 'rdfa-editor-content')]" mode="ixsl:onfocusout">
        <xsl:variable name="self" select="." as="element()"/>
        <xsl:variable name="related" select="ixsl:get(ixsl:event(), 'relatedTarget')" as="item()?"/>
        <xsl:if test="empty($related) or empty($related/ancestor-or-self::*[. is $self or @id = ('edit-toolbar', 'rdfa-editor-breadcrumb') or contains-token(@class, 'rdfa-editor-ui')])">
            <xsl:variable name="form" select="ancestor::form[tokenize(@class, ' ') = ('ldh-prop-form', 'ldh-edit-form')][1]" as="element()?"/>
            <xsl:if test="$form">
                <xsl:variable name="canonical" select="ldh:canonical-content(.)" as="xs:string"/>
                <xsl:choose>
                    <xsl:when test="not($canonical = ixsl:get(., 'canonicalBaseline'))">
                        <ixsl:set-property name="canonicalBaseline" select="$canonical" object="."/>
                        <xsl:sequence select="ixsl:call($form, 'requestSubmit', [])"/>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:apply-templates select="ancestor::div[contains-token(@class, 'block')][1]" mode="ldh:CancelEditing"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:if>
        </xsl:if>
    </xsl:template>

    <!-- the autosave above is this block's exit and it already handles the press that lands outside: it
         saves a dirty region and cancels a clean one. The generic dismissal must not run too, or the press
         cancels the block here and the focusout that follows it cancels a block whose snapshot is gone -->
    <xsl:template match="div[contains-token(@class, 'block')][@about][descendant::div[contains-token(@class, 'rdfa-editor-content')]]" mode="ldh:DismissEditing" priority="1"/>

    <!-- rdfae:inject-chrome (edit.xsl) injects the block drag handle with class="drag-handle" -
         a leftover token from when this file's WYMeditor block handle was ported into the editor.
         In LDH that token collides with ldh.css's `.block .drag-handle { display: none }`, which hides
         every chrome handle rendered inside an edited ldh:XHTML document block. Re-inject the handle
         under an editor-specific class so the shared RDFa-Editor code needs no change; the two drag
         gestures below re-match that class. Styling is unaffected - the handle is styled off
         data-role="chrome" in rdfa-editor.css. Keep the body in sync with edit.xsl's
         rdfae:inject-chrome (XSLT overrides the whole named template, so only the class string differs). -->
    <xsl:template name="rdfae:inject-chrome">
        <xsl:param name="block" as="element()"/>
        <xsl:if test="empty($block/*[@data-role = 'chrome'])">
            <xsl:variable name="chrome" as="element()" select="rdfae:element('span')"/>
            <ixsl:set-attribute name="data-role" select="'chrome'" object="$chrome"/>
            <ixsl:set-attribute name="class" select="'rdfa-editor-drag-handle'" object="$chrome"/>
            <ixsl:set-attribute name="contenteditable" select="'false'" object="$chrome"/>
            <ixsl:set-attribute name="title" select="ac:label(key('resources', 'drag-to-reorder', ldh:translations()))" object="$chrome"/>
            <ixsl:set-property name="textContent" select="'&#x283F;'" object="$chrome"/>
            <xsl:sequence select="ixsl:call($block, 'prepend', [ $chrome ])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:if>
    </xsl:template>

    <xsl:template match="span[contains-token(@class, 'rdfa-editor-drag-handle')]" mode="ixsl:onmousedown">
        <xsl:for-each select="rdfae:handle-block(.)">
            <ixsl:set-attribute name="draggable" select="'true'"/>
        </xsl:for-each>
    </xsl:template>

    <xsl:template match="span[contains-token(@class, 'rdfa-editor-drag-handle')]" mode="ixsl:onmouseup">
        <xsl:for-each select="rdfae:handle-block(.)">
            <ixsl:remove-attribute name="draggable"/>
        </xsl:for-each>
        <xsl:call-template name="rdfae:disarm-sweep"/>
    </xsl:template>

    <!-- append new block form onsubmit (using POST) -->
    
    <xsl:template match="div[@typeof = ('&ldh;XHTML', '&ldh;Object')]//form[tokenize(@class, ' ') = ('ldh-prop-form', 'ldh-edit-form')][upper-case(@method) = 'POST']" mode="ixsl:onsubmit" priority="2"> <!-- prioritize over form.xsl -->
        <xsl:param name="elements" select=".//input | .//textarea | .//select" as="element()*"/>
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <!-- pre-process form before submitting it: syncs input values, so it must precede ldh:parse-rdf-post -->
        <xsl:apply-templates select="." mode="ldh:FormPreSubmit"/>
        <xsl:variable name="triples" select="ldh:parse-rdf-post($elements)" as="element()*"/>
        <xsl:variable name="container" select="ancestor::div[@typeof][1]" as="element()"/>
        <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()"/>
        <xsl:variable name="block-uri" select="xs:anyURI(.//input[@name = 'su'] => ixsl:get('value'))" as="xs:anyURI"/>
        <xsl:variable name="sequence-number" select="count($block/preceding-sibling::div[@about]) + 1" as="xs:integer"/>
        <xsl:variable name="sequence-property" select="xs:anyURI('&rdf;_' || $sequence-number)" as="xs:anyURI"/>
        <xsl:variable name="sequence-triple" as="element()">
            <xsl:sequence select="ldh:triple-node(ldh:typed-term-node('namedNode', string(ac:absolute-path(ldh:base-uri(.))), ()), ldh:typed-term-node('namedNode', string($sequence-property), ()), ldh:typed-term-node('namedNode', string($block-uri), ()))"/>
        </xsl:variable>
        
        <xsl:next-match>
            <xsl:with-param name="block" select="$block"/>
            <!-- append $sequence-triple to $request-body that is sent with the HTTP request, but not to $resources which are rendered after the block update (don't want to show it) -->
            <xsl:with-param name="request-body" as="document-node()">
                <xsl:document>
                    <rdf:RDF>
                        <xsl:sequence select="ldh:triples-to-descriptions(($triples, $sequence-triple))"/>
                    </rdf:RDF>
                </xsl:document>
            </xsl:with-param>
        </xsl:next-match>
    </xsl:template>

    <!-- pressing the remove button must not blur the editor: the focus loss would fire the focusout
         autosave above before the click below decides the block's fate, racing a save (or cancel)
         against the removal - the same keep-focus idiom as the toolbar/breadcrumb chrome -->

    <xsl:template match="div[@typeof = ('&ldh;XHTML', '&ldh;Object')]//button[contains-token(@class, 'btn-remove-resource')]" mode="ixsl:onmousedown">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
    </xsl:template>

    <!-- delete block onclick (increased priority to take precedence over form.xsl .btn-remove-resource) -->

    <xsl:template match="div[@typeof = ('&ldh;XHTML', '&ldh;Object')]//button[contains-token(@class, 'btn-remove-resource')]" mode="ixsl:onclick" priority="3">
        <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'block')][1]" as="element()"/>

        <xsl:choose>
            <!-- delete existing block -->
            <xsl:when test="$block/@about">
                <!-- show a confirmation prompt -->
                <xsl:if test="ixsl:call(ixsl:window(), 'confirm', [ ac:label(key('resources', 'are-you-sure', ldh:translations())) ])">
                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <xsl:variable name="block-uri" select="$block/@about" as="xs:anyURI"/>
                    <xsl:variable name="doc-uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>
                    <xsl:variable name="update-string" select="replace($ldh:block-delete-string, '$this', '&lt;' || $doc-uri || '&gt;', 'q')" as="xs:string"/>
                    <xsl:variable name="update-string" select="replace($update-string, '$block', '&lt;' || $block-uri || '&gt;', 'q')" as="xs:string"/>
                    <xsl:variable name="request-uri" select="ldh:href($doc-uri, map{})" as="xs:anyURI"/>
                    <xsl:variable name="context" as="map(*)" select="
                      map{
                        'request': map{ 'method': 'PATCH', 'href': $request-uri, 'media-type': 'application/sparql-update', 'body': $update-string, 'headers': ldh:conditional-headers(map{}, ldh:document-etag($doc-uri)) },
                        'doc-uri': $doc-uri,
                        'block': $block
                      }"/>
                    <!-- ldh:with-document-etag first: on a server-rendered page the browser has never
                         fetched this document as RDF, so it holds no validator and the write would go out
                         unconditional and be refused 428. No ldh:handle-response in the chain: a failed
                         PATCH is reported here rather than raised, so it must reach the callback -->
                    <ixsl:promise select="
                        ixsl:resolve($context) =>
                            ixsl:then(ldh:with-document-etag#1) =>
                            ixsl:then(ldh:http-request-threaded#1) =>
                            ixsl:then(ldh:block-delete-response#1) =>
                            ixsl:finally(ldh:reset-cursor#0)"
                        on-failure="ldh:promise-failure(($block//div[contains-token(@class, 'main')])[1], 'block-not-deleted', ?)"/>
                </xsl:if>
            </xsl:when>
            <!-- remove block that hasn't been saved yet. The whole row goes: removing only the card would leave an empty .ldh-block-row shell in the content flow -->
            <xsl:otherwise>
                <xsl:for-each select="($block/ancestor::div[contains-token(@class, 'ldh-block-row')][1], $block)[1]">
                    <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- start dragging block when drag-handle is dragged -->
    
    <xsl:template match="span[contains-token(@class, 'ldh-bh-drag')]" mode="ixsl:ondragstart">
        <!-- find the parent block row to drag -->
        <xsl:variable name="block" select="ancestor::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]][1]" as="element()?"/>
        <xsl:for-each select="$block">
            <ixsl:set-property name="dataTransfer.effectAllowed" select="'move'" object="ixsl:event()"/>
            <xsl:variable name="block-uri" select="@about" as="xs:anyURI"/>
            <!-- the app-specific type marks the drag as a block reorder for the dragover/enter/drop guards:
                 only dataTransfer.types is readable before drop, and text/uri-list alone would also match
                 any dragged hyperlink -->
            <xsl:sequence select="ixsl:call(ixsl:get(ixsl:event(), 'dataTransfer'), 'setData', [ 'application/vnd.atomgraph.linkeddatahub.block', '' ])"/>
            <xsl:sequence select="ixsl:call(ixsl:get(ixsl:event(), 'dataTransfer'), 'setData', [ 'text/uri-list', $block-uri ])"/>
            <!-- make it appear like the whole block is being dragged, keeping the grab point under the pointer -->
            <xsl:variable name="rect" select="ixsl:call(., 'getBoundingClientRect', [])"/>
            <xsl:sequence select="ixsl:call(ixsl:get(ixsl:event(), 'dataTransfer'), 'setDragImage', [ ., ixsl:get(ixsl:event(), 'clientX') - ixsl:get($rect, 'x'), ixsl:get(ixsl:event(), 'clientY') - ixsl:get($rect, 'y') ])"/>
            <!-- marks the drag source so ondragover/enter can refuse the two no-op positions (drop on
                 the source itself or on its previous sibling), which ondrop would silently ignore -->
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'dragging', true())"/>
        </xsl:for-each>
    </xsl:template>
    
    <!-- cleanup after drag ends: a cancelled drag (Esc, drop outside a target) can leave the drop marker behind -->

    <xsl:template match="span[contains-token(@class, 'ldh-bh-drag')]" mode="ixsl:ondragend">
        <xsl:for-each select="ixsl:page()//div[contains-token(@class, 'content-body')]/div[contains-token(@class, 'ldh-block-row')][contains-token(@class, 'drag-over')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'drag-over', false())"/>
        </xsl:for-each>
        <xsl:for-each select="ixsl:page()//div[contains-token(@class, 'content-body')]/div[contains-token(@class, 'ldh-block-row')][contains-token(@class, 'dragging')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'dragging', false())"/>
        </xsl:for-each>
    </xsl:template>

    <!-- dragging block over other block -->
    <!-- the application/vnd.atomgraph.linkeddatahub.block payload type proves the drag started on a block drag
         handle, which only renders draggable in ContentMode under acl:Write - so no mode or access
         checks are needed here. These three document-block DnD handlers (ondragover/enter/drop)
         exclude the RDFa editor subtree: the editor renders inside a .content-body > .block, so
         without the guard this pattern also matches every element in .rdfa-editor-content and -
         having higher import precedence than the imported edit.xsl - shadows the editor's own block
         DnD (edit.xsl), killing its drop marks and reorder. Excluding the editor lets those events
         fall through to the editor's handlers. -->

    <!-- EVERY rule here yields on a payload it does not own. These patterns match every element inside a
         block row and carry priority="1", and block.xsl is xsl:include'd by client.xsl - include confers no
         import precedence, so same precedence, and priority decides. That makes these the rules that see a
         FILE drag over the content area first. Falling off the end without xsl:next-match left nothing to
         call preventDefault(), so the browser refused every RDF file dropped onto a document with blocks -
         which is every container. The payload marker only separates the two gestures if both sides honour
         it; a block payload still takes the branches below byte-identically. -->

    <xsl:template match="*[ancestor-or-self::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]]][not(ancestor-or-self::*[contains-token(@class, 'rdfa-editor-content')])]" mode="ixsl:ondragover" priority="1">
        <xsl:choose>
            <xsl:when test="not(array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'application/vnd.atomgraph.linkeddatahub.block')">
                <xsl:next-match/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="block" select="ancestor-or-self::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]][1]" as="element()"/>

                <!-- the source block itself and its previous sibling are no-op positions ("move after" leaves the
                     order unchanged), so the drop stays refused there and the browser shows the no-drop cursor -->
                <xsl:if test="not($block[contains-token(@class, 'dragging')]) and not($block/following-sibling::*[1][contains-token(@class, 'dragging')])">
                    <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
                    <ixsl:set-property name="dataTransfer.dropEffect" select="'move'" object="ixsl:event()"/>
                </xsl:if>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- move the drop marker onto the block being dragged over. The marker moves between blocks
         (single-marker invariant), so no dragleave handler is needed and the marker does not flicker
         over the gaps between cards; a cancelled drag is cleaned up by ondragend -->

    <xsl:template match="*[ancestor-or-self::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]]][not(ancestor-or-self::*[contains-token(@class, 'rdfa-editor-content')])]" mode="ixsl:ondragenter" priority="1">
        <xsl:choose>
            <xsl:when test="not(array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'application/vnd.atomgraph.linkeddatahub.block')">
                <xsl:next-match/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="block" select="ancestor-or-self::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]][1]" as="element()"/>

                <xsl:for-each select="$block/../div[contains-token(@class, 'ldh-block-row')][contains-token(@class, 'drag-over')][not(. is $block)]">
                    <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'drag-over', false())"/>
                </xsl:for-each>
                <!-- the marker only advertises drops that change the order: the source block and its previous
                     sibling are no-op positions, so entering them clears the marker instead of moving it -->
                <xsl:choose>
                    <xsl:when test="not($block[contains-token(@class, 'dragging')]) and not($block/following-sibling::*[1][contains-token(@class, 'dragging')])">
                        <!-- canceling dragenter designates the drop target per the HTML spec processing model -->
                        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
                        <ixsl:set-attribute name="class" select="ldh:set-token($block/@class, 'drag-over', true())" object="$block"/>
                    </xsl:when>
                    <xsl:otherwise>
                        <ixsl:set-attribute name="class" select="ldh:set-token($block/@class, 'drag-over', false())" object="$block"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- dropping block over other top-level block: move the dragged block after it -->

    <xsl:template match="*[ancestor-or-self::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]]][not(ancestor-or-self::*[contains-token(@class, 'rdfa-editor-content')])]" mode="ixsl:ondrop" priority="1">
        <xsl:choose>
            <xsl:when test="not(array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'application/vnd.atomgraph.linkeddatahub.block')">
                <xsl:next-match/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="block" select="ancestor-or-self::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]][1]" as="element()"/>

                <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
                <ixsl:set-attribute name="class" select="ldh:set-token($block/@class, 'drag-over', false())" object="$block"/>

                <xsl:variable name="target-uri" select="$block/@about" as="xs:anyURI?"/>
                <xsl:variable name="source-uri" select="ixsl:call(ixsl:get(ixsl:event(), 'dataTransfer'), 'getData', [ 'text/uri-list' ])" as="xs:anyURI"/>
                <!-- resolve the dragged row within this document only: @about is duplicated on the inner
                     card, and the drag can originate from another document (tab pane or window) - such
                     drops are ignored -->
                <xsl:variable name="document-body" select="$block/ancestor::div[contains-token(@class, 'document-body')][1]" as="element()"/>
                <xsl:variable name="source-block" select="key('element-by-about', $source-uri, $document-body)[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]]" as="element()?"/>

                <!-- only persist if the target block is saved (has @about) and the source is a different block of the same document -->
                <xsl:if test="$target-uri and exists($source-block) and not($target-uri = $source-uri)">
                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <!-- remember the source position so a failed PATCH can revert the optimistic move -->
                    <xsl:variable name="source-next" select="$source-block/following-sibling::*[1]" as="element()?"/>
                    <xsl:sequence select="ixsl:call($block, 'after', [ $source-block ])"/>

                    <!-- the document is resolved from the top-level row, NOT from the drop target. The
                         context item here is whatever element the pointer was released over, and a block
                         that embeds another resource stamps @data-base-uri on its injected subtree - so
                         ldh:base-uri() walking ancestor-or-self from the target returns the EMBEDDED
                         document whenever the release lands inside one. The move then rewrote rdf:_N on
                         that resource and sent the PATCH through the Linked Data proxy (?uri=), which
                         answers 502. $block is constrained to a child of .content-body, so it carries no
                         such stamp and resolves to the document whose sequence is actually being
                         reordered. Only reproducible with a real drag: dispatching the event on a chosen
                         element lands outside the embedded subtree and hides it. -->
                    <xsl:variable name="doc-uri" select="ac:absolute-path(ldh:base-uri($block))" as="xs:anyURI"/>
                    <xsl:variable name="values-row" select="'(&lt;' || $doc-uri || '&gt; &lt;' || $source-uri || '&gt; &lt;' || $target-uri || '&gt;)'" as="xs:string"/>
                    <xsl:variable name="update-string" select="replace($ldh:block-move-string, '($doc $source $target)', $values-row, 'q')" as="xs:string"/>
                    <xsl:variable name="request-uri" select="ldh:href($doc-uri, map{})" as="xs:anyURI"/>
                    <xsl:variable name="request" select="map{ 'method': 'PATCH', 'href': $request-uri, 'media-type': 'application/sparql-update', 'body': $update-string, 'headers': ldh:conditional-headers(map{}, ldh:document-etag($doc-uri)) }" as="map(*)"/>
                    <xsl:variable name="context" select="map{ 'request': $request, 'doc-uri': $doc-uri, 'source-block': $source-block, 'source-next': $source-next }" as="map(*)"/>

                    <ixsl:promise select="
                        ixsl:resolve($context) =>
                            ixsl:then(ldh:with-document-etag#1) =>
                            ixsl:then(ldh:http-request-threaded#1) =>
                            ixsl:then(ldh:handle-response#1) =>
                            ixsl:then(ldh:block-moved#1) =>
                            ixsl:finally(ldh:reset-cursor#0)"
                        on-failure="ldh:promise-failure(($source-block//div[contains-token(@class, 'main')])[1], 'could-not-move-block', ?)"/>
                </xsl:if>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- the drop marker line renders in the gap between blocks (the marked block's bottom margin), so
         the gap itself must accept the drop: while a marker is showing, these content-body handlers keep
         the drag valid and resolve the drop to the marked block. An uncancelled dragenter would otherwise
         retarget the drag to the body per the HTML processing model, refusing the drop over the line -->

    <xsl:template match="div[contains-token(@class, 'content-body')][not(ancestor::*[contains-token(@class, 'rdfa-editor-content')])]" mode="ixsl:ondragenter">
        <xsl:choose>
            <xsl:when test="not(array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'application/vnd.atomgraph.linkeddatahub.block')">
                <xsl:next-match/>
            </xsl:when>
            <xsl:when test="./div[contains-token(@class, 'drag-over')]">
                <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
            </xsl:when>
        </xsl:choose>
    </xsl:template>

    <xsl:template match="div[contains-token(@class, 'content-body')][not(ancestor::*[contains-token(@class, 'rdfa-editor-content')])]" mode="ixsl:ondragover">
        <xsl:choose>
            <xsl:when test="not(array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'application/vnd.atomgraph.linkeddatahub.block')">
                <xsl:next-match/>
            </xsl:when>
            <xsl:when test="./div[contains-token(@class, 'drag-over')]">
                <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
                <ixsl:set-property name="dataTransfer.dropEffect" select="'move'" object="ixsl:event()"/>
            </xsl:when>
        </xsl:choose>
    </xsl:template>

    <xsl:template match="div[contains-token(@class, 'content-body')][not(ancestor::*[contains-token(@class, 'rdfa-editor-content')])]" mode="ixsl:ondrop">
        <xsl:choose>
            <xsl:when test="not(array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'application/vnd.atomgraph.linkeddatahub.block')">
                <xsl:next-match/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:apply-templates select="./div[contains-token(@class, 'drag-over')]" mode="#current"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- BLOCK CREATION -->

    <!-- Creates a block of $for-class after $block, reusing the document-level create-instance chain from
         form.xsl wholesale: the class's SPIN constructor is fetched and instantiated exactly as it is for
         the action-bar Create button, so a chart or view picks up ldh:TitleConstructor and
         ldh:DescriptionConstructor (def.ttl) rather than hand-rolling a dct:title slot. The only thing this
         flow adds is $properties - the triples that bind the new block to its query - folded into the
         constructor prototype by ldh:add-constructed-properties below.
         Called with the clicked button as the context item: $doc-uri is resolved off it. -->

    <xsl:template name="ldh:CreateBlock">
        <xsl:context-item as="element()" use="required"/>
        <xsl:param name="block" as="element()"/> <!-- the block the new one is inserted after -->
        <xsl:param name="for-class" as="xs:anyURI"/>
        <xsl:param name="properties" as="element()*"/> <!-- RDF/XML property elements for the new instance -->

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="doc-uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>
        <xsl:variable name="id" select="'id' || ac:uuid()" as="xs:string"/>
        <!-- the new block is a member of the document, so the form goes beside the block's row rather than
             beside the card inside it: a row form inserted into the anchor's row is what the save then
             replaces, since ldh:form-horizontal-submit-success renders a whole row and swaps out the row
             the submitted block sits in - the block the create was launched from, not the new one -->
        <xsl:variable name="anchor" select="($block/ancestor::div[contains-token(@class, 'ldh-block-row')][parent::div[contains-token(@class, 'content-body')]][1], $block)[1]" as="element()"/>

        <xsl:variable name="context" as="map(*)" select="map{
            'method': 'post',
            'for-class': $for-class,
            'doc-uri': $doc-uri,
            'base-uri': $doc-uri,
            'this': xs:anyURI($doc-uri || '#' || $id),
            'properties': $properties,
            'insert-anchor': $anchor,
            'insert-method': 'ixsl:insert-after'
        }"/>

        <ixsl:promise select="ixsl:resolve($context) =>
            ixsl:then(ldh:load-constructed-doc#1) =>
            ixsl:then(ldh:http-request-threaded(?, 'constructed-doc-request', 'constructed-doc-response')) =>
            ixsl:then(ldh:handle-response(?, 'constructed-doc-response')) =>
            ixsl:then(ldh:set-constructed-doc#1) =>
            ixsl:then(ldh:add-constructed-properties#1) =>
            ixsl:then(ldh:set-row-form-resource#1) =>
            ixsl:then(ldh:load-constructors#1) =>
            ixsl:then(ldh:http-request-threaded(?, 'constructors-request', 'constructors-response')) =>
            ixsl:then(ldh:handle-response(?, 'constructors-response')) =>
            ixsl:then(ldh:set-constructors#1) =>
            ixsl:then(ldh:load-shapes#1) =>
            ixsl:then(ldh:http-request-threaded(?, 'shapes-request', 'shapes-response')) =>
            ixsl:then(ldh:handle-response(?, 'shapes-response')) =>
            ixsl:then(ldh:set-shapes#1) =>
            ixsl:then(ldh:fire-load-set-parallel(?, [
              [ ldh:load-type-metadata#1,     'type-metadata-request',     'type-metadata-response',     ldh:set-type-metadata#1 ],
              [ ldh:load-property-metadata#1, 'property-metadata-request', 'property-metadata-response', ldh:set-property-metadata#1 ],
              [ ldh:load-constraints#1,       'constraints-request',       'constraints-response',       ldh:set-constraints#1 ]
            ])) =>
            ixsl:then(ldh:render-add-row-form#1) =>
            ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure(($anchor//div[contains-token(@class, 'main')])[1], 'form-not-loaded', ?)"/>
    </xsl:template>

    <!-- folds context('properties') into the constructor prototype for context('for-class'), between the
         constructor fetch and its instantiation, so the added triples go through ldh:SetResourceID with
         the rest and end up on the same subject -->
    <xsl:function name="ldh:add-constructed-properties" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="properties" select="$context('properties')" as="element()*"/>

        <xsl:choose>
            <xsl:when test="empty($properties)">
                <xsl:sequence select="$context"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:variable name="constructed-doc" as="document-node()">
                    <xsl:document>
                        <xsl:apply-templates select="$context('constructed-doc')" mode="ldh:AddConstructedProperties">
                            <xsl:with-param name="for-class" select="$context('for-class')" tunnel="yes"/>
                            <xsl:with-param name="properties" select="$properties" tunnel="yes"/>
                        </xsl:apply-templates>
                    </xsl:document>
                </xsl:variable>

                <xsl:sequence select="map:merge(($context, map{ 'constructed-doc': $constructed-doc }), map{ 'duplicates': 'use-last' })"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- identity transform -->
    <xsl:template match="@* | node()" mode="ldh:AddConstructedProperties">
        <xsl:copy>
            <xsl:apply-templates select="@* | node()" mode="#current"/>
        </xsl:copy>
    </xsl:template>

    <!-- The prototype carries rdf:type $for-class; the tunnelled class cannot go in the match pattern, hence
         the test inside. A caller's value takes over the constructor's slot for the same predicate rather
         than being appended beside it - the row form renders one control per slot, so appending shows the
         predicate twice, once empty. Predicates the caller says nothing about keep their constructor slot,
         which is how title and description survive.
         The value comes from the caller, the type from the constructor: a slot pointing at a marker bnode
         (a blank node carrying nothing but rdf:type) declares that predicate's range, so a literal value
         inherits the marker's datatype. Nothing here knows which predicates it is handling. -->
    <xsl:template match="rdf:Description[rdf:type/@rdf:resource]" mode="ldh:AddConstructedProperties" priority="1">
        <xsl:param name="for-class" as="xs:anyURI" tunnel="yes"/>
        <xsl:param name="properties" as="element()*" tunnel="yes"/>

        <xsl:choose>
            <xsl:when test="rdf:type/@rdf:resource = $for-class">
                <xsl:variable name="prototype" select="." as="element()"/>
                <!-- A property the caller left blank carries no value to hand over, so it does not displace
                     anything: the constructor's slot stays and renders as the empty control it is for. Taking
                     the slot over with a valueless property loses the control entirely, since ac:FormControl
                     builds a literal's input from its text() node and there is none. -->
                <xsl:variable name="values" select="$properties[node() or @rdf:resource or @rdf:nodeID]" as="element()*"/>
                <xsl:variable name="names" select="for $value in $values return node-name($value)" as="xs:QName*"/>

                <xsl:copy>
                    <xsl:apply-templates select="@* | node()[empty(node-name(.)[. = $names])]" mode="#current"/>

                    <xsl:for-each select="$values">
                        <xsl:variable name="property" select="." as="element()"/>
                        <!-- the marker the constructor pointed this predicate at, if it declared one -->
                        <xsl:variable name="marker" select="$prototype/*[node-name(.) = node-name($property)]/@rdf:nodeID/key('resources', ., root($prototype))[not(* except rdf:type)]" as="element()*"/>
                        <xsl:variable name="datatype" select="$marker/rdf:type/@rdf:resource[starts-with(., '&xsd;')][1]" as="attribute()?"/>

                        <xsl:copy>
                            <!-- attributes before children: a literal property carries its value as a text
                                 node, and writing the datatype after that is an error -->
                            <xsl:apply-templates select="@*" mode="#current"/>

                            <xsl:if test="$datatype and not(@rdf:resource) and not(@rdf:nodeID) and not(@rdf:datatype)">
                                <xsl:attribute name="rdf:datatype" select="$datatype"/>
                            </xsl:if>

                            <xsl:apply-templates select="node()" mode="#current"/>
                        </xsl:copy>
                    </xsl:for-each>
                </xsl:copy>
            </xsl:when>
            <xsl:otherwise>
                <xsl:copy>
                    <xsl:apply-templates select="@* | node()" mode="#current"/>
                </xsl:copy>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- CALLBACKS -->

    <xsl:function name="ldh:load-block" ixsl:updating="yes" as="map(*)">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="thunk" as="function(map(*)) as item()*"/>
        <xsl:param name="ignored" as="item()?"/>

        <xsl:sequence select="
            $thunk($context) =>
                ixsl:then(
                    ldh:end-block-loading(
                        $context,
                        ?
                        )
                    )
          "/>
    </xsl:function>

    <!-- ontology-view block injection: ontology query (?property ldh:view ?block) → per-URI RDF fetch → render via ldh:BlockRow → insert + hydrate -->

    <xsl:function name="ldh:ontology-view-self-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:ontology-view-self-thunk</xsl:message>

        <xsl:sequence select="
            ixsl:resolve($context) =>
                ixsl:then(ldh:ontology-view-query-thunk#1)
        "/>
    </xsl:function>

    <xsl:function name="ldh:ontology-view-query-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:ontology-view-query-thunk</xsl:message>

        <xsl:sequence select="
            ixsl:http-request($context('request')) =>
                ixsl:then(ldh:rethread-response($context, ?)) =>
                ixsl:then(ldh:handle-response#1) =>
                ixsl:then(ldh:ontology-view-fetch-thunk#1)
        "/>
    </xsl:function>

    <!-- handle SPARQL XML response: fan out one HTTP fetch per view URI. ixsl:http-request only runs inside an
         active promise, so the fan-out itself is built in a callback (idiom: ldh:generate-containers-fanout) -->
    <xsl:function name="ldh:ontology-view-fetch-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:ontology-view-fetch-thunk</xsl:message>

        <xsl:sequence select="ixsl:resolve($context) => ixsl:then(ldh:ontology-view-fanout#1)"/>
    </xsl:function>

    <!-- one fetch → render → insert chain per view, joined with ixsl:all so this settles only once every view block
         is in the DOM. While the chains ran detached the caller settled as soon as the /ns query returned, and the
         deferred fragment scroll in ldh:RenderTab - which counts these factories down - ran against a document that
         held none of the injected blocks yet, falling through to the top of the page.
         ixsl:all is fail-fast, but an HTTP error status resolves rather than rejects (ldh:handle-response only
         retries a 429, and ldh:ontology-view-insert guards on 200), so only a network- or runtime-level failure
         rejects the join; it then surfaces through ldh:block-hydration-failure, which reports it and still counts
         the block down, leaving the scroll unblocked -->
    <xsl:function name="ldh:ontology-view-fanout" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>

        <!-- the views are joined onto a resource that has already rendered, so a query that could not name them reports
             beside it rather than failing the resource's own block -->
        <xsl:if test="not($response?status = 200 and $response?media-type = 'application/sparql-results+xml')">
            <xsl:for-each select="$context('container')/div[contains-token(@class, 'row-main')]">
                <xsl:result-document href="?." method="ixsl:append-content">
                    <xsl:sequence select="ldh:error-alert('views-not-loaded', ldh:http-error-key($response), ())"/>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:if>

        <xsl:variable name="view-contexts" as="map(*)*">
            <xsl:if test="$response?status = 200 and $response?media-type = 'application/sparql-results+xml'">
                <xsl:variable name="results" select="$response?body" as="document-node()"/>

                <!-- one fetch per view; the first row of each group supplies the inline-creation metadata (multiple ?type/?forClass rows can occur) -->
                <xsl:for-each-group select="$results/srx:sparql/srx:results/srx:result[srx:binding[@name = 'block']/srx:uri]" group-by="srx:binding[@name = 'block']/srx:uri">
                    <xsl:variable name="view-uri" select="xs:anyURI(current-grouping-key())" as="xs:anyURI"/>
                    <xsl:variable name="view-request-uri" select="ldh:href(ac:document-uri($view-uri), map{})" as="xs:anyURI"/>
                    <xsl:variable name="view-request" select="map{ 'method': 'GET', 'href': $view-request-uri, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                    <!-- ?forClass is read from srx:uri only: bnode ranges (e.g. owl:unionOf lists) cannot be constructed -->
                    <xsl:variable name="view-metadata" as="map(*)*">
                        <xsl:for-each select="srx:binding[@name = 'property']/srx:uri">
                            <xsl:sequence select="map{ 'view-property': xs:anyURI(.) }"/>
                        </xsl:for-each>
                        <xsl:if test="srx:binding[@name = 'inverse']/srx:literal = 'true'">
                            <xsl:sequence select="map{ 'view-inverse': true() }"/>
                        </xsl:if>
                        <xsl:for-each select="srx:binding[@name = 'forClass']/srx:uri">
                            <xsl:sequence select="map{ 'view-for-class': xs:anyURI(.) }"/>
                        </xsl:for-each>
                        <xsl:for-each select="srx:binding[@name = 'showWhenEmpty']/srx:literal">
                            <xsl:sequence select="map{ 'view-show-when-empty': string(.) }"/>
                        </xsl:for-each>
                    </xsl:variable>
                    <!-- use-last: $context arrives carrying the /ns view query under 'request' and the view fetch has to
                         displace it, since ldh:retry-request re-fires whatever 'request' holds when a 429 comes back -->
                    <xsl:sequence select="map:merge(($context, map{ 'request': $view-request, 'view-uri': $view-uri }, $view-metadata), map{ 'duplicates': 'use-last' })"/>
                </xsl:for-each-group>
            </xsl:if>
        </xsl:variable>

        <!-- views share their definition documents - every ldh:inverseView view of a dataspace lives in its one
             namespace ontology document - so the document, and the labels of what it mentions, are loaded once per
             distinct document and every view defined in it renders from that one response. Per view this was one GET
             of the whole ontology plus three metadata lookups that came out byte-identical. The fetch goes through the
             document pool, which also answers ldh:view-query-thunk's GET of the same document for each view's query -->
        <xsl:variable name="hrefs" select="distinct-values(for $view-context in $view-contexts return $view-context?request?href)" as="xs:string*"/>
        <xsl:sequence select="
            ixsl:all(array {
                for $href in $hrefs return
                    ldh:ontology-view-document-load($view-contexts[?request?href = $href])
            }) => ixsl:then(ldh:ontology-views-inserted($context, ?))
            "/>
    </xsl:function>

    <!-- load one view definition document and its metadata, then render every view it defines. $view-contexts all
         request the same document; the first one's request is sent -->
    <xsl:function name="ldh:ontology-view-document-load" as="item()*" ixsl:updating="yes">
        <xsl:param name="view-contexts" as="map(*)+"/>

        <xsl:sequence select="
            ldh:http-request-pooled($view-contexts[1]('request')) =>
                ixsl:then(ldh:rethread-response($view-contexts[1], ?)) =>
                ixsl:then(ldh:handle-response#1) =>
                ixsl:then(ldh:fire-load-set-parallel(?, [
                  [ ldh:load-object-metadata#1,   'metadata-request',          'metadata-response',          ldh:set-object-metadata#1 ],
                  [ ldh:load-object-metadata#1,   'ns-metadata-request',       'ns-metadata-response',       ldh:set-object-metadata-ns#1 ],
                  [ ldh:load-property-metadata#1, 'property-metadata-request', 'property-metadata-response', ldh:set-property-metadata#1 ]
                ])) =>
                ixsl:then(ldh:merge-object-metadata#1) =>
                ixsl:then(ldh:ontology-view-document-render(?, $view-contexts))
        "/>
    </xsl:function>

    <!-- render each view of a loaded definition document: the shared context (the document's response and metadata)
         with only the view's own entries taken from its context - the rest of a view context is the outer context, whose
         'response' is the /ns view query's results and would displace the document's -->
    <xsl:function name="ldh:ontology-view-document-render" as="item()*" ixsl:updating="yes">
        <xsl:param name="shared" as="map(*)"/>
        <xsl:param name="view-contexts" as="map(*)+"/>
        <xsl:variable name="view-keys" select="('view-uri', 'view-property', 'view-inverse', 'view-for-class', 'view-show-when-empty')" as="xs:string+"/>
        <xsl:variable name="shared" select="map:remove($shared, $view-keys)" as="map(*)"/>

        <xsl:sequence select="
            ixsl:all(array {
                for $view-context in $view-contexts return
                    ixsl:resolve(map:merge(($shared, for $key in $view-keys[map:contains($view-context, .)] return map{ $key: $view-context($key) }))) =>
                        ixsl:then(ldh:ontology-view-render-thunk#1)
            })
        "/>
    </xsl:function>

    <!-- join callback for the view fan-out. The per-view contexts have served their purpose by the time their blocks
         are in the DOM, so the outer context flows on unchanged and the chain's only remaining job is having settled -->
    <xsl:function name="ldh:ontology-views-inserted" as="map(*)" ixsl:updating="no">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="results" as="item()*"/>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- render one view block from its loaded RDF.
         Nothing is probed here any more: which container a view creates into is a question about its
         results, not about its declaration, so block/view.xsl asks it once the results are in and probes
         whichever container the answer names (ldh:ViewContainer). This stayed a thunk because the caller
         has to settle after the block is in the DOM, not before it is fetched - see ldh:ontology-view-fanout -->
    <xsl:function name="ldh:ontology-view-render-thunk" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:ontology-view-render-thunk</xsl:message>

        <xsl:sequence select="ldh:ontology-view-insert($context)"/>
    </xsl:function>

    <!-- extract acl:mode URIs from a container HEAD response's Link headers (emitted by ResponseHeadersFilter, forwarded for remote containers by ProxyRequestFilter); same parsing as ldh:rdf-document-response. A non-200 response yields no modes, which downstream reads as no Create button. Called from ldh:view-container-acl-thunk once a view's container has been determined -->
    <xsl:function name="ldh:set-container-acl-modes" as="map(*)" ixsl:updating="no">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('container-response')" as="map(*)"/>
        <xsl:variable name="acl-modes" select="ldh:link-targets($response?headers?link, '&acl;mode')" as="xs:anyURI*"/>

        <xsl:sequence select="map:merge(($context, map{ 'container-acl-modes': $acl-modes }))"/>
    </xsl:function>

    <!-- append the rendered view block into the wrapper's .span12 alongside the typed resource block, stamp the inline-creation metadata as data-* attributes, hydrate via existing ldh:Hydrate chain -->
    <xsl:function name="ldh:ontology-view-insert" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="span12" select="$container/div[contains-token(@class, 'row-main')]" as="element()"/>
        <xsl:variable name="view-uri" select="$context('view-uri')" as="xs:anyURI"/>
        <xsl:variable name="base-uri" select="$context('base-uri')" as="xs:anyURI"/>

        <xsl:message>ldh:ontology-view-insert</xsl:message>

        <xsl:choose>
            <xsl:when test="$response?status = 200 and $response?media-type = 'application/rdf+xml'">
                <xsl:variable name="view-rdf" select="$response?body" as="document-node()"/>
                <xsl:variable name="view-resource" select="key('resources', $view-uri, $view-rdf)" as="element()?"/>

                <xsl:choose>
                    <xsl:when test="exists($view-resource)">
                        <!-- the block is derived, not stored: re-deriving it on the next load has to reproduce the same
                             subject URI, so the fragment is a function of what identifies the block - the host resource
                             and the view attached to it. Both are needed: ldh:Hydrate visits every wrapper, so a
                             container listing injects the same view under each of its children, and the view URI alone
                             would give them all one @about. A space separates the two because a URI cannot contain one -->
                        <xsl:variable name="id" select="'id' || ldh:hash-code($container/@about || ' ' || $view-uri)" as="xs:string"/>
                        <!-- append into the wrapper's .span12 so the new block's ancestor::*[@about][1] is the outer #this with @about ending in #this -->
                        <xsl:for-each select="$span12">
                            <xsl:result-document href="?." method="ixsl:append-content">
                                <!-- the same card a stored view block is, minus the chrome a derived block cannot
                                     carry - the parameter set ldh:Object's embed passes in block/object.xsl, since
                                     both render a resource fetched from another document into this one's flow.
                                     is-embedded says so in the DOM and is what ldh.css reads to recognise a grouped
                                     row; it paints nothing here, since the row is the surface and members flatten.
                                     No drag grip or reorder (that needs rdf:_N membership in this document), no
                                     loading bar (the host block's own bar already spans this load), no edit pencil at
                                     any access level (the derived resource is no subject in a retrievable document
                                     graph, so the row form's exactly-one $resource comes up empty, and ontology terms
                                     are authored in the admin app), and no backlinks (they would query the synthetic
                                     #id fragment below, which no graph holds) -->
                                <xsl:apply-templates select="$view-resource" mode="ldh:BlockRow">
                                    <xsl:with-param name="about" select="xs:anyURI($base-uri || '#' || $id)"/>
                                    <xsl:with-param name="id" select="$id"/>
                                    <xsl:with-param name="row-member" select="true()"/>
                                    <xsl:with-param name="show-block-bar" select="false()"/>
                                    <xsl:with-param name="embedded" select="true()" tunnel="yes"/>
                                    <xsl:with-param name="show-drag-handle" select="false()" tunnel="yes"/>
                                    <xsl:with-param name="show-edit-button" select="false()" tunnel="yes"/>
                                    <xsl:with-param name="show-links" select="false()" tunnel="yes"/>
                                    <xsl:with-param name="property-metadata" select="$context('property-metadata')" tunnel="yes"/>
                                    <xsl:with-param name="object-metadata" select="$context('object-metadata')" tunnel="yes"/>
                                </xsl:apply-templates>
                            </xsl:result-document>
                        </xsl:for-each>

                        <!-- hydrate the freshly-injected wrapper through the view hook in client/block/view.xsl.
                             Addressed by @id, not by position: a resource carrying several ontology views has one
                             of these chains per view running concurrently under the ixsl:all fan-out, and $id is
                             already unique per host-and-view -->
                        <xsl:variable name="injected" select="$span12/*[@id = $id]" as="element()?"/>
                        <xsl:choose>
                            <xsl:when test="exists($injected)">
                                <!-- stamp inline-creation metadata before hydration so ldh:RenderViewResults can read it off the wrapper -->
                                <xsl:for-each select="$injected">
                                    <xsl:if test="map:contains($context, 'view-property')">
                                        <ixsl:set-attribute name="data-property" select="string($context('view-property'))" object="."/>
                                    </xsl:if>
                                    <xsl:if test="map:contains($context, 'view-inverse')">
                                        <ixsl:set-attribute name="data-inverse" select="'true'" object="."/>
                                    </xsl:if>
                                    <xsl:if test="map:contains($context, 'view-for-class')">
                                        <ixsl:set-attribute name="data-for-class" select="string($context('view-for-class'))" object="."/>
                                    </xsl:if>
                                    <xsl:if test="map:contains($context, 'view-show-when-empty')">
                                        <ixsl:set-attribute name="data-show-when-empty" select="string($context('view-show-when-empty'))" object="."/>
                                    </xsl:if>
                                </xsl:for-each>

                                <!-- joined rather than fired: the block's own view results are what give it its height, and
                                     the deferred fragment scroll upstream would otherwise land on a block that then grows under it -->
                                <xsl:sequence select="ldh:hydrate($injected) => ixsl:then(ldh:ontology-views-inserted($context, ?))"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:sequence select="$context"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:sequence select="$context"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>
            <!-- one view that could not be read: the others still join, so it reports where it would have been appended -->
            <xsl:otherwise>
                <xsl:for-each select="$span12">
                    <xsl:result-document href="?." method="ixsl:append-content">
                        <xsl:sequence select="ldh:error-alert('views-not-loaded', ldh:http-error-key($response), $view-uri)"/>
                    </xsl:result-document>
                </xsl:for-each>

                <xsl:sequence select="$context"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- object-metadata fetch helpers:shared between view.xsl's view-results chain and client.xsl's document-load chain. Build a metadata-request from the cross-doc object URIs in the response RDF (read from $response-key in context); the chain then fires it via ldh:http-request-threaded(?, 'metadata-request', 'metadata-response') and ldh:set-object-metadata stores the result body under 'object-metadata' for the $object-metadata tunnel consumed by ac:object-label. -->

    <xsl:function name="ldh:load-object-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:sequence select="ldh:load-object-metadata($context, 'response')"/>
    </xsl:function>

    <xsl:function name="ldh:load-object-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="response-key" as="xs:string"/>
        <xsl:variable name="endpoint" select="$context('endpoint')" as="xs:anyURI"/>
        <!-- prefer caller-supplied object-uris in context (form flows compute these from $resource or $body upstream); fall back to extracting from the named response (block flows) -->
        <xsl:variable name="object-uris" as="xs:string*" select="
            if (map:contains($context, 'object-uris')) then $context('object-uris')
            else
                let $response := $context($response-key)
                return if ($response?status = 200 and $response?media-type = 'application/rdf+xml')
                       then distinct-values($response?body/rdf:RDF/rdf:Description/*/@rdf:resource[not(key('resources', .))])
                       else ()"/>
        <xsl:variable name="values" select="' VALUES $this { ' || string-join(for $uri in $object-uris return '&lt;' || $uri || '&gt;', ' ') || ' }'" as="xs:string"/>
        <xsl:variable name="query-string" select="$ldh:object-metadata-query || $values" as="xs:string"/>
        <xsl:variable name="request" select="map{ 'method': 'POST', 'href': ldh:href($endpoint), 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
        <!-- second request resolves labels of object URIs that are ontology terms (rdf:type/class values etc.) from the /ns endpoint, whose graph-free query targets the in-memory ontology default graph; merged with the /sparql result by ldh:merge-object-metadata -->
        <xsl:variable name="ns-query-string" select="$ldh:object-metadata-ns-query || $values" as="xs:string"/>
        <xsl:variable name="ns-request" select="map{ 'method': 'POST', 'href': ldh:href(resolve-uri('ns', lds:base())), 'media-type': 'application/sparql-query', 'body': $ns-query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>

        <xsl:message>ldh:load-object-metadata</xsl:message>

        <!-- always emit both requests so the downstream http-request-threaded steps have keys to read; empty VALUES results in empty responses which set-object-metadata / set-object-metadata-ns store as empty documents and ac:object-label falls through to its fragment fallback -->
        <!-- the '-empty' flags let ldh:fire-load-set-parallel / ldh:http-request-threaded answer a lookup with no URIs locally;
             the requests are still emitted for any caller that sends them itself -->
        <xsl:sequence select="map:merge(($context, map{ 'metadata-request': $request, 'ns-metadata-request': $ns-request, 'metadata-request-empty': empty($object-uris), 'ns-metadata-request-empty': empty($object-uris) }))"/>
    </xsl:function>

    <xsl:function name="ldh:set-object-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('metadata-response')" as="map(*)"/>

        <xsl:message>ldh:set-object-metadata</xsl:message>

        <!-- view-block chain tracks progress; document-load chain doesn't -->
        <xsl:if test="map:contains($context, 'cache')">
            <xsl:sequence select="ldh:update-progress-counter($context('cache'), $context, 'complete', ())"/>
        </xsl:if>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:variable name="object-metadata" select="?body" as="document-node()?"/>
                    <xsl:sequence select="map:merge(($context, map{ 'object-metadata': $object-metadata }))"/>
                </xsl:when>
                <xsl:otherwise>
                    <!-- ignore object metadata loading errors - treat as empty metadata -->
                    <xsl:sequence select="$context"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <!-- stores the /ns object-metadata response (labels for object URIs that are ontology terms) under 'object-metadata-ns'; ldh:merge-object-metadata folds it into 'object-metadata'. Error-tolerant: a non-2xx response is treated as empty metadata -->
    <xsl:function name="ldh:set-object-metadata-ns" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('ns-metadata-response')" as="map(*)"/>

        <xsl:message>ldh:set-object-metadata-ns</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:variable name="object-metadata-ns" select="?body" as="document-node()?"/>
                    <xsl:sequence select="map:merge(($context, map{ 'object-metadata-ns': $object-metadata-ns }))"/>
                </xsl:when>
                <xsl:otherwise>
                    <!-- ignore ontology metadata loading errors - treat as empty metadata -->
                    <xsl:sequence select="$context"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <!-- merges the /sparql ('object-metadata') and /ns ('object-metadata-ns') label documents into a single 'object-metadata' document (via ldh:merge-metadata → ldh:MergeRDF mode) consumed by ac:object-label. use-last because 'object-metadata' already exists in the context -->
    <xsl:function name="ldh:merge-object-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:message>ldh:merge-object-metadata</xsl:message>

        <xsl:variable name="merged" select="ldh:merge-metadata($context('object-metadata'), $context('object-metadata-ns'))" as="document-node()"/>
        <xsl:sequence select="map:merge(($context, map{ 'object-metadata': $merged }), map{ 'duplicates': 'use-last' })"/>
    </xsl:function>

    <!-- property-metadata fetch helpers: mirror the object-metadata pair above, but DESCRIBE the property URIs (rdfs:label / skos:prefLabel etc. resolved via the application's /ns ontology store) so that ac:property-label can resolve vocabulary labels client-side. Chain wiring: ldh:http-request-threaded(?, 'property-metadata-request', 'property-metadata-response') then ldh:set-property-metadata stores the body under 'property-metadata' for the tunnel consumed by ac:property-label. -->

    <xsl:function name="ldh:load-property-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:sequence select="ldh:load-property-metadata($context, 'response')"/>
    </xsl:function>

    <xsl:function name="ldh:load-property-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="response-key" as="xs:string"/>
        <!-- prefer caller-supplied property-uris in context (form flows compute these from $resource or $body upstream); fall back to extracting from the named response (block flows) -->
        <xsl:variable name="property-uris" as="xs:string*" select="
            if (map:contains($context, 'property-uris')) then $context('property-uris')
            else
                let $response := $context($response-key)
                return if ($response?status = 200 and $response?media-type = 'application/rdf+xml')
                       then distinct-values($response?body/rdf:RDF/rdf:Description/*/concat(namespace-uri(), local-name()))
                       else ()"/>
        <xsl:variable name="query-string" select="$ldh:property-metadata-query || ' VALUES $Type { ' || string-join(for $uri in $property-uris return '&lt;' || $uri || '&gt;', ' ') || ' }'" as="xs:string"/>
        <xsl:variable name="request" select="map{ 'method': 'POST', 'href': ldh:href(resolve-uri('ns', lds:base())), 'media-type': 'application/sparql-query', 'body': $query-string, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>

        <xsl:message>ldh:load-property-metadata</xsl:message>

        <xsl:sequence select="map:merge(($context, map{ 'property-metadata-request': $request, 'property-metadata-request-empty': empty($property-uris) }))"/>
    </xsl:function>

    <xsl:function name="ldh:set-property-metadata" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('property-metadata-response')" as="map(*)"/>

        <xsl:message>ldh:set-property-metadata</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:variable name="property-metadata" select="?body" as="document-node()?"/>
                    <xsl:sequence select="map:merge(($context, map{ 'property-metadata': $property-metadata }))"/>
                </xsl:when>
                <xsl:otherwise>
                    <!-- ignore property metadata loading errors - treat as empty metadata -->
                    <xsl:sequence select="$context"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <xsl:function name="ldh:end-block-loading" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="ignored" as="item()?"/>

        <xsl:variable name="container" select="$context('container')" as="element()"/>

        <!-- end the loading state of the container's own block: a derived or embedded container never carries the state itself, so the nearest-block test keeps this call off the host's bar -->
        <xsl:for-each select="$container/ancestor-or-self::div[contains-token(@class, 'block')][1][contains-token(@class, 'is-loading')]">
            <xsl:for-each select="./div[contains-token(@class, 'ldh-block-bar')]">
                <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:for-each>
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-loading', false())"/>
            <ixsl:remove-attribute name="aria-busy"/>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- Progress tracking with dynamic counters -->

    <xsl:function name="ldh:update-progress-counter" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="cache" as="item()"/>
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="action" as="xs:string"/>
        <xsl:param name="value" as="xs:integer?"/>

        <xsl:choose>
            <!-- Initialize with total step count -->
            <xsl:when test="$action = 'init'">
                <xsl:variable name="total-steps" select="if (exists($value)) then $value else 4" as="xs:integer"/>
                <xsl:variable name="step-size" select="100 div $total-steps" as="xs:double"/>

                <ixsl:set-property name="current-progress" select="0" object="$cache"/>
                <ixsl:set-property name="step-size" select="$step-size" object="$cache"/>
                <ixsl:set-property name="completed-steps" select="0" object="$cache"/>
                <ixsl:set-property name="total-steps" select="$total-steps" object="$cache"/>
                <ixsl:set-property name="start-time" select="ixsl:call(ixsl:window(), 'Date.now', [])" object="$cache"/>

                <!-- Display 0% -->
                <xsl:sequence select="ldh:display-progress($cache, $context, 0)"/>
            </xsl:when>

            <!-- Increment progress by one step -->
            <xsl:when test="$action = 'complete'">
                <xsl:variable name="step-size" select="ixsl:get($cache, 'step-size')" as="xs:double"/>
                <xsl:variable name="completed-steps" select="xs:integer(ixsl:get($cache, 'completed-steps')) + 1" as="xs:integer"/>
                <xsl:variable name="total-steps" select="xs:integer(ixsl:get($cache, 'total-steps'))" as="xs:integer"/>
                <xsl:variable name="progress" select="min((($completed-steps * $step-size), 100))" as="xs:double"/>
                <xsl:variable name="elapsed" select="ixsl:call(ixsl:window(), 'Date.now', []) - ixsl:get($cache, 'start-time')" as="xs:double"/>

                <ixsl:set-property name="completed-steps" select="$completed-steps" object="$cache"/>
                <ixsl:set-property name="current-progress" select="$progress" object="$cache"/>

                <xsl:sequence select="ldh:display-progress($cache, $context, $progress)"/>
            </xsl:when>
        </xsl:choose>
    </xsl:function>

    <!-- Helper: Update the block bar -->
    <xsl:function name="ldh:display-progress" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="cache" as="item()"/>
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="percent" as="xs:double"/>

        <xsl:if test="map:contains($context, 'container')">
            <xsl:variable name="container" select="$context('container')" as="element()"/>

            <!-- the bar must belong to the container's own block (a derived or embedded container would otherwise drive its host's bar) -->
            <xsl:for-each select="$container/ancestor-or-self::div[contains-token(@class, 'block')][1][contains-token(@class, 'is-loading')]">
                <xsl:for-each select="./div[contains-token(@class, 'ldh-block-bar')]">
                    <!-- a determinate width stops the indeterminate sweep -->
                    <ixsl:set-style name="--p" select="$percent || '%'"/>
                    <ixsl:set-attribute name="aria-valuenow" select="string(round($percent))"/>
                </xsl:for-each>
            </xsl:for-each>

            <!-- auto-remove when 100% -->
            <xsl:if test="$percent ge 100">
                <xsl:sequence select="ldh:end-block-loading(map{ 'container': $container }, ())[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:if>
        </xsl:if>
    </xsl:function>

    <!-- block delete -->

    <xsl:function name="ldh:block-delete-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="block" select="$context('block')" as="element()"/>

        <xsl:choose>
            <xsl:when test="$response?status = (200, 204)">
                <!-- the delete changed the graph, so the tag the page holds is now stale and the next
                     conditional write to this document would be refused 412 quoting it -->
                <xsl:sequence select="ldh:set-document-etag($context('doc-uri'), $response?headers?etag)"/>

                <!-- the whole row goes: removing only the card would leave an empty .ldh-block-row shell -->
                <xsl:for-each select="($block/ancestor::div[contains-token(@class, 'ldh-block-row')][1], $block)[1]">
                    <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ldh:response-error($response)"/>
            </xsl:otherwise>
        </xsl:choose>

        <xsl:sequence select="$context"/>
    </xsl:function>
    
    <!-- block move (drag & drop) -->

    <xsl:function name="ldh:block-moved" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>

        <ixsl:set-style name="cursor" select="''" object="ixsl:page()//body"/>

        <xsl:choose>
            <!-- the move rewrote the document's rdf:_N sequence, so every validator taken before it - the
                 one this write quoted included - is now stale. Recording the tag the 204 answered with is
                 what makes the SECOND move of a page session possible: without it the next PATCH quotes
                 the tag the page loaded with and is refused 412 -->
            <xsl:when test="$response?status = 204">
                <xsl:sequence select="ldh:set-document-etag($context('doc-uri'), $response?headers?etag)"/>
            </xsl:when>
            <!-- revert the optimistic DOM move if the PATCH failed -->
            <xsl:otherwise>
                <xsl:variable name="source-block" select="$context('source-block')" as="element()"/>
                <xsl:choose>
                    <xsl:when test="exists($context('source-next'))">
                        <xsl:sequence select="ixsl:call($context('source-next'), 'before', [ $source-block ])[current-date() lt xs:date('2000-01-01')]"/>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:sequence select="ixsl:call($source-block/.., 'append', [ $source-block ])[current-date() lt xs:date('2000-01-01')]"/>
                    </xsl:otherwise>
                </xsl:choose>

                <xsl:sequence select="ldh:response-error($response)"/>
            </xsl:otherwise>
        </xsl:choose>

        <xsl:sequence select="$context"/>
    </xsl:function>

</xsl:stylesheet>
