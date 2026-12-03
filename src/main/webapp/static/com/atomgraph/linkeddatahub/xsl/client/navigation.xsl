<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY void   "http://rdfs.org/ns/void#">
    <!ENTITY sp     "http://spinrdf.org/sp#">
    <!ENTITY sioc   "http://rdfs.org/sioc/ns#">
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
xmlns:srx="&srx;"
xmlns:sd="&sd;"
xmlns:void="&void;"
xmlns:sp="&sp;"
xmlns:sioc="&sioc;"
extension-element-prefixes="ixsl"
exclude-result-prefixes="#all"
>

    <!-- KEYS -->

    <xsl:key name="type-count" match="srx:result" use="srx:binding[@name = 'type']/srx:uri"/>

    <!-- PARAMS -->

    <!-- the classes the drawer lists, ranked by their instances as the dataset's VoID description counts them: the platform
         keeps the counts as documents are written, so the list reads ten rows instead of counting every typed resource.
         Ties are broken by the class: the description is built afresh for each request, so classes with equal counts
         came back in a different order, and across the tenth row a different set, on every load -->
    <xsl:param name="ldh:class-partitions-string" as="xs:string">
<![CDATA[
PREFIX  void: <http://rdfs.org/ns/void#>

SELECT  ?type ?count
WHERE
  { ?dataset  void:classPartition  ?partition .
    ?partition  void:class  ?type ;
              void:entities  ?count
  }
ORDER BY DESC(?count) ?type
LIMIT   10
]]>
    </xsl:param>

    <!-- the fallback, for an endpoint whose store links no VoID description: any ten classes that have instances, not
         the ten largest. Ranking them means counting every typed resource in the store - measured at over 60 s on a
         35M-triple dataset, past the store's query timeout, so the list never loaded - while DISTINCT with LIMIT stops
         at the tenth type it meets. A store small enough to count can override this with a query that binds ?count:
         the list then ranks by it and shows it. The platform's own statistics are not listed -->
    <xsl:param name="ldh:class-types-string" as="xs:string">
<![CDATA[
SELECT DISTINCT  ?type
WHERE
  {   { ?s  a  ?type }
    UNION
      { GRAPH ?g
          { ?s  a  ?type }
        FILTER ( ?g != <urn:linkeddatahub:statistics> )
      }
  }
LIMIT   10
]]>
    </xsl:param>

    <xsl:param name="ldh:geo-resources-string" as="xs:string">
<![CDATA[
PREFIX geo: <http://www.w3.org/2003/01/geo/wgs84_pos#>
PREFIX dct: <http://purl.org/dc/terms/>

SELECT DISTINCT ?resource
WHERE
  { GRAPH ?graph
      { ?resource  geo:lat   ?lat ;
                   geo:long  ?long
        OPTIONAL
          { ?resource  a  ?type }
        OPTIONAL
          { ?resource  dct:title  ?title }
      }
  }
ORDER BY ?title
]]>
    </xsl:param>

    <xsl:param name="ldh:latest-resources-string" as="xs:string">
<![CDATA[
PREFIX dct: <http://purl.org/dc/terms/>

SELECT DISTINCT ?dated
WHERE
  { GRAPH ?graph
      { ?dated  dct:created  ?created }
  }
ORDER BY DESC(?created)
]]>
    </xsl:param>

    <!-- TEMPLATES -->
    
    <xsl:template name="ldh:DataspaceDrawer">
        <xsl:param name="base" select="lds:base()" as="xs:anyURI"/>
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'left-sidebar ldh-sidebar'" as="xs:string?"/>

        <!-- the dataspace drawer (§19): it slides over the content and dismisses via its backdrop.
             Closed by default: inert takes its subtree out of the tab order and away from AT while
             transform/visibility (app.css) hide it; the mouse reaching the screen's left edge opens it -->
        <div inert="">
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
            <xsl:attribute name="aria-label" select="ac:label(key('resources', 'dataspace-navigation', ldh:translations()))"/>

            <div class="sb-head">
                <!-- dataspace-scoped search form: typing happens here, and submitting opens the search
                     dialog pre-populated with the typed text (the ⌘K handler submits this form too) -->
                <form class="search-form sb-search" accept-charset="UTF-8" title="{ac:label(key('resources', 'search-title', ldh:translations()))}">
                    <span class="msi sm" aria-hidden="true">search</span>
                    <input type="search" name="q" placeholder="{ac:label(key('resources', 'search-placeholder', ldh:translations()))}"/>
                    <kbd>⌘K</kbd>
                </form>
                <button type="button" class="ac-iconbtn sz-xs in-neutral ap-ghost btn-close-sidebar" aria-label="{ac:label(key('resources', 'hide-navigation', ldh:translations()))}">
                    <span class="msi sm" aria-hidden="true">close</span>
                </button>
            </div>

            <!-- one scroll box for all sections, so the search row stays pinned -->
            <div class="sb-scroll">
                <!-- document tree container: the containment axis -->
                <div class="document-tree sb-section">
                    <h3 class="sb-heading">
                        <span>
                            <xsl:apply-templates select="key('resources', 'document-tree', ldh:translations())" mode="ac:label"/>
                        </span>
                    </h3>

                    <ul class="ldh-tree">
                        <li>
                            <div class="tree-row" style="--depth: 0">
                                <button type="button" class="ac-iconbtn sz-xs in-neutral ap-ghost btn-expand-tree" aria-expanded="false">
                                    <span class="msi sm" aria-hidden="true">chevron_right</span>
                                </button>
                                <a class="tree-link" href="{$base}">
                                    <span class="msi sm tree-icon" aria-hidden="true">home</span>
                                    <span class="tree-label">
                                        <xsl:apply-templates select="key('resources', 'root', ldh:translations())" mode="ac:label"/>
                                    </span>
                                </a>
                            </div>
                        </li>
                    </ul>
                </div>

                <!-- class list container: the type axis, cutting across containment -->
                <div class="class-list sb-section">
                    <h3 class="sb-heading">
                        <span>
                            <xsl:apply-templates select="key('resources', 'classes', ldh:translations())" mode="ac:label"/>
                        </span>
                    </h3>

                    <ul class="sb-classes">
                        <!-- class list will be loaded dynamically -->
                    </ul>
                </div>

                <!-- other section -->
                <div class="other-views sb-section">
                    <h3 class="sb-heading">
                        <span>
                            <xsl:apply-templates select="key('resources', 'other', ldh:translations())" mode="ac:label"/>
                        </span>
                    </h3>

                    <ul class="sb-other">
                        <li>
                            <button type="button" class="tree-link btn-geo">
                                <span class="msi sm tree-icon" aria-hidden="true">location_on</span>
                                <span class="tree-label">
                                    <xsl:apply-templates select="key('resources', 'geo', ldh:translations())" mode="ac:label"/>
                                </span>
                                <!-- trailing glyph marking an entry that opens a dialog rather than navigating -->
                                <span class="msi sm sb-out" aria-hidden="true">open_in_new</span>
                            </button>
                        </li>
                        <li>
                            <button type="button" class="tree-link btn-latest">
                                <span class="msi sm tree-icon" aria-hidden="true">history</span>
                                <span class="tree-label">
                                    <xsl:apply-templates select="key('resources', 'latest', ldh:translations())" mode="ac:label"/>
                                </span>
                                <span class="msi sm sb-out" aria-hidden="true">open_in_new</span>
                            </button>
                        </li>
                    </ul>
                </div>
            </div>
        </div>
    </xsl:template>
    
    <xsl:template name="ldh:DocTreeActivateHref">
        <xsl:context-item as="element()" use="required"/> <!-- document tree container -->
        <xsl:param name="href" as="xs:anyURI"/>

        <!-- strip query params from href to ensure consistent matching -->
        <xsl:variable name="target-uri" select="ac:document-uri($href)" as="xs:anyURI"/>

        <!-- make the previously active list items inactive (the state rides the li so the ground spans
             the disclosure control; aria-current rides the anchor) -->
        <xsl:for-each select=".//li[contains-token(@class, 'is-active')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
            <xsl:for-each select="./div/a">
                <ixsl:remove-attribute name="aria-current"/>
            </xsl:for-each>
        </xsl:for-each>
        <!-- find li elements whose href (without query params) matches target href (without query params) -->
        <xsl:for-each select=".//li[./div/a[ac:document-uri(xs:anyURI(@href)) = $target-uri]]">
            <!-- mark the new list item as active -->
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', true())"/>
            <xsl:for-each select="./div/a">
                <ixsl:set-attribute name="aria-current" select="'page'"/>
            </xsl:for-each>
        </xsl:for-each>
    </xsl:template>

    <!-- update left-sidebar sections -->
    <xsl:template name="ldh:NavigationUpdate">
        <xsl:param name="href" as="xs:anyURI"/>

        <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'left-sidebar')]">
            <!-- activate the current URL in the document tree -->
            <xsl:for-each select=".//div[contains-token(@class, 'document-tree')]">
                <xsl:variable name="href-string" select="string($href)" as="xs:string"/>
                <xsl:variable name="target" select="xs:anyURI(if (contains($href-string, '?')) then substring-before($href-string, '?') else $href-string)" as="xs:anyURI"/>
                <xsl:call-template name="ldh:DocTreeExpandPathAndActivate">
                    <xsl:with-param name="container" select="."/>
                    <xsl:with-param name="target" select="$target"/>
                </xsl:call-template>
            </xsl:for-each>

            <!-- load the class list once: it describes the whole dataspace, not the document navigated to, so a
                 navigation has nothing to refresh in it. A list that has rows or is still loading is left alone -
                 reloading it on every navigation stacked identical requests behind a slow store -->
            <xsl:for-each select=".//div[contains-token(@class, 'class-list')]/ul[not(li)][not(@aria-busy = 'true')]">
                <xsl:call-template name="ldh:ClassListLoad">
                    <xsl:with-param name="container" select="."/>
                    <xsl:with-param name="endpoint" select="sd:endpoint()"/>
                    <xsl:with-param name="dataset" select="void:inDataset()"/>
                </xsl:call-template>
            </xsl:for-each>
        </xsl:for-each>
    </xsl:template>

    <xsl:template name="ldh:DocTreeExpandPathAndActivate">
        <xsl:param name="container" as="element()"/> <!-- document-tree element -->
        <xsl:param name="target" as="xs:anyURI"/> <!-- target document URI (already stripped of query params) -->

        <!-- find the root <li> element (first top-level li in the tree) -->
        <xsl:variable name="root-li" select="$container/ul/li[1]" as="element()?"/>

        <xsl:choose>
            <xsl:when test="$root-li">
                <!-- Start recursive descent from root -->
                <xsl:sequence select="ldh:doctree-descend($root-li, $target, $container)[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:message>ldh:DocTreeExpandPathAndActivate - no root found in tree</xsl:message>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- the document hierarchy's relation, named once: a document points at its container with
         sioc:has_container, a container at its parent with sioc:has_parent, and neither end carries
         the inverse. Shared by the disclosure and by ldh:doctree-descend, which walks the same
         relation ahead of the user -->
    <xsl:function name="ldh:doc-tree-children-query" as="xs:string">
        <xsl:param name="uri" as="xs:anyURI"/>

        <xsl:sequence select="ldh:doc-tree-children-query($uri, ())"/>
    </xsl:function>

    <!-- $path-uri: the document being opened to, so the child leading to it is in the page even when
         the container holds more children than one fetch returns -->
    <xsl:function name="ldh:doc-tree-children-query" as="xs:string">
        <xsl:param name="uri" as="xs:anyURI"/>
        <xsl:param name="path-uri" as="xs:anyURI?"/>

        <xsl:sequence select="ldh:tree-children-query($uri, (xs:anyURI('&sioc;has_parent'), xs:anyURI('&sioc;has_container')), (), $path-uri)"/>
    </xsl:function>

    <!-- binds the drawer's tree to containment. client/tree.xsl dispatches on the disclosure button, so
         matching the tree this button sits in is what selects the relation its children are loaded over -->
    <xsl:template match="button[ancestor::div[contains-token(@class, 'document-tree')]]" mode="ldh:TreeChildrenLoad">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="uri" as="xs:anyURI"/>

        <xsl:call-template name="ldh:TreeChildrenFetch">
            <xsl:with-param name="container" select="$container"/>
            <xsl:with-param name="uri" select="$uri"/>
            <xsl:with-param name="query" select="ldh:doc-tree-children-query($uri)"/>
        </xsl:call-template>
    </xsl:template>
    
    <!-- only a container can hold child documents, so only a container gets a disclosure. This is the
         document tree's half of ldh:TreeNode - the markup itself lives in client/tree.xsl, which must not
         know about sioc: - and the priority is what separates the two same-precedence rules -->
    <xsl:template match="*[@rdf:about][sioc:has_parent]" mode="ldh:TreeNode" priority="1">
        <xsl:next-match>
            <xsl:with-param name="expandable" select="true()"/>
        </xsl:next-match>
    </xsl:template>
    
    <!-- EVENT HANDLERS -->

    <!-- the drawer slides in when the mouse reaches the left edge of the screen and back out when the
         pointer leaves it (plus its own close button and Escape); inert while closed keeps the hidden
         subtree out of the tab order (§23) -->

    <xsl:template match="body" mode="ixsl:onmousemove">
        <xsl:variable name="x" select="ixsl:get(ixsl:event(), 'clientX')"/>

        <!-- check that the mouse is on the left edge -->
        <xsl:if test="$x = 0">
            <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'left-sidebar')][not(contains-token(@class, 'is-open'))]">
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', true())"/>
                <ixsl:remove-attribute name="inert"/>
            </xsl:for-each>
        </xsl:if>

        <!-- chain to the RDFa editor's sweep-selection tracker (lower import precedence) -->
        <xsl:next-match/>
    </xsl:template>

    <!-- the open drawer is owned by the pointer or the focus and closes when it holds neither — the
         event-level transcription of :is(:hover, :focus-within). Each of the two events that can end
         one ownership axis checks the other axis's current truth; nothing is tracked -->

    <!-- the pointer leaves the drawer: close unless it left the document (null relatedTarget — the
         window edge or a browser-native overlay such as the search input's suggestion popup) or focus
         is still inside (typing in the search input) -->
    <xsl:template match="div[contains-token(@class, 'ldh-sidebar')][contains-token(@class, 'is-open')]" mode="ixsl:onmouseout">
        <xsl:variable name="related-target" select="ixsl:get(ixsl:event(), 'relatedTarget')" as="element()?"/> <!-- the element mouse entered -->

        <xsl:if test="exists($related-target) and not($related-target/ancestor-or-self::div[. is current()]) and not(ixsl:get(ixsl:page(), 'activeElement')/ancestor-or-self::div[. is current()])">
            <xsl:apply-templates select="." mode="ldh:CloseDrawer"/>
        </xsl:if>
    </xsl:template>

    <!-- focus leaves the drawer: close unless it moved to an element still inside or the pointer
         still hovers the drawer -->
    <xsl:template match="div[contains-token(@class, 'ldh-sidebar')][contains-token(@class, 'is-open')]" mode="ixsl:onfocusout">
        <xsl:variable name="related-target" select="ixsl:get(ixsl:event(), 'relatedTarget')" as="element()?"/> <!-- the element receiving focus -->

        <xsl:if test="not($related-target/ancestor-or-self::div[. is current()]) and not(ixsl:call(., 'matches', [ ':hover' ]))">
            <xsl:apply-templates select="." mode="ldh:CloseDrawer"/>
        </xsl:if>
    </xsl:template>

    <xsl:template match="div[contains-token(@class, 'ldh-sidebar')]" mode="ldh:CloseDrawer">
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>
        <ixsl:set-attribute name="inert" select="''"/>
    </xsl:template>

    <xsl:template match="button[contains-token(@class, 'btn-close-sidebar')]" mode="ixsl:onclick">
        <xsl:apply-templates select="ancestor::div[contains-token(@class, 'ldh-sidebar')][1]" mode="ldh:CloseDrawer"/>
    </xsl:template>

    <!-- Escape dismisses the open dataspace drawer - unless a modal
         owns the key; ⌘K/Ctrl+K opens the search dialog from anywhere. Chains to the RDFa editor's body shortcuts
         (lower import precedence) -->
    <xsl:template match="body" mode="ixsl:onkeydown">
        <xsl:variable name="key" select="ixsl:get(ixsl:event(), 'key')" as="xs:string"/>

        <xsl:choose>
            <xsl:when test="$key = 'Escape' and empty(ixsl:page()//div[contains-token(@class, 'ac-backdrop')][contains-token(@class, 'modal')])">
                <xsl:apply-templates select="ixsl:page()//div[contains-token(@class, 'ldh-sidebar')][contains-token(@class, 'is-open')]" mode="ldh:CloseDrawer"/>
            </xsl:when>
            <xsl:when test="lower-case($key) = 'k' and (ixsl:get(ixsl:event(), 'metaKey') or ixsl:get(ixsl:event(), 'ctrlKey'))">
                <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])[current-date() lt xs:date('2000-01-01')]"/>
                <xsl:apply-templates select="(id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]//form[contains-token(@class, 'search-form')])[1]" mode="ixsl:onsubmit"/>
            </xsl:when>
        </xsl:choose>

        <xsl:next-match/>
    </xsl:template>

    <xsl:template match="div[contains-token(@class, 'document-tree')]//li/div/a[@href]" mode="ixsl:onclick" priority="1">
        <xsl:variable name="href" select="@href" as="xs:anyURI"/>

        <xsl:for-each select="ancestor::div[contains-token(@class, 'document-tree')]">
            <xsl:call-template name="ldh:DocTreeActivateHref">
                <xsl:with-param name="href" select="$href"/>
            </xsl:call-template>
        </xsl:for-each>

        <xsl:next-match/>
    </xsl:template>
    

    <!-- NAVIGATION DEGRADES

         Navigation is how a reader moves, not what they came to read, so a failure there is not reported: the component
         does what it still can and says nothing (ldh:RenderFailure; content reports inline, client/functions.xsl). -->

    <!-- A drawer section whose query failed cannot work at all - the tree cannot open, the class list has no classes -
         so the section goes. Removed rather than hidden: the sections' dividers stay right, and ldh:NavigationUpdate
         stops re-asking a query that was refused, since it finds no section to fill. A reload brings it back.

         Matched by the section as well as by the drawer: a host whose section an earlier failure already removed is
         out of the page with the section as its topmost ancestor, and matched by the drawer alone it fell through to
         the alert() of a host that left the page - two class list requests in flight, the second failing after the
         first had removed the section.

         A query the endpoint REFUSED says nothing about the section that asked it: every entry in the drawer is
         endpoint-backed, so the whole drawer goes. The two sections that load eagerly are the only ones that would
         otherwise learn this - Geo, Latest and search defer their query to the click, survive a degradation they never
         saw, and report in a modal, which is the one failure navigation is not supposed to be able to show. The class
         list reloads on every navigation, so the refusal arrives on the first one, while the drawer is still closed
         and inert: nothing flashes, and the edge-hover opener then finds nothing to open. -->
    <xsl:template match="*[ancestor::div[contains-token(@class, 'ldh-sidebar') or contains-token(@class, 'sb-section')]]" mode="ldh:RenderFailure" priority="1">
        <xsl:param name="explanation-key" as="xs:string"/>

        <xsl:variable name="host" select="if ($explanation-key = ('http-error-unauthorized', 'http-error-forbidden')) then ancestor::div[contains-token(@class, 'ldh-sidebar')][1] else ancestor::div[contains-token(@class, 'sb-section')][1]" as="element()?"/>
        <xsl:for-each select="$host">
            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>
    </xsl:template>

    <!-- The crumbs that loaded are the breadcrumb: an ancestor that could not be read ends it, and a reader who cannot read
         it could not navigate to it either -->
    <xsl:template match="*[contains-token(@class, 'ldh-bc')]" mode="ldh:RenderFailure" priority="1"/>

    <!-- backlinks load from the block links popover - the trigger is the tb-links onclick in block.xsl -->

    <!-- CALLBACKS -->
        
    <xsl:function name="ldh:breadcrumb-resource-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="uri" select="$context('uri')" as="xs:anyURI"/>
        <xsl:variable name="leaf" select="$context('leaf')" as="xs:boolean"/>

        <xsl:message>ldh:breadcrumb-resource-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="resource" select="key('resources', $uri)" as="element()?"/>
                        <xsl:variable name="parent-uri" select="$resource/sioc:has_container/@rdf:resource | $resource/sioc:has_parent/@rdf:resource" as="xs:anyURI?"/>
                        <xsl:if test="$parent-uri">
                            <xsl:variable name="request-uri" select="ldh:href($parent-uri)" as="xs:anyURI"/>
                            <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                            <xsl:variable name="context" as="map(*)" select="
                              map{
                                'request': $request,
                                'container': $container,
                                'uri': $parent-uri,
                                'leaf': false()
                              }"/>
                            <ixsl:promise select="ixsl:http-request($context('request')) =>
                                ixsl:then(ldh:rethread-response($context, ?)) =>
                                ixsl:then(ldh:handle-response#1) =>
                                ixsl:then(ldh:breadcrumb-resource-response#1)"
                                on-failure="ldh:promise-failure($container, 'breadcrumbs-not-loaded', ?)"/>
                        </xsl:if>

                        <!-- append to the breadcrumb list (the container is the pills list itself) -->
                        <xsl:for-each select="$container">
                            <xsl:variable name="content" select="*" as="element()*"/>
                            <!-- we want to prepend the parent resource to the beginning of the breadcrumb list -->
                            <xsl:result-document href="?." method="ixsl:replace-content">
                                <xsl:apply-templates select="$resource" mode="ldh:BreadcrumbItem">
                                    <xsl:with-param name="leaf" select="$leaf"/>
                                </xsl:apply-templates>

                                <xsl:copy-of select="$content"/>
                            </xsl:result-document>
                        </xsl:for-each>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:sequence select="ldh:render-failure($container, 'breadcrumbs-not-loaded', ldh:http-error-key(.), ldh:response-detail(.))"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
        
        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- Recursive descent function: expands path from current-li down to target-uri -->
    <xsl:function name="ldh:doctree-descend" as="map(*)" ixsl:updating="yes">
        <xsl:param name="current-li" as="element()"/> <!-- the <li> element we're currently at -->
        <xsl:param name="target-uri" as="xs:anyURI"/> <!-- the document URI we want to reach -->
        <xsl:param name="tree-container" as="element()"/> <!-- the document-tree element -->

        <xsl:variable name="current-href-full" select="xs:anyURI($current-li/div/a/@href)" as="xs:anyURI"/>
        <!-- Strip query parameters for comparison -->
        <xsl:variable name="current-href" select="ac:document-uri($current-href-full)" as="xs:anyURI"/>

        <xsl:choose>
            <!-- Case 1: We've reached the target - activate it -->
            <xsl:when test="$current-href = $target-uri">
                <xsl:for-each select="$tree-container">
                    <xsl:call-template name="ldh:DocTreeActivateHref">
                        <xsl:with-param name="href" select="$target-uri"/>
                    </xsl:call-template>
                </xsl:for-each>
                <xsl:sequence select="map{}"/>
            </xsl:when>

            <!-- Case 2: Target URI starts with current href - need to descend further -->
            <xsl:when test="starts-with(string($target-uri), string($current-href))">
                <xsl:variable name="expand-button" select="$current-li/div/button[contains-token(@class, 'btn-expand-tree')]" as="element()?"/>

                <xsl:choose>
                    <!-- Case 2a: Has expand button and not expanded yet - expand and load children.

                         Opened and fetched with the widget's own templates, so pre-expanding a level
                         ahead of the reader is the same act as clicking it: the loading row shows, the
                         cursor goes busy and resets, and a failure reaches ldh:promise-failure. This
                         used to hand-roll all three and got each one wrong - a bare <ul/> with no
                         loading row, no cursor, and no on-failure, so a failure mid-descent was silent.
                         The next step down rides ldh:TreeChildrenFetch's continuation. -->
                    <xsl:when test="$expand-button and not($current-li/ul)">
                        <xsl:call-template name="ldh:TreeNodeDisclose">
                            <xsl:with-param name="li" select="$current-li"/>
                        </xsl:call-template>

                        <xsl:call-template name="ldh:TreeChildrenPlaceholder">
                            <xsl:with-param name="li" select="$current-li"/>
                        </xsl:call-template>

                        <xsl:call-template name="ldh:TreeChildrenFetch">
                            <xsl:with-param name="container" select="$current-li/ul"/>
                            <xsl:with-param name="uri" select="$current-href"/>
                            <xsl:with-param name="query" select="ldh:doc-tree-children-query($current-href, $target-uri)"/>
                            <xsl:with-param name="then" select="ldh:doctree-descend-after-load(?, $current-li, $target-uri, $tree-container)"/>
                        </xsl:call-template>

                        <xsl:sequence select="map{}"/>
                    </xsl:when>

                    <!-- Case 2b: Already expanded - find next child to descend into -->
                    <xsl:when test="$current-li/ul/li[./div/a]">
                        <!-- Find which child's href (without query params) is a prefix of target-uri -->
                        <xsl:variable name="next-li" select="$current-li/ul/li[./div/a/@href][starts-with(string($target-uri), string(ac:document-uri(xs:anyURI(./div/a/@href))))][1]" as="element()?"/>

                        <xsl:choose>
                            <xsl:when test="$next-li">
                                <xsl:sequence select="ldh:doctree-descend($next-li, $target-uri, $tree-container)"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:for-each select="$tree-container">
                                    <xsl:call-template name="ldh:DocTreeActivateHref">
                                        <xsl:with-param name="href" select="$target-uri"/>
                                    </xsl:call-template>
                                </xsl:for-each>
                                <xsl:sequence select="map{}"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:when>

                    <!-- Case 2c: Has expand button but <ul> exists and is empty (loading in progress) -->
                    <xsl:otherwise>
                        <xsl:sequence select="map{}"/>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>

            <!-- Case 3: Target is not under this branch -->
            <xsl:otherwise>
                <xsl:sequence select="map{}"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Helper to continue descent after children are loaded -->
    <xsl:function name="ldh:doctree-descend-after-load" as="map(*)" ixsl:updating="yes">
        <xsl:param name="load-context" as="map(*)"/> <!-- context from loading -->
        <xsl:param name="current-li" as="element()"/>
        <xsl:param name="target-uri" as="xs:anyURI"/>
        <xsl:param name="tree-container" as="element()"/>

        <!-- Find which child's href (without query params) is a prefix of target-uri. A row carrying no
             anchor is not a child to descend into: the loading placeholder is exactly that, and it is
             still in the list whenever the children never landed - an anonymous reader's children query
             is refused by the endpoint - where ac:document-uri() of its absent @href ended the walk in a
             cardinality error that ldh:promise-failure alerted raw. ldh:tree-node-uri is empty-tolerant
             for the same reason, and says so; the descent never adopted it. -->
        <xsl:variable name="next-li" select="$current-li/ul/li[./div/a/@href][starts-with(string($target-uri), string(ac:document-uri(xs:anyURI(./div/a/@href))))][1]" as="element()?"/>

        <xsl:choose>
            <xsl:when test="$next-li">
                <xsl:sequence select="ldh:doctree-descend($next-li, $target-uri, $tree-container)"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:for-each select="$tree-container">
                    <xsl:call-template name="ldh:DocTreeActivateHref">
                        <xsl:with-param name="href" select="$target-uri"/>
                    </xsl:call-template>
                </xsl:for-each>
                <xsl:sequence select="$load-context"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    
    <xsl:function name="ldh:backlinks-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="backlinks-container" select="$context('backlinks-container')" as="element()"/>

        <xsl:message>ldh:backlinks-response</xsl:message>
        
        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/rdf+xml'">
                    <xsl:variable name="results" select="?body" as="document-node()"/>

                    <xsl:for-each select="$backlinks-container">
                        <xsl:variable name="doc-uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>
                        <xsl:result-document href="?." method="ixsl:append-content">
                            <div class="dgroup">
                                <xsl:apply-templates select="$results/rdf:RDF/rdf:Description[not(@rdf:about = $doc-uri)]" mode="ldh:LinkRow">
                                    <xsl:sort select="ac:label(.)" order="ascending" lang="{ac:langs()[1]}"/>
                                </xsl:apply-templates>
                            </div>
                        </xsl:result-document>
                    </xsl:for-each>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:variable name="response" select="." as="map(*)"/>

                    <xsl:for-each select="$backlinks-container">
                        <!-- the popover is a small host, so the bare alert -->
                        <xsl:result-document href="?." method="ixsl:append-content">
                            <xsl:sequence select="ldh:error-alert('backlinks-not-loaded', ldh:http-error-key($response), ())"/>
                        </xsl:result-document>
                    </xsl:for-each>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- load the classes: the largest, from the dataset's VoID description where the pane's store links one; any ten
         that have instances, listed at the endpoint ($ldh:class-types-string), where it links none, or where the
         description answers with no classes or not at all -->
    <xsl:template name="ldh:ClassListLoad">
        <xsl:param name="container" as="element()"/> <!-- the <ul> inside <div class="class-list"> -->
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="dataset" as="xs:anyURI?"/>

        <xsl:sequence select="ldh:busy-cursor()"/>
        <!-- cleared when the list renders; a failure removes the section instead -->
        <xsl:for-each select="$container">
            <ixsl:set-attribute name="aria-busy" select="'true'"/>
        </xsl:for-each>

        <xsl:variable name="context" as="map(*)" select="
          map{
            'request': if ($dataset) then ldh:class-list-request(ac:document-uri($dataset), $ldh:class-partitions-string) else ldh:class-list-request($endpoint, $ldh:class-types-string),
            'container': $container,
            'endpoint': $endpoint,
            'counted': empty($dataset)
          }"/>
        <ixsl:promise select="ixsl:http-request($context('request')) =>
            ixsl:then(ldh:rethread-response($context, ?)) =>
            ixsl:then(ldh:handle-response#1) =>
            ixsl:then(ldh:class-list-response#1) =>
            ixsl:finally(ldh:reset-cursor#0)"
            on-failure="ldh:promise-failure($container, 'classes-not-loaded', ?)"/>
    </xsl:template>

    <!-- the request for a class list query, sent to a SPARQL endpoint or to a VoID description that answers one -->
    <xsl:function name="ldh:class-list-request" as="map(*)">
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="select-string" as="xs:string"/>

        <xsl:variable name="select-json" as="item()">
            <xsl:sequence select="ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ])"/>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="select-xml" select="json-to-xml($select-json-string)" as="document-node()"/>
        <xsl:variable name="query-json-string" select="xml-to-json($select-xml)" as="xs:string"/>
        <xsl:variable name="query-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $query-json-string ])"/>
        <xsl:variable name="query-string" select="ixsl:call($ldh:sparql-generator, 'generate', [ $query-json ])" as="xs:string"/>
        <xsl:variable name="results-uri" select="ac:build-uri($endpoint, map{ 'query': $query-string })" as="xs:anyURI"/>
        <xsl:sequence select="map{ 'method': 'GET', 'href': ldh:href($results-uri, map{}), 'headers': map{ 'Accept': 'application/sparql-results+xml' } }"/>
    </xsl:function>

    <!-- lists the classes at the endpoint, after the VoID description had none to give: returns the chain, so the
         caller's ixsl:then adopts it and the busy cursor stays until the list has rendered. Updating, as the chain it builds
         renders the list: a chain built in a function that is not cannot write the page (XTDE1480) -->
    <xsl:function name="ldh:class-list-count" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:variable name="new-context" select="map:merge((map{ 'request': ldh:class-list-request($context('endpoint'), $ldh:class-types-string), 'counted': true() }, $context), map{ 'duplicates': 'use-first' })" as="map(*)"/>
        <xsl:sequence select="ixsl:http-request($new-context('request')) =>
            ixsl:then(ldh:rethread-response($new-context, ?)) =>
            ixsl:then(ldh:handle-response#1) =>
            ixsl:then(ldh:class-list-response#1)"/>
    </xsl:function>

    <!-- handle the response from loading classes - extract type URIs and query ns endpoint. Returns the DESCRIBE
         chain rather than firing it, so the caller's ixsl:then adopts it and the chain does not settle - and the
         busy cursor does not drop - until the second hop has rendered (idiom: ldh:fetch-and-load-edited-resource). -->
    <xsl:function name="ldh:class-list-response" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>

        <xsl:message>ldh:class-list-response</xsl:message>

        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/sparql-results+xml'">
                    <xsl:for-each select="?body">
                        <xsl:variable name="results" select="." as="document-node()"/>
                        <!-- extract type URIs from SPARQL results -->
                        <xsl:variable name="type-uris" select="$results/srx:sparql/srx:results/srx:result/srx:binding[@name = 'type']/srx:uri" as="xs:string*"/>

                        <xsl:choose>
                            <xsl:when test="exists($type-uris)">
                                <!-- build DESCRIBE query with VALUES clause -->
                                <xsl:variable name="query-string" select="'DESCRIBE ?type WHERE { VALUES ?type { ' || string-join(for $uri in $type-uris return '&lt;' || $uri || '&gt;', ' ') || ' } }'" as="xs:string"/>
                                <xsl:variable name="ns-uri" select="resolve-uri('ns', lds:base())" as="xs:anyURI"/>
                                <xsl:variable name="results-uri" select="ac:build-uri($ns-uri, map{ 'query': $query-string })" as="xs:anyURI"/>
                                <xsl:variable name="request-uri" select="ldh:href($results-uri, map{})" as="xs:anyURI"/>
                                <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                                <xsl:variable name="new-context" as="map(*)" select="
                                  map{
                                    'request': $request,
                                    'container': $container,
                                    'type-results': $results
                                  }"/>
                                <xsl:sequence select="ixsl:http-request($new-context('request')) =>
                                    ixsl:then(ldh:rethread-response($new-context, ?)) =>
                                    ixsl:then(ldh:handle-response#1) =>
                                    ixsl:then(ldh:class-list-describe-response#1)"/>
                            </xsl:when>
                            <!-- a description that counts no classes yet - a store not counted since it was loaded - is not
                                 one without any: the endpoint is asked -->
                            <xsl:when test="not($context('counted'))">
                                <xsl:sequence select="ldh:class-list-count($context)"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:message>No class types found</xsl:message>
                                <xsl:for-each select="$container">
                                    <ixsl:remove-attribute name="aria-busy"/>
                                </xsl:for-each>
                                <xsl:sequence select="ixsl:resolve($context)"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:for-each>
                </xsl:when>
                <!-- a VoID description that does not answer the query (one that is not LinkedDataHub's, or one the agent may not
                     read) leaves the classes to be listed at the endpoint, which fails the list on its own terms if it must -->
                <xsl:when test="not($context('counted'))">
                    <xsl:sequence select="ldh:class-list-count($context)"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:sequence select="ldh:render-failure($container, 'classes-not-loaded', ldh:http-error-key(.), ldh:response-detail(.))"/>
                    <xsl:sequence select="ixsl:resolve($context)"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <!-- handle the response from describing class types -->
    <xsl:function name="ldh:class-list-describe-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="container" select="$context('container')" as="element()"/>
        <xsl:variable name="type-results" select="$context('type-results')" as="document-node()"/>

        <xsl:message>ldh:class-list-describe-response</xsl:message>

        <xsl:for-each select="$response">
            <!-- the descriptions only label the classes, so a failed request still renders the list: every class is then
                 labelled the way an undescribed one already is -->
            <xsl:variable name="class-doc" select="if (?status = 200 and ?media-type = 'application/rdf+xml') then ?body else ()" as="document-node()?"/>

            <!-- append to the class tree list -->
            <xsl:for-each select="$container">
                <ixsl:remove-attribute name="aria-busy"/>

                <xsl:result-document href="?." method="ixsl:replace-content">
                    <!-- ranked by ?count when the query binds one (see $ldh:class-types-string), by label otherwise -->
                    <xsl:for-each select="$type-results//srx:result">
                        <xsl:sort select="xs:integer(srx:binding[@name = 'count']/srx:literal)" order="descending"/>
                        <xsl:sort select="let $uri := srx:binding[@name = 'type']/srx:uri return (($class-doc ! key('resources', $uri, .))[1] ! ac:label(.), string($uri))[1]" lang="{ac:langs()[1]}"/>
                        <xsl:variable name="class" select="if (exists($class-doc)) then key('resources', srx:binding[@name = 'type']/srx:uri, $class-doc) else ()" as="element()*"/>

                        <xsl:choose>
                            <xsl:when test="$class">
                                <xsl:apply-templates select="$class" mode="ldh:ClassListItem">
                                    <xsl:with-param name="count" select="xs:integer(srx:binding[@name = 'count']/srx:literal)"/>
                                </xsl:apply-templates>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:variable name="temp-class" as="element()">
                                    <rdf:Description rdf:about="{srx:binding[@name = 'type']/srx:uri}"/>
                                </xsl:variable>
                                <xsl:apply-templates select="$temp-class" mode="ldh:ClassListItem">
                                    <xsl:with-param name="count" select="xs:integer(srx:binding[@name = 'count']/srx:literal)"/>
                                </xsl:apply-templates>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:for-each>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:for-each>

        <xsl:sequence select="$context"/>
    </xsl:function>

    <!-- render a class as a list item: the same .tree-link row vocabulary as the document tree, since it is
         the same kind of statement; the dot marks the flat type axis where the tree has its disclosure column,
         and the instance count is a core Tag (§19) -->
    <xsl:template match="*[@rdf:about]" mode="ldh:ClassListItem">
        <xsl:param name="count" as="xs:integer?"/>

        <li>
            <button type="button" class="tree-link btn-class" data-class-uri="{@rdf:about}" title="{@rdf:about}">
                <span class="sb-class-dot" aria-hidden="true"></span>
                <span class="tree-label">
                    <xsl:apply-templates select="." mode="ac:label"/>
                </span>

                <xsl:if test="exists($count)">
                    <span class="ac-tag em-quiet co-neutral sz-xs">
                        <xsl:value-of select="$count"/>
                    </span>
                </xsl:if>
            </button>
        </li>
    </xsl:template>

    <!-- opens modal dialog to show instances of a class -->
    <xsl:template match="button[contains-token(@class, 'btn-class')]" mode="ixsl:onclick">
        <xsl:variable name="class-uri" select="xs:anyURI(ixsl:get(., 'dataset.classUri'))"/>
        <xsl:variable name="target" select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="pane-id" select="$target/ancestor::div[contains-token(@class, 'ldh-pane')]/@id" as="xs:string"/>
        <xsl:variable name="modal-id" select="'class-instances-modal-' || $pane-id" as="xs:string"/>
        <xsl:variable name="container-id" select="'class-instances-container-' || $pane-id" as="xs:string"/>

        <xsl:variable name="modal" as="element()">
            <div class="ac-backdrop pos-top modal modal-constructor modal-class-instances" id="{$modal-id}" data-container-id="{$container-id}">
                <xsl:apply-templates select="." mode="ldh:Modal">
                    <xsl:with-param name="size" select="'sz-xl'"/>
                    <xsl:with-param name="title" as="item()*">
                            <xsl:choose>
                                <xsl:when test="doc-available(ac:document-uri($class-uri))">
                                    <xsl:apply-templates select="key('resources', $class-uri, document(ac:document-uri($class-uri)))" mode="ac:label"/>
                                </xsl:when>
                                <xsl:otherwise>
                                    <xsl:value-of select="$class-uri"/>
                                </xsl:otherwise>
                            </xsl:choose>
                    </xsl:with-param>
                    <!-- the dialog hosts one view block, and the block body carries the inset the kit designed for it; a padded dialog body would double it and stack a second bottom inset under the pager -->
                    <xsl:with-param name="flush" select="true()"/>
                    <xsl:with-param name="body" as="item()*">

                    <div class="ldh-block-row">
                        <div class="row-main">
                            <div class="block ldh-block is-quiet is-loading" aria-busy="true">
                                <xsl:apply-templates select="." mode="ldh:BlockBar"/>

                                <div id="{$container-id}" class="block-row" typeof="&ldh;View">
                                    <div class="main ldh-block-body">
                                        <!-- View results will be rendered here -->
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>
                
                    </xsl:with-param>
                    <xsl:with-param name="foot" as="item()*">
                        <xsl:apply-templates select="." mode="ldh:FormFooter">
                    <xsl:with-param name="class" select="'ac-modal-foot'"/>
                    <xsl:with-param name="dismiss" select="'close'"/>
                    <xsl:with-param name="show-reset" select="false()"/>
                    <xsl:with-param name="show-save" select="false()"/>
                </xsl:apply-templates>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </xsl:variable>

        <xsl:call-template name="ldh:ShowModalForm">
            <xsl:with-param name="form" select="$modal"/>
            <xsl:with-param name="target" select="$target"/>
        </xsl:call-template>

        <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`'))">
            <ixsl:set-property name="{'`' || $container-id || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
        </xsl:if>

        <xsl:call-template name="ldh:ClassInstancesLoad">
            <xsl:with-param name="container" select="id($container-id, ixsl:page())"/>
            <xsl:with-param name="class-uri" select="$class-uri"/>
            <xsl:with-param name="endpoint" select="sd:endpoint()"/>
            <xsl:with-param name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')"/>
        </xsl:call-template>
    </xsl:template>

    <!-- load instances for a specific class -->
    <xsl:template name="ldh:ClassInstancesLoad">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="class-uri" as="xs:anyURI"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="page-size" select="20" as="xs:integer"/>
        <xsl:param name="cache" as="item()"/>
        <xsl:variable name="container-id" select="$container/@id" as="xs:string"/>
        
        <xsl:sequence select="ldh:busy-cursor()"/>

        <!-- determine which query to use based on whether instances are in named graphs -->
        <!-- TODO: we need to check if instances are in named graphs - for now use SelectInstancesInGraphs -->
        <xsl:variable name="query-uri" select="xs:anyURI('&ldh;SelectInstancesInGraphs')" as="xs:anyURI"/>
        <xsl:variable name="select-string" select="key('resources', $query-uri, document(ac:document-uri('&ldh;')))/sp:text" as="xs:string"/>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')" as="item()"/>

        <xsl:variable name="select-json" as="item()">
            <xsl:sequence select="ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ])"/>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="json-to-xml($select-json-string)" mode="ldh:append-values">
                    <xsl:with-param name="values-map" select="map { 'type': $class-uri }" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit">
                    <xsl:with-param name="limit" select="$page-size" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        
        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>
        <ixsl:set-property name="select-string" select="$select-string" object="$cache"/>
        <ixsl:set-property name="initial-var-name" select="'s'" object="$cache"/> <!-- has to match ldh:SelectInstancesInGraphs -->
        <ixsl:set-property name="endpoint" select="$endpoint" object="$cache"/>

        <!-- Initialize progress counters: 3 steps (metadata, render-view, result-count) -->
        <xsl:sequence select="ldh:update-progress-counter($cache, map{'container': $container}, 'init', 3)"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="xs:anyURI('&ac;ListMode')"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="'s'"/>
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

    <!-- close modals when a link inside them is clicked -->
    <xsl:template match="div[contains-token(@class, 'modal-class-instances') or contains-token(@class, 'modal-geo') or contains-token(@class, 'modal-latest') or contains-token(@class, 'modal-search')]//a[@href]" mode="ixsl:onclick" priority="1">
        <xsl:variable name="modal" select="ancestor::div[contains-token(@class, 'modal')][@id][1]" as="element()"/>

        <!-- remove the modal -->
        <xsl:for-each select="$modal">
            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>

        <xsl:next-match/>
    </xsl:template>

    <!-- opens modal dialog to show geo resources -->
    <xsl:template match="button[contains-token(@class, 'btn-geo')]" mode="ixsl:onclick">
        <xsl:variable name="target" select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="pane-id" select="$target/ancestor::div[contains-token(@class, 'ldh-pane')]/@id" as="xs:string"/>
        <xsl:variable name="modal-id" select="'geo-modal-' || $pane-id" as="xs:string"/>
        <xsl:variable name="container-id" select="'geo-container-' || $pane-id" as="xs:string"/>
        <xsl:variable name="select-string" select="$ldh:geo-resources-string" as="xs:string"/>

        <xsl:variable name="modal" as="element()">
            <div class="ac-backdrop pos-top modal modal-constructor modal-geo" id="{$modal-id}" data-container-id="{$container-id}">
                <xsl:apply-templates select="." mode="ldh:Modal">
                    <xsl:with-param name="size" select="'sz-xl'"/>
                    <xsl:with-param name="title" as="item()*">
                            <xsl:apply-templates select="key('resources', 'geo', ldh:translations())" mode="ac:label"/>
                    </xsl:with-param>
                    <xsl:with-param name="flush" select="true()"/>
                    <xsl:with-param name="body" as="item()*">

                    <div class="ldh-block-row">
                        <div class="row-main">
                            <div class="block ldh-block is-quiet is-loading" aria-busy="true">
                                <xsl:apply-templates select="." mode="ldh:BlockBar"/>

                                <div id="{$container-id}" class="block-row" typeof="&ldh;View">
                                    <div class="main ldh-block-body">
                                        <!-- View results will be rendered here -->
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>
                
                    </xsl:with-param>
                    <xsl:with-param name="foot" as="item()*">
                        <xsl:apply-templates select="." mode="ldh:FormFooter">
                    <xsl:with-param name="class" select="'ac-modal-foot'"/>
                    <xsl:with-param name="dismiss" select="'close'"/>
                    <xsl:with-param name="show-reset" select="false()"/>
                    <xsl:with-param name="show-save" select="false()"/>
                </xsl:apply-templates>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </xsl:variable>

        <xsl:call-template name="ldh:ShowModalForm">
            <xsl:with-param name="form" select="$modal"/>
            <xsl:with-param name="target" select="$target"/>
        </xsl:call-template>

        <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`'))">
            <ixsl:set-property name="{'`' || $container-id || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
        </xsl:if>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')" as="item()"/>
        <ixsl:set-property name="select-string" select="$select-string" object="$cache"/>
        <ixsl:set-property name="initial-var-name" select="'resource'" object="$cache"/> <!-- has to match $ldh:geo-resources-string -->
        <ixsl:set-property name="endpoint" select="sd:endpoint()" object="$cache"/>

        <xsl:call-template name="ldh:GeoResourcesLoad">
            <xsl:with-param name="container" select="id($container-id, ixsl:page())"/>
            <xsl:with-param name="endpoint" select="sd:endpoint()"/>
            <xsl:with-param name="select-string" select="$select-string"/>
            <xsl:with-param name="cache" select="$cache"/>
        </xsl:call-template>
    </xsl:template>

    <!-- Load geo resources -->
    <xsl:template name="ldh:GeoResourcesLoad">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="cache" as="item()"/>
        <xsl:param name="select-string" as="xs:string"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-json" as="item()">
            <xsl:sequence select="ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ])"/>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="json-to-xml($select-json-string)" mode="ldh:replace-variables">
                    <xsl:with-param name="var-names" select="('resource')" tunnel="yes"/> <!-- has to match the query projection -->
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:sequence select="ldh:update-progress-counter($cache, map{'container': $container}, 'init', 3)"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="xs:anyURI('&ac;MapMode')"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="'resource'"/>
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

    <!-- opens modal dialog to show latest resources -->
    <xsl:template match="button[contains-token(@class, 'btn-latest')]" mode="ixsl:onclick">
        <xsl:variable name="target" select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="pane-id" select="$target/ancestor::div[contains-token(@class, 'ldh-pane')]/@id" as="xs:string"/>
        <xsl:variable name="modal-id" select="'latest-modal-' || $pane-id" as="xs:string"/>
        <xsl:variable name="container-id" select="'latest-container-' || $pane-id" as="xs:string"/>
        <xsl:variable name="select-string" select="$ldh:latest-resources-string" as="xs:string"/>

        <xsl:variable name="modal" as="element()">
            <div class="ac-backdrop pos-top modal modal-constructor modal-latest" id="{$modal-id}" data-container-id="{$container-id}">
                <xsl:apply-templates select="." mode="ldh:Modal">
                    <xsl:with-param name="size" select="'sz-xl'"/>
                    <xsl:with-param name="title" as="item()*">
                            <xsl:apply-templates select="key('resources', 'latest', ldh:translations())" mode="ac:label"/>
                    </xsl:with-param>
                    <xsl:with-param name="flush" select="true()"/>
                    <xsl:with-param name="body" as="item()*">

                    <div class="ldh-block-row">
                        <div class="row-main">
                            <div class="block ldh-block is-quiet is-loading" aria-busy="true">
                                <xsl:apply-templates select="." mode="ldh:BlockBar"/>

                                <div id="{$container-id}" class="block-row" typeof="&ldh;View">
                                    <div class="main ldh-block-body">
                                        <!-- view results will be rendered here -->
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>
                
                    </xsl:with-param>
                    <xsl:with-param name="foot" as="item()*">
                        <xsl:apply-templates select="." mode="ldh:FormFooter">
                    <xsl:with-param name="class" select="'ac-modal-foot'"/>
                    <xsl:with-param name="dismiss" select="'close'"/>
                    <xsl:with-param name="show-reset" select="false()"/>
                    <xsl:with-param name="show-save" select="false()"/>
                </xsl:apply-templates>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </xsl:variable>

        <xsl:call-template name="ldh:ShowModalForm">
            <xsl:with-param name="form" select="$modal"/>
            <xsl:with-param name="target" select="$target"/>
        </xsl:call-template>

        <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`'))">
            <ixsl:set-property name="{'`' || $container-id || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
        </xsl:if>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')" as="item()"/>
        <ixsl:set-property name="select-string" select="$select-string" object="$cache"/>
        <ixsl:set-property name="initial-var-name" select="'dated'" object="$cache"/> <!-- has to match $ldh:latest-resources-string -->
        <ixsl:set-property name="endpoint" select="sd:endpoint()" object="$cache"/>

        <xsl:sequence select="ldh:update-progress-counter($cache, map{'container': id($container-id, ixsl:page())}, 'init', 3)"/>

        <xsl:call-template name="ldh:LatestResourcesLoad">
            <xsl:with-param name="container" select="id($container-id, ixsl:page())"/>
            <xsl:with-param name="endpoint" select="sd:endpoint()"/>
            <xsl:with-param name="select-string" select="$select-string"/>
            <xsl:with-param name="cache" select="$cache"/>
        </xsl:call-template>
    </xsl:template>

    <!-- load latest resources -->
    <xsl:template name="ldh:LatestResourcesLoad">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="select-string" as="xs:string"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="page-size" select="20" as="xs:integer"/>
        <xsl:param name="cache" as="item()"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-json" as="item()">
            <xsl:sequence select="ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ])"/>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="json-to-xml($select-json-string)" mode="ldh:replace-variables">
                    <xsl:with-param name="var-names" select="('dated')" tunnel="yes"/> <!-- has to match the query projection -->
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit">
                    <xsl:with-param name="limit" select="$page-size" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:sequence select="ldh:update-progress-counter($cache, map{'container': $container}, 'init', 3)"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="xs:anyURI('&ac;ListMode')"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="'dated'"/>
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

    <!-- sidebar search form: open the search dialog pre-populated with the typed value and run the
         search (the ⌘K handler applies this template too) -->
    <xsl:template match="form[contains-token(@class, 'search-form')]" mode="ixsl:onsubmit">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="text" select=".//input[@name = 'q']/ixsl:get(., 'value')" as="xs:string?"/>
        <xsl:variable name="target" select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="pane-id" select="$target/ancestor::div[contains-token(@class, 'ldh-pane')]/@id" as="xs:string"/>
        <xsl:variable name="modal-id" select="'search-modal-' || $pane-id" as="xs:string"/>
        <xsl:variable name="container-id" select="'search-results-container-' || $pane-id" as="xs:string"/>

        <xsl:variable name="modal" as="element()">
            <div class="ac-backdrop pos-top modal modal-constructor modal-search" id="{$modal-id}" data-container-id="{$container-id}">
                <xsl:apply-templates select="." mode="ldh:Modal">
                    <xsl:with-param name="size" select="'sz-xl'"/>
                    <xsl:with-param name="icon" as="item()*">
                        <span class="msi outline" aria-hidden="true">search</span>
                    </xsl:with-param>
                    <xsl:with-param name="title" as="item()*">
                            <xsl:apply-templates select="key('resources', 'search', ldh:translations())" mode="ac:label"/>
                    </xsl:with-param>
                    <xsl:with-param name="sub" as="item()*">
                            <xsl:apply-templates select="key('resources', 'search-subtitle', ldh:translations())" mode="ac:label"/>
                    </xsl:with-param>
                    <xsl:with-param name="flush" select="true()"/>
                    <xsl:with-param name="body" as="item()*">

                    <!-- the design's search field is a label; here it stays a form so Enter still reaches the submit handler -->
                    <form class="ldh-search-field search-form-modal" accept-charset="UTF-8">
                        <span class="msi outline" aria-hidden="true">search</span>
                        <input type="search" name="q" value="{$text}" placeholder="{ac:label(key('resources', 'search-placeholder', ldh:translations()))}"/>
                        <button type="button" class="ac-iconbtn sz-xs in-neutral ap-ghost btn-clear-query" aria-label="{ac:label(key('resources', 'clear-query', ldh:translations()))}"><span class="msi sm">close</span></button>
                    </form>

                    <!-- search results ARE a view: the shared view block renders them, with its own facets, view modes and pager -->
                    <div class="ldh-search-view">
                        <div class="ldh-block-row">
                            <div class="row-main">
                                <div class="block ldh-block is-quiet is-loading" aria-busy="true">
                                    <xsl:apply-templates select="." mode="ldh:BlockBar"/>

                                    <div id="{$container-id}" class="block-row" typeof="&ldh;View">
                                        <div class="main ldh-block-body">
                                            <!-- view results will be rendered here -->
                                        </div>
                                    </div>
                                </div>
                            </div>
                        </div>
                    </div>

                    <div class="mhint">
                        <span><kbd>↑↓</kbd><xsl:text> </xsl:text><xsl:apply-templates select="key('resources', 'hint-navigate', ldh:translations())" mode="ac:label"/></span>
                        <span><kbd>↵</kbd><xsl:text> </xsl:text><xsl:apply-templates select="key('resources', 'hint-open', ldh:translations())" mode="ac:label"/></span>
                        <span><kbd>esc</kbd><xsl:text> </xsl:text><xsl:apply-templates select="key('resources', 'hint-close', ldh:translations())" mode="ac:label"/></span>
                    </div>
                
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </xsl:variable>

        <xsl:call-template name="ldh:ShowModalForm">
            <xsl:with-param name="form" select="$modal"/>
            <xsl:with-param name="target" select="$target"/>
        </xsl:call-template>

        <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`'))">
            <ixsl:set-property name="{'`' || $container-id || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
        </xsl:if>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')" as="item()"/>
        <ixsl:set-property name="select-string" select="$ldh:select-labelled-string" object="$cache"/>
        <ixsl:set-property name="initial-var-name" select="'resource'" object="$cache"/>
        <ixsl:set-property name="endpoint" select="sd:endpoint()" object="$cache"/>

        <xsl:if test="string-length($text) gt 0">
            <xsl:call-template name="ldh:SearchLoad">
                <xsl:with-param name="container" select="id($container-id, ixsl:page())"/>
                <xsl:with-param name="text" select="$text"/>
                <xsl:with-param name="endpoint" select="sd:endpoint()"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:if>

        <xsl:for-each select="id($modal-id, ixsl:page())//input[@name = 'q']">
            <xsl:sequence select="ixsl:call(., 'focus', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>
    </xsl:template>

    <!-- in-modal search form: re-run search immediately on Enter (no debounce) -->
    <xsl:template match="form[contains-token(@class, 'search-form-modal')]" mode="ixsl:onsubmit">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="text" select=".//input[@name = 'q']/ixsl:get(., 'value')" as="xs:string?"/>
        <xsl:variable name="container-id" select="ancestor::div[contains-token(@class, 'modal')][@data-container-id][1]/@data-container-id" as="xs:string"/>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')" as="item()"/>

        <xsl:choose>
            <xsl:when test="string-length($text) gt 0">
                <xsl:call-template name="ldh:SearchLoad">
                    <xsl:with-param name="container" select="id($container-id, ixsl:page())"/>
                    <xsl:with-param name="text" select="$text"/>
                    <xsl:with-param name="endpoint" select="sd:endpoint()"/>
                    <xsl:with-param name="cache" select="$cache"/>
                </xsl:call-template>
            </xsl:when>
            <xsl:otherwise>
                <xsl:for-each select="id($container-id, ixsl:page())/div[contains-token(@class, 'main')]">
                    <xsl:result-document href="?." method="ixsl:replace-content"/>
                </xsl:for-each>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- in-modal search field: the clear button empties the query and the results it produced -->
    <xsl:template match="form[contains-token(@class, 'search-form-modal')]/button[contains-token(@class, 'btn-clear-query')]" mode="ixsl:onclick">
        <xsl:variable name="input" select="../input[@name = 'q']" as="element()"/>
        <xsl:variable name="container-id" select="ancestor::div[contains-token(@class, 'modal')][@data-container-id][1]/@data-container-id" as="xs:string"/>

        <ixsl:set-property name="value" select="''" object="$input"/>

        <xsl:for-each select="id($container-id, ixsl:page())/div[contains-token(@class, 'main')]">
            <xsl:result-document href="?." method="ixsl:replace-content"/>
        </xsl:for-each>

        <xsl:sequence select="ixsl:call($input, 'focus', [])[current-date() lt xs:date('2000-01-01')]"/>
    </xsl:template>

    <!-- in-modal search input: debounced live search (form-submit handles Enter) -->
    <xsl:template match="div[contains-token(@class, 'modal-search')]//input[@name = 'q']" mode="ixsl:onkeyup">
        <xsl:param name="delay" select="400" as="xs:integer"/>
        <xsl:variable name="key-code" select="ixsl:get(ixsl:event(), 'code')" as="xs:string"/>
        <xsl:variable name="text" select="ixsl:get(., 'value')" as="xs:string?"/>
        <xsl:variable name="container-id" select="ancestor::div[contains-token(@class, 'modal')][@data-container-id][1]/@data-container-id" as="xs:string"/>
        <xsl:variable name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $container-id || '`')" as="item()"/>

        <xsl:choose>
            <xsl:when test="$key-code = 'Enter'"/> <!-- handled by form-submit -->
            <xsl:when test="string-length($text) gt 0">
                <ixsl:schedule-action wait="$delay">
                    <xsl:call-template name="ldh:SearchLoadDeferred">
                        <xsl:with-param name="input" select="."/>
                        <xsl:with-param name="text" select="$text"/>
                        <xsl:with-param name="container-id" select="$container-id"/>
                        <xsl:with-param name="endpoint" select="sd:endpoint()"/>
                        <xsl:with-param name="cache" select="$cache"/>
                    </xsl:call-template>
                </ixsl:schedule-action>
            </xsl:when>
            <xsl:otherwise>
                <xsl:for-each select="id($container-id, ixsl:page())/div[contains-token(@class, 'main')]">
                    <xsl:result-document href="?." method="ixsl:replace-content"/>
                </xsl:for-each>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- deferred dispatch: only run the search if the input value still matches the captured text
         (drops stale debounce hits when the user keeps typing) -->
    <xsl:template name="ldh:SearchLoadDeferred">
        <xsl:param name="input" as="element()"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="text" as="xs:string"/>
        <xsl:param name="container-id" as="xs:string"/>
        <xsl:param name="cache" as="item()"/>

        <xsl:if test="ixsl:get($input, 'value') = $text">
            <xsl:call-template name="ldh:SearchLoad">
                <xsl:with-param name="container" select="id($container-id, ixsl:page())"/>
                <xsl:with-param name="text" select="$text"/>
                <xsl:with-param name="endpoint" select="$endpoint"/>
                <xsl:with-param name="cache" select="$cache"/>
            </xsl:call-template>
        </xsl:if>
    </xsl:template>

    <!-- run a labelled-resource search filtered by $text and render results into $container -->
    <xsl:template name="ldh:SearchLoad">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="text" as="xs:string"/>
        <xsl:param name="endpoint" as="xs:anyURI"/>
        <xsl:param name="page-size" select="20" as="xs:integer"/>
        <xsl:param name="cache" as="item()"/>
        <xsl:param name="select-string" select="$ldh:select-labelled-string" as="xs:string"/>
        <xsl:param name="label-var-name" select="'label'" as="xs:string"/>
        <xsl:param name="resource-var-name" select="'resource'" as="xs:string"/>

        <xsl:sequence select="ldh:busy-cursor()"/>

        <xsl:variable name="select-json" as="item()">
            <xsl:sequence select="ixsl:call($ldh:sparql-parser, 'parse', [ $select-string ])"/>
        </xsl:variable>
        <xsl:variable name="select-json-string" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ $select-json ])" as="xs:string"/>
        <xsl:variable name="select-xml" select="json-to-xml($select-json-string)" as="document-node()"/>
        <!-- where the pane's endpoint declares a text index (sd:propertyFeature text:query, off the document's Link headers),
             prepend ?resource text:query "word* AND word*" to the WHERE clause: a prefix lookup in the index, answered
             in a fraction of a second on a large dataspace. Otherwise append FILTER(regex(?label, $text, 'iq')), which
             runs over every label there is and needs them all before ORDER BY and LIMIT apply -->
        <xsl:variable name="lucene-query" select="if (xs:anyURI('http://jena.apache.org/text#query') = sd:property-features()) then ldh:lucene-prefix-query($text) else ()" as="xs:string?"/>
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:choose>
                    <xsl:when test="exists($lucene-query)">
                        <xsl:apply-templates select="$select-xml" mode="ldh:add-text-query">
                            <xsl:with-param name="var-name" select="$resource-var-name" tunnel="yes"/>
                            <xsl:with-param name="query" select="$lucene-query" tunnel="yes"/>
                        </xsl:apply-templates>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:apply-templates select="$select-xml" mode="ldh:add-regex-filter">
                            <xsl:with-param name="var-name" select="$label-var-name" tunnel="yes"/>
                            <xsl:with-param name="pattern" select="$text" tunnel="yes"/>
                            <xsl:with-param name="flags" select="'iq'" tunnel="yes"/>
                        </xsl:apply-templates>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:document>
        </xsl:variable>
        <!-- LIMIT $page-size -->
        <xsl:variable name="select-xml" as="document-node()">
            <xsl:document>
                <xsl:apply-templates select="$select-xml" mode="ldh:replace-limit">
                    <xsl:with-param name="limit" select="$page-size" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:document>
        </xsl:variable>

        <ixsl:set-property name="select-xml" select="$select-xml" object="$cache"/>

        <xsl:sequence select="ldh:update-progress-counter($cache, map{'container': $container}, 'init', 3)"/>

        <!-- preserve user's chosen view mode across re-runs of the same search container; default to ListMode on first render (no view-mode-list yet) -->
        <xsl:variable name="active-class" select="tokenize($container//*[contains-token(@class, 'view-mode-list')]/*[contains-token(@class, 'mi')][contains-token(@class, 'is-active')]/@class, ' ')[. = map:keys($ldh:class-modes)]" as="xs:string?"/>
        <xsl:variable name="active-mode" select="if (exists($active-class)) then map:get($ldh:class-modes, $active-class) else xs:anyURI('&ac;ListMode')" as="xs:anyURI"/>

        <xsl:variable name="view-context" as="map(*)">
            <xsl:call-template name="ldh:RenderView">
                <xsl:with-param name="container" select="$container"/>
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="select-string" select="$select-string"/>
                <xsl:with-param name="select-xml" select="$select-xml"/>
                <xsl:with-param name="initial-var-name" select="'resource'"/>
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

</xsl:stylesheet>
