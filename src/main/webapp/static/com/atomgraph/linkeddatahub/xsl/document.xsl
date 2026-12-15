<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY lacl   "https://w3id.org/atomgraph/linkeddatahub/admin/acl#">
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY a      "https://w3id.org/atomgraph/core#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY rdfs   "http://www.w3.org/2000/01/rdf-schema#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY owl    "http://www.w3.org/2002/07/owl#">
    <!ENTITY geo    "http://www.w3.org/2003/01/geo/wgs84_pos#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY http   "http://www.w3.org/2011/http#">
    <!ENTITY sc     "http://www.w3.org/2011/http-statusCodes#">
    <!ENTITY acl    "http://www.w3.org/ns/auth/acl#">
    <!ENTITY cert   "http://www.w3.org/ns/auth/cert#">
    <!ENTITY sh     "http://www.w3.org/ns/shacl#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY dh     "https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#">
    <!ENTITY dct    "http://purl.org/dc/terms/">
    <!ENTITY foaf   "http://xmlns.com/foaf/0.1/">
    <!ENTITY sioc   "http://rdfs.org/sioc/ns#">
    <!ENTITY sp     "http://spinrdf.org/sp#">
    <!ENTITY spin   "http://spinrdf.org/spin#">
    <!ENTITY void   "http://rdfs.org/ns/void#">
    <!ENTITY nfo    "http://www.semanticdesktop.org/ontologies/2007/03/22/nfo#">
    <!ENTITY schema "https://schema.org/">
]>
<xsl:stylesheet version="3.0"
xmlns="http://www.w3.org/1999/xhtml"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:xhtml="http://www.w3.org/1999/xhtml"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:lds="&lds;"
xmlns:lacl="&lacl;"
xmlns:ldh="&ldh;"
xmlns:ac="&ac;"
xmlns:a="&a;"
xmlns:rdf="&rdf;"
xmlns:rdfs="&rdfs;"
xmlns:owl="&owl;"
xmlns:http="&http;"
xmlns:acl="&acl;"
xmlns:sd="&sd;"
xmlns:sh="&sh;"
xmlns:dh="&dh;"
xmlns:dct="&dct;"
xmlns:foaf="&foaf;"
xmlns:sioc="&sioc;"
xmlns:sp="&sp;"
xmlns:spin="&spin;"
xmlns:geo="&geo;"
xmlns:srx="&srx;"
xmlns:void="&void;"
xmlns:schema="&schema;"
exclude-result-prefixes="#all"
>
    
    <xsl:mode name="ldh:Shape" on-no-match="deep-skip"/>

    <!-- ldh:ContentColumn, the navigation slot beside the content body that packages fill, is declared in
         hooks.xsl with the other open modes -->


    <!-- schema.org BREADCRUMBS -->
    
    <xsl:template match="rdf:RDF" mode="schema:BreadcrumbList">
        <xsl:variable name="resource" select="key('resources', ac:absolute-path(ldh:base-uri(.)))" as="element()?"/>

        <xsl:if test="$resource">
            <xsl:variable name="doc-with-ancestors" select="ldh:doc-with-ancestors($resource)" as="element()*"/>

            <rdf:RDF>
                <rdf:Description rdf:nodeID="breadcrumb-list">
                    <rdf:type rdf:resource="&schema;BreadcrumbList"/>

                    <!-- position index has to start from Root=1, so we need to reverse the ancestor sequence -->
                    <xsl:for-each select="reverse($doc-with-ancestors)">
                        <schema:itemListElement rdf:nodeID="item{position()}"/> <!-- rdf:nodeID aligned with schema:ListItem output -->
                    </xsl:for-each>
                </rdf:Description>

                <!-- position index has to start from Root=1, so we need to reverse the ancestor sequence -->
                <xsl:apply-templates select="reverse($doc-with-ancestors)" mode="schema:ListItem"/>
            </rdf:RDF>
        </xsl:if>
    </xsl:template>

    <xsl:template match="srx:sparql" mode="schema:BreadcrumbList"/>

    <!-- walks up the ancestor document chain and collects them -->
    <xsl:function name="ldh:doc-with-ancestors" as="element()*">
        <xsl:param name="resource" as="element()"/>
        <xsl:variable name="parent-uri" select="$resource/sioc:has_container/@rdf:resource | $resource/sioc:has_parent/@rdf:resource" as="xs:anyURI?"/>
        
        <xsl:sequence select="$resource"/>

        <xsl:if test="$parent-uri">
            <xsl:if test="doc-available(ac:document-uri($parent-uri))">
                <xsl:variable name="parent-doc" select="document(ac:document-uri($parent-uri))" as="document-node()"/>
                <xsl:variable name="parent" select="key('resources', $parent-uri, $parent-doc)" as="element()?"/>

                <xsl:if test="$parent">
                    <xsl:sequence select="ldh:doc-with-ancestors($parent)"/>
                </xsl:if>
            </xsl:if>
        </xsl:if>
    </xsl:function>

    <!-- BODY -->
    
    <!-- always show errors (except ConstraintViolations) in block mode -->
    <xsl:template match="rdf:RDF[not(key('resources', ac:absolute-path(ldh:base-uri(.))))][key('resources-by-type', '&http;Response')][not(key('resources-by-type', '&spin;ConstraintViolation'))] | rdf:RDF[not(key('resources', ac:absolute-path(ldh:base-uri(.))))][key('resources-by-type', '&http;Response')][not(key('resources-by-type', '&sh;ValidationResult'))]" mode="ac:AppShell" priority="1">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'row-main'" as="xs:string?"/>
        
        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
        
            <xsl:apply-templates/>
        </div>
    </xsl:template>
    
    <!-- ACTION BAR -->
    
    <xsl:template match="rdf:RDF" mode="ac:ActionBarLeft">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ab-left'" as="xs:string?"/>
        
        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <xsl:if test="acl:mode() = '&acl;Write' and not(key('resources-by-type', '&http;Response'))">
                <!-- child documents can be created only if the current document is the Root or a container -->
                <xsl:if test="key('resources', ac:absolute-path(ldh:base-uri(.)))/rdf:type/@rdf:resource = ('&def;Root', '&dh;Container')">
                    <xsl:variable name="document-classes" select="key('resources', ('&dh;Container', '&dh;Item'), document(ac:document-uri('&def;')))" as="element()*"/>
                    <xsl:apply-templates select="." mode="ac:Create">
                        <xsl:with-param name="class" select="'ldh-add-wrap ac-menu-anchor'"/>
                        <xsl:with-param name="classes" select="$document-classes"/>
                        <xsl:with-param name="create-graph" select="true()"/>
                        <xsl:with-param name="show-instance" select="false()"/>
                    </xsl:apply-templates>
                </xsl:if>
            </xsl:if>
        </div>
    </xsl:template>

    <!-- rendered inside the Actions drop-down menu: acl:Append authorizes POSTing into a collection, so the add-data items only apply to the Root document and containers -->
    <xsl:template match="rdf:RDF[acl:mode() = '&acl;Append'][key('resources', ac:absolute-path(ldh:base-uri(.)))/rdf:type/@rdf:resource = ('&def;Root', '&dh;Container')]" mode="ldh:AddData" priority="1">
        <xsl:param name="menu-items" as="element()*">
            <button type="button" class="it btn-generate-containers" title="{ac:label(key('resources', 'generate-containers-title', ldh:translations()))}">
                <span class="msi sm" aria-hidden="true">library_add</span>
                <span class="it-txt">
                    <xsl:apply-templates select="key('resources', 'generate-containers', ldh:translations())" mode="ac:label"/>
                </span>
            </button>
        </xsl:param>

        <xsl:sequence select="$menu-items"/>

        <span class="ldh-of-div" aria-hidden="true"></span>
    </xsl:template>

    <!-- Admin app override: replace the default "Generate containers" with "Import ontology".
         Admin apps are identified by their lds:AdminDataspace type in the dataspace context. -->
    <xsl:template match="rdf:RDF[acl:mode() = '&acl;Append'][key('resources', ac:absolute-path(ldh:base-uri(.)))/rdf:type/@rdf:resource = ('&def;Root', '&dh;Container')][lds:dataspace-description()/rdf:type/@rdf:resource = '&lds;AdminDataspace']" mode="ldh:AddData" priority="2">
        <xsl:next-match>
            <xsl:with-param name="menu-items" as="element()*">
                <button type="button" class="it btn-add-ontology" title="{ac:label(key('resources', 'import-ontology-title', ldh:translations()))}">
                    <span class="msi sm" aria-hidden="true">library_add</span>
                    <span class="it-txt">
                        <xsl:apply-templates select="key('resources', 'import-ontology', ldh:translations())" mode="ac:label"/>
                    </span>
                </button>
            </xsl:with-param>
        </xsl:next-match>
    </xsl:template>

    <xsl:template match="*" mode="ldh:AddData"/>

    <xsl:template match="*[rdf:type/@rdf:resource = '&owl;Ontology'][$foaf:Agent//@rdf:about]" mode="ac:BlockActions">
        <form action="{resolve-uri('clear', lds:base())}" method="post">
            <input type="hidden" name="uri" value="{@rdf:about}"/>

            <button class="ac-btn in-primary ap-solid sz-md" type="submit">
                <xsl:value-of>
                    <xsl:apply-templates select="key('resources', 'clear', ldh:translations())" mode="ac:label"/>
                </xsl:value-of>
            </button>
        </form>

        <xsl:next-match/>
    </xsl:template>

    <xsl:template match="rdf:RDF | srx:sparql" mode="ac:ActionBarMain">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ab-mid'" as="xs:string?"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
            
            <xsl:apply-templates select="." mode="ldh:Breadcrumb">
                <xsl:with-param name="uri" select="ac:absolute-path(ldh:base-uri(.))"/>
            </xsl:apply-templates>

            <xsl:variable name="document" select="key('resources', ac:absolute-path(ldh:base-uri(.)))" as="element()?"/>
            <xsl:if test="$document/(dct:created, dct:modified)[exists(ldh:date-time(string(.)))]">
                <div id="doc-controls" class="ldh-ab-ts">
                    <span class="msi sm" aria-hidden="true">schedule</span>
                    <xsl:choose>
                        <!-- versioned document: the timestamp links to its version history (Memento TimeMap) -->
                        <xsl:when test="exists(ldh:timemap())">
                            <a href="{ldh:timemap()}" class="document-history" aria-haspopup="dialog" title="{ac:label(key('resources', 'history', ldh:translations()))}">
                                <xsl:apply-templates select="$document" mode="ldh:Timestamp"/>
                            </a>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:apply-templates select="$document" mode="ldh:Timestamp"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </div>
            </xsl:if>
        </div>
    </xsl:template>
    
    <xsl:template match="rdf:RDF | srx:sparql" mode="ac:ActionBarRight">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ldh-actions'" as="xs:string?"/>
        <xsl:param name="active-mode" as="xs:anyURI"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <!-- the design's cluster order: the mode switcher leads, the divider separates it from the
                 action controls (ldh-actions-div is the kit's rule) -->
            <xsl:apply-templates select="." mode="ac:ModeSwitcher">
                <xsl:with-param name="active-mode" select="$active-mode"/>
                <xsl:with-param name="ajax-rendering" select="$ldh:ajaxRendering"/>
            </xsl:apply-templates>

            <span class="ldh-actions-div" aria-hidden="true"></span>

            <xsl:apply-templates select="." mode="ac:HeaderActions"/>

            <xsl:apply-templates select="." mode="ac:MediaTypeList"/>
        </div>
    </xsl:template>
    
    <xsl:template match="rdf:RDF" mode="ldh:Breadcrumb">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ldh-bc ldh-bc-pills'" as="xs:string?"/>
        <xsl:param name="uri" as="xs:string?"/>

        <!-- the pills list is the container itself, sitting directly in .ab-mid (the design's shape;
             an intermediate wrapper defaulted to min-width:auto and refused to shrink, pushing the
             timestamp and actions instead of truncating crumbs). CSR populate replaces its content -->
        <div role="navigation" aria-label="{ac:label(key('resources', 'breadcrumb', ldh:translations()))}">
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <xsl:if test="not($ldh:ajaxRendering)">
                <!-- render breadcrumbs server-side -->
                <xsl:apply-templates select="key('resources', $uri)" mode="ldh:BreadcrumbItem"/>
            </xsl:if>
        </div>
    </xsl:template>

    <xsl:template match="srx:sparql" mode="ldh:Breadcrumb"/>
    
    <!-- HEADER ACTIONS -->

    <xsl:template match="srx:sparql" mode="ac:HeaderActions" priority="1">
        <xsl:next-match>
            <xsl:with-param name="save-as-disabled" select="true()"/>
        </xsl:next-match>
    </xsl:template>

    <xsl:template match="rdf:RDF[key('resources-by-type', '&http;Response')]" mode="ac:HeaderActions" priority="1"/>

    <xsl:template match="rdf:RDF" mode="ac:HeaderActions">
        <xsl:param name="base-uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>
        <xsl:param name="delete-disabled" select="not(acl:mode() = '&acl;Write')" as="xs:boolean"/>
        <xsl:param name="save-as-disabled" select="false()" as="xs:boolean"/>
        <xsl:param name="edit-disabled" select="not(acl:mode() = '&acl;Write')" as="xs:boolean"/>

        <xsl:if test="$foaf:Agent//@rdf:about">
            <div class="ldh-of-wrap ac-menu-anchor">
                <button type="button" class="ac-btn in-neutral ap-outline sz-md drop-toggle" aria-haspopup="menu" aria-expanded="false">
                    <span class="msi sm" aria-hidden="true">bolt</span>
                    <span>
                        <xsl:apply-templates select="key('resources', 'actions', ldh:translations())" mode="ac:label"/>
                    </span>
                    <span class="msi caret" aria-hidden="true">expand_more</span>
                </button>

                <div class="ldh-of-menu">
                    <xsl:if test="$ldh:ajaxRendering">
                        <button type="button" class="it btn-edit{if ($edit-disabled) then ' disabled' else ()}">
                            <span class="msi sm" aria-hidden="true">edit</span>
                            <span class="it-txt">
                                <xsl:apply-templates select="key('resources', '&ac;EditMode', document(ac:document-uri('&ac;')))" mode="ac:label"/>
                            </span>
                        </button>

                        <button type="button" class="it btn-acl btn-access-form">
                            <span class="msi sm" aria-hidden="true">lock_person</span>
                            <span class="it-txt">
                                <xsl:apply-templates select="key('resources', '&acl;Access', document(ac:document-uri('&acl;')))" mode="ac:label"/>
                            </span>
                        </button>

                        <button type="button" class="it btn-save-as{if ($save-as-disabled) then ' disabled' else ()}">
                            <span class="msi sm" aria-hidden="true">save_as</span>
                            <span class="it-txt">
                                <xsl:apply-templates select="key('resources', 'save-as', ldh:translations())" mode="ac:label"/>
                            </span>
                        </button>

                        <span class="ldh-of-div" aria-hidden="true"></span>

                        <xsl:apply-templates select="." mode="ldh:AddData"/>
                    </xsl:if>

                    <button type="button" class="it is-danger btn-delete{if ($delete-disabled) then ' disabled' else ()}">
                        <span class="msi sm" aria-hidden="true">delete</span>
                        <span class="it-txt">
                            <xsl:apply-templates select="key('resources', '&ac;Delete', document(ac:document-uri('&ac;')))" mode="ac:label"/>
                        </span>
                    </button>
                </div>
            </div>
        </xsl:if>
    </xsl:template>
    
    <!-- EXPORT LIST -->

    <xsl:template match="rdf:RDF[key('resources-by-type', '&http;Response')]" mode="ac:MediaTypeList" priority="1"/>

    <xsl:template match="rdf:RDF | srx:sparql" mode="ac:MediaTypeList">
        <xsl:param name="uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>

        <div class="ldh-of-wrap ac-menu-anchor">
            <button type="button" class="ac-btn in-neutral ap-outline sz-md drop-toggle" aria-haspopup="menu" aria-expanded="false">
                <xsl:attribute name="title">
                    <xsl:apply-templates select="key('resources', 'nav-bar-action-export-rdf-title', ldh:translations())" mode="ac:label"/>
                </xsl:attribute>

                <span class="msi sm" aria-hidden="true">download</span>
            </button>

            <div class="ldh-of-menu">
                <!-- RDF export links, one per serialization (target=_blank exempts them from CSR link interception) -->
                <xsl:variable name="translations" select="ldh:translations()" as="document-node()"/>
                <xsl:variable name="request-uri" select="ac:absolute-path(ldh:request-uri())" as="xs:anyURI"/>
                <xsl:variable name="proxied" select="exists(ac:uri())" as="xs:boolean"/>
                <xsl:for-each select="map{ 'accept': 'application/rdf+xml', 'label': 'rdf-xml' }, map{ 'accept': 'text/turtle', 'label': 'turtle' }, map{ 'accept': 'application/ld+json', 'label': 'json-ld' }">
                    <a class="it" href="{ac:build-uri($request-uri, let $params := map{ 'accept': .('accept') } return if ($proxied) then map:merge(($params, map{ 'uri': string($uri) })) else $params)}" title="{.('accept')}" target="_blank">
                        <span class="msi sm" aria-hidden="true">download</span>
                        <span class="it-txt"><xsl:value-of select="ac:label(key('resources', .('label'), $translations))"/></span>
                    </a>
                </xsl:for-each>
            </div>
        </div>
    </xsl:template>

    <!-- MODE SWITCHER -->

    <xsl:template match="rdf:RDF[key('resources-by-type', '&http;Response')][not(key('resources-by-type', '&spin;ConstraintViolation'))] | rdf:RDF[key('resources-by-type', '&http;Response')][not(key('resources-by-type', '&sh;ValidationResult'))]" mode="ac:ModeSwitcher" priority="1"/>

    <xsl:template match="rdf:RDF" mode="ac:ModeSwitcher">
        <xsl:param name="active-mode" as="xs:anyURI"/>
        <xsl:param name="ajax-rendering" select="true()" as="xs:boolean"/>
        <xsl:param name="absolute-path" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>
        <xsl:param name="base-uri" select="ldh:base-uri(.)" as="xs:anyURI"/>
        <xsl:param name="id" select="()" as="xs:string?"/>

        <div class="ldh-mode ac-menu-anchor">
            <button type="button" class="label-row layout-modes drop-toggle" title="{ac:label(key('resources', '&ac;Mode', document(ac:document-uri('&ac;'))))}" aria-haspopup="menu" aria-expanded="false">
                <xsl:if test="$id">
                    <xsl:attribute name="id" select="$id"/>
                </xsl:if>

                <span class="msi" aria-hidden="true">
                    <xsl:value-of select="map:get($ldh:mode-icons, string($active-mode))"/>
                </span>
                <span class="label">
                    <xsl:choose>
                        <xsl:when test="$active-mode = '&ldh;ContentMode'">
                            <xsl:apply-templates select="key('resources', 'content', ldh:translations())" mode="ac:label"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:apply-templates select="key('resources', $active-mode, document(ac:document-uri('&ac;')))" mode="ac:label"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </span>
                <span class="msi sm caret" aria-hidden="true">expand_more</span>
            </button>

            <div class="modes-pop" role="menu">
                <xsl:for-each select="('&ldh;ContentMode', '&ac;ReadMode', '&ac;MapMode', if ($ajax-rendering) then ('&ac;ChartMode', '&ac;GraphMode') else ())">
                    <xsl:variable name="mode-uri" select="." as="xs:string"/>
                    <xsl:for-each select="key('resources', $mode-uri, document(ac:document-uri(xs:anyURI($mode-uri))))">
                        <xsl:apply-templates select="." mode="ac:ModeSwitcherItem">
                            <xsl:with-param name="active" select="@rdf:about = $active-mode"/>
                            <xsl:with-param name="absolute-path" select="$absolute-path" tunnel="yes"/>
                            <xsl:with-param name="base-uri" select="$base-uri"/>
                        </xsl:apply-templates>
                    </xsl:for-each>
                </xsl:for-each>
            </div>
        </div>
    </xsl:template>       

    <!-- TAB BODY -->
    
    <xsl:template match="rdf:RDF | srx:sparql" mode="ldh:TabPanel">
        <xsl:param name="id" select="'ldh-pane-' || ac:uuid()" as="xs:string?"/>
        <xsl:param name="class" select="'ldh-pane is-active'" as="xs:string?"/>
        <xsl:param name="mode" as="xs:anyURI"/>
        <xsl:param name="base" as="xs:anyURI?"/>
        <xsl:param name="endpoint" as="xs:anyURI?"/>
        <!-- the property functions the endpoint supports, as the document's response declared them; the server
             render passes none and the client stamps them from the headers it reads -->
        <xsl:param name="property-features" as="xs:anyURI*"/>
        <!-- the dataset the endpoint serves, as the document's response linked it (rel=void:inDataset); the server render
             passes none and the client stamps it from the headers it reads, as it does the property functions -->
        <xsl:param name="void-dataset" as="xs:anyURI?"/>
        <xsl:param name="application" as="xs:anyURI?"/>
        <xsl:param name="acl-modes" as="xs:anyURI*"/>
        <xsl:param name="about" as="xs:anyURI"/>
        <xsl:param name="object-metadata" as="document-node()?" tunnel="yes"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
            <xsl:if test="$base">
                <xsl:attribute name="data-base" select="$base"/>
            </xsl:if>
            <!-- the document layout the pane was rendered in, not the layout of any view inside it: the
                 client reads it from here rather than resolving it again, the way it reads the base and
                 the endpoint -->
            <xsl:attribute name="data-mode" select="$mode"/>
            <xsl:if test="$endpoint">
                <xsl:attribute name="data-endpoint" select="$endpoint"/>
            </xsl:if>
            <xsl:if test="exists($property-features)">
                <xsl:attribute name="data-property-features" select="string-join($property-features, ' ')"/>
            </xsl:if>
            <xsl:if test="$void-dataset">
                <xsl:attribute name="data-void-dataset" select="$void-dataset"/>
            </xsl:if>
            <xsl:if test="$application">
                <xsl:attribute name="data-application" select="$application"/>
            </xsl:if>
            <xsl:if test="exists($acl-modes)">
                <xsl:attribute name="data-acl-modes" select="string-join($acl-modes, ' ')"/>
            </xsl:if>

            <xsl:apply-templates select="." mode="ldh:DocumentBody">
                <xsl:with-param name="mode" select="$mode"/>
                <xsl:with-param name="about" select="$about"/>
            </xsl:apply-templates>
        </div>
    </xsl:template>
    
    <!-- DOCUMENT BODY -->
    
     <xsl:template match="rdf:RDF | srx:sparql" mode="ldh:DocumentBody">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'document-body'" as="xs:string?"/>
        <xsl:param name="mode" as="xs:anyURI"/>
        <xsl:param name="about" as="xs:anyURI"/>
        <xsl:param name="object-metadata" as="document-node()?" tunnel="yes"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
            <xsl:attribute name="about" select="$about"/>

            <xsl:apply-templates select="." mode="ac:ActionBar">
                <xsl:with-param name="active-mode" select="$mode"/>
            </xsl:apply-templates>

            <!-- notice shown when a historical version is displayed (?version= query parameter) -->
            <xsl:if test="map:contains(ldh:query-params(), 'version')">
                <xsl:apply-templates select="." mode="ac:InlineAlert">
                    <xsl:with-param name="variant" select="'va-informative'"/>
                    <xsl:with-param name="text" as="item()*">
                            <xsl:value-of>
                                <xsl:apply-templates select="key('resources', 'historical-version-notice', ldh:translations())" mode="ac:label"/>
                            </xsl:value-of>
                            <xsl:if test="exists(ldh:memento-datetime())">
                                <xsl:text> (</xsl:text>
                                <strong>
                                    <xsl:value-of select="ldh:memento-datetime()"/>
                                </strong>
                                <xsl:text>)</xsl:text>
                            </xsl:if>
                            <xsl:text>. </xsl:text>
                            <a href="{ac:absolute-path(ldh:base-uri(.))}">
                                <xsl:value-of>
                                    <xsl:apply-templates select="key('resources', 'view-current-version', ldh:translations())" mode="ac:label"/>
                                </xsl:value-of>
                            </a>
                    </xsl:with-param>
                </xsl:apply-templates>
            </xsl:if>

            <!-- legend shown when a version diff is displayed (?diff= query parameter): removed content comes from the compared version, added content from the viewed one, changed content exists in both -->
            <xsl:if test="map:contains(ldh:query-params(), 'diff')">
                <xsl:apply-templates select="." mode="ac:InlineAlert">
                    <xsl:with-param name="variant" select="'va-informative'"/>
                    <xsl:with-param name="text" as="item()*">
                            <xsl:value-of>
                                <xsl:apply-templates select="key('resources', 'comparing-versions', ldh:translations())" mode="ac:label"/>
                            </xsl:value-of>
                            <xsl:text>: </xsl:text>
                            <span class="ldh-diff-tint va-negative">
                                <xsl:value-of>
                                    <xsl:apply-templates select="key('resources', 'removed', ldh:translations())" mode="ac:label"/>
                                </xsl:value-of>
                            </span>
                            <xsl:text> / </xsl:text>
                            <span class="ldh-diff-tint va-success">
                                <xsl:value-of>
                                    <xsl:apply-templates select="key('resources', 'added', ldh:translations())" mode="ac:label"/>
                                </xsl:value-of>
                            </span>
                            <xsl:text> / </xsl:text>
                            <!-- the legend's .ldh-diff-tint variants resolve to the same tokens as the diff decorations (ldh.css) -->
                            <span class="ldh-diff-tint va-warning">
                                <xsl:value-of>
                                    <xsl:apply-templates select="key('resources', 'changed', ldh:translations())" mode="ac:label"/>
                                </xsl:value-of>
                            </span>
                    </xsl:with-param>
                </xsl:apply-templates>
            </xsl:if>

            <!-- host for the RDFa editor toolbar (appended by rdfae:init-editing); empty until an editable region initializes -->
            <div class="editor-bar">
                <div class="content-body"></div>
            </div>

            <xsl:apply-templates select="." mode="ldh:ContentBody">
                <xsl:with-param name="mode" select="$mode"/>
            </xsl:apply-templates>

            <xsl:apply-templates select="." mode="ldh:DocumentMetadata"/>
        </div>
    </xsl:template>

    <!-- DOCUMENT METADATA -->

    <!-- What the page holds but does not show. No mode renders the whole graph: ldh:ContentList walks the rdf:_N members
         and nothing else, ldh:BlockRow skips the content resources, and the document resource is suppressed outright when
         it is a Container or an Item - so the document's own title, timestamps, creator, owner, parent, primary topic and
         block membership were in no representation of the page at all, and neither was the topic's description under
         ContentMode.

         Every description gets a carrier rather than only the ones the active mode omits. Two reasons: which subjects a mode
         drops is a fact about four templates that will keep moving, and a duplicated triple costs nothing - RDF is a set, so
         a carrier that repeats what a visible block already asserts is a no-op, while a missing one is a hole in the graph.
         What it is NOT is a second opinion: if a visible cell and a carrier ever disagree the extracted graph carries both,
         and the surplus fails the excess check rather than passing quietly.

         Placed last so no :first-child or :nth-child rule in the body shifts around it; link and meta take part in no
         layout, so nothing else can. -->

    <xsl:template match="rdf:RDF" mode="ldh:DocumentMetadata">
        <xsl:apply-templates select="*[*][@rdf:about] | *[*][@rdf:nodeID]" mode="ac:RDFaCarrier"/>
    </xsl:template>

    <!-- a result set carries no descriptions: its bindings are already the whole representation, and without this rule
         the built-in template would copy their text into the page -->
    <xsl:template match="srx:sparql" mode="ldh:DocumentMetadata"/>
    
    <!-- CONTENT BODY -->

    <xsl:template match="rdf:RDF[key('resources-by-type', '&http;Response') and not(key('resources-by-type', '&spin;ConstraintViolation')) and not(key('resources-by-type', '&sh;ValidationResult'))]" mode="ldh:ContentBody" priority="1">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'content-body'" as="xs:string?"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if> 
 
            <!-- error responses always rendered in ldh:BlockRow mode, no matter what $mode specifies -->
            <xsl:apply-templates select="." mode="ldh:BlockRow">
                <xsl:sort select="ac:label(.)"/>
            </xsl:apply-templates>
        </div>
    </xsl:template>
    
    <xsl:template match="srx:sparql" mode="ldh:ContentBody">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'content-body'" as="xs:string?"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <xsl:apply-templates select="." mode="ac:ResultsTable"/>
        </div>
    </xsl:template>
    
    <xsl:template match="rdf:RDF" mode="ldh:ContentBody">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'content-body'" as="xs:string?"/>
        <xsl:param name="mode" select="ac:mode(root())" as="xs:anyURI"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <!-- The wrapper is the platform's, not the filler's: a slot that only lays out when its
                 content happens to carry one particular class is not an extension point, it is that
                 one component's private arrangement. Materialised first so an unfilled slot emits no
                 wrapper at all and the content body stays single-column. -->
            <xsl:variable name="content-column" as="item()*">
                <xsl:apply-templates select="." mode="ldh:ContentColumn">
                    <xsl:with-param name="mode" select="$mode"/>
                </xsl:apply-templates>
            </xsl:variable>
            <xsl:if test="exists($content-column)">
                <div class="ldh-content-aside">
                    <xsl:sequence select="$content-column"/>
                </div>
            </xsl:if>

            <xsl:choose>
                <xsl:when test="$mode = '&ldh;ContentMode'">
                    <xsl:apply-templates select="." mode="ldh:ContentList"/>
                </xsl:when>
                <xsl:when test="$mode = '&ac;MapMode'">
                    <xsl:apply-templates select="." mode="ac:Map">
                        <xsl:with-param name="id" select="generate-id() || '-map-canvas'"/>
                        <xsl:sort select="ac:label(.)"/>
                    </xsl:apply-templates>
                </xsl:when>
                <xsl:when test="$mode = '&ac;ChartMode'">
                    <xsl:apply-templates select="." mode="ldh:Chart">
                        <xsl:with-param name="canvas-id" select="generate-id() || '-chart-canvas'"/>
                        <!-- the full-bleed document-level canvas is the design's hero variant -->
                        <xsl:with-param name="canvas-class" select="'chart-canvas chart-canvas--hero'"/>
                        <xsl:with-param name="show-save" select="false()"/>
                        <xsl:sort select="ac:label(.)"/>
                    </xsl:apply-templates>
                </xsl:when>
                <xsl:when test="$mode = '&ac;GraphMode'">
                    <xsl:variable name="canvas-id" select="generate-id() || '-graph-canvas'" as="xs:string"/>
                    <div id="{$canvas-id}" class="graph-3d-canvas"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:apply-templates select="." mode="ldh:BlockRow">
                        <xsl:sort select="ac:label(.)"/>
                        <!-- block reorder is a ContentMode affordance: rows here are not rdf:_N content members -->
                        <xsl:with-param name="show-drag-handle" select="false()" tunnel="yes"/>
                    </xsl:apply-templates>
                </xsl:otherwise>
            </xsl:choose>
        </div>
    </xsl:template>

    <!-- ACTION BAR -->
    
    <!-- error responses have no breadcrumbs, actions or modes - the bar would render as an empty strip -->
    <xsl:template match="rdf:RDF[key('resources-by-type', '&http;Response') and not(key('resources-by-type', '&spin;ConstraintViolation')) and not(key('resources-by-type', '&sh;ValidationResult'))]" mode="ac:ActionBar" priority="1"/>

    <xsl:template match="rdf:RDF | srx:sparql" mode="ac:ActionBar">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'action-bar ldh-actionbar ldh-actionbar--zoned ldh-actionbar--bc-pills'" as="xs:string?"/>

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <xsl:apply-templates select="." mode="ac:ActionBarLeft"/>

            <xsl:apply-templates select="." mode="ac:ActionBarMain"/>

            <xsl:apply-templates select="." mode="ac:ActionBarRight">
                <xsl:with-param name="active-mode" select="ac:mode(root())"/>
            </xsl:apply-templates>
        </div>
    </xsl:template>

    <!-- CONTENT LIST -->

    <xsl:template match="rdf:RDF" mode="ldh:ContentList">
        <xsl:apply-templates select="key('resources', ac:absolute-path(ldh:base-uri(.)))" mode="#current"/>
        
        <!-- only show buttons to agents who have sufficient access to modify them.
             The dock is a full-bleed sticky bar that parks on the footer, per tab pane -->
        <xsl:if test="acl:mode() = '&acl;Append'">
            <div class="create-resource ldh-create-dock">
                <!-- the assistant, for a reader who can be acted for, where the dataspace context says its plan service runs
                     (it is opt-in): the button starts a chat block before the bar, which the client draws and writes on its
                     first question (client/chat.xsl) -->
                <xsl:if test="$foaf:Agent//@rdf:about and lds:dataspace-description()/lds:assistant = 'true'">
                    <button type="button" class="ac-btn in-neutral ap-outline sz-md ldh-chat-open" title="{ac:label(key('resources', 'open-assistant', ldh:translations()))}">
                        <span class="msi sm" aria-hidden="true">forum</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'assistant', ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:if>
                <button type="button" class="ac-btn in-primary ap-solid sz-md create-action add-constructor" data-for-class="&ldh;XHTML">
                    <span class="msi sm" aria-hidden="true">add</span>
                    <span>
                        <xsl:apply-templates select="key('resources', '&ldh;XHTML', document(ac:document-uri('&ldh;')))" mode="ac:label"/>
                    </span>
                </button>
                <button type="button" class="ac-btn in-primary ap-solid sz-md create-action add-constructor" data-for-class="&ldh;Object">
                    <span class="msi sm" aria-hidden="true">add</span>
                    <span>
                        <xsl:apply-templates select="key('resources', '&ldh;Object', document(ac:document-uri('&ldh;')))" mode="ac:label"/>
                    </span>
                </button>
            </div>
        </xsl:if>
    </xsl:template>
        
    <!-- ROW -->
    
    <xsl:template match="rdf:RDF" mode="ldh:BlockRow">
        <xsl:param name="create-resource" select="true()" as="xs:boolean"/>
        <xsl:param name="class-uris" select="(xs:anyURI('&lds;Dataspace'), xs:anyURI('&sd;Service'), xs:anyURI('&nfo;FileDataObject'), xs:anyURI('&sp;Construct'), xs:anyURI('&sp;Describe'), xs:anyURI('&sp;Select'), xs:anyURI('&sp;Ask'), xs:anyURI('&ldh;RDFImport'), xs:anyURI('&ldh;CSVImport'), xs:anyURI('&ldh;GraphChart'), xs:anyURI('&ldh;ResultSetChart'), xs:anyURI('&ldh;View'))" as="xs:anyURI*"/>
        <xsl:param name="classes" select="for $class-uri in $class-uris return key('resources', $class-uri, document(ac:document-uri($class-uri)))" as="element()*"/>
        
        <!-- bring the current document resource as well as its primary topic resource (if any) to the top of the page -->
        <xsl:variable name="doc" select="key('resources', ac:absolute-path(ldh:base-uri(.)))" as="element()?"/>
        <xsl:variable name="topic" select="key('resources', $doc/foaf:primaryTopic/@rdf:*)" as="element()?"/>

        <xsl:apply-templates select="$doc" mode="#current">
            <xsl:sort select="ac:label(.)"/>
        </xsl:apply-templates>
        <xsl:apply-templates select="$topic" mode="#current">
            <xsl:sort select="ac:label(.)"/>
        </xsl:apply-templates>
        
        <!-- render the rest of the resources -->
        <!-- hide the content resources - cannot suppress them in the resource-level block template because its being reused ldh:ContentList/ldh:BlockRow modes -->
        <!-- a chat's turns are drawn by the chat block (client/chat.xsl), not as resources of their own -->
        <xsl:apply-templates select="*[not(rdf:type/@rdf:resource = ('&ldh;XHTML', '&ldh;Object', '&ldh;ChatTurn'))] except ($doc | $topic)" mode="#current">                                     
            <xsl:sort select="ac:label(.)"/>                                                                                                                                     
        </xsl:apply-templates>
        
        <xsl:if test="$create-resource and acl:mode() = '&acl;Append' and not(key('resources-by-type', '&http;Response'))">
            <div class="create-resource ldh-create-dock">
                <!-- the assistant, for a reader who can be acted for, where the dataspace context says its plan service runs
                     (it is opt-in): the button starts a chat block before the bar, which the client draws and writes on its
                     first question (client/chat.xsl) -->
                <xsl:if test="$foaf:Agent//@rdf:about and lds:dataspace-description()/lds:assistant = 'true'">
                    <button type="button" class="ac-btn in-neutral ap-outline sz-md ldh-chat-open" title="{ac:label(key('resources', 'open-assistant', ldh:translations()))}">
                        <span class="msi sm" aria-hidden="true">forum</span>
                        <span>
                            <xsl:apply-templates select="key('resources', 'assistant', ldh:translations())" mode="ac:label"/>
                        </span>
                    </button>
                </xsl:if>
                <xsl:apply-templates select="." mode="ac:Create">
                    <xsl:with-param name="classes" select="$classes"/>
                </xsl:apply-templates>
            </div>
        </xsl:if>
    </xsl:template>

    <!-- Admin app override: ontology/SHACL/ACL/foaf class list instead of the end-user default.
         Admin apps are identified by their lds:AdminDataspace type in the dataspace context. -->
    <xsl:template match="rdf:RDF[lds:dataspace-description()/rdf:type/@rdf:resource = '&lds;AdminDataspace']" mode="ldh:BlockRow">
        <xsl:param name="id" select="concat('form-', generate-id())" as="xs:string?"/>
        <xsl:param name="class" select="'block-row'" as="xs:string?"/>
        <xsl:param name="method" select="'patch'" as="xs:string"/>
        <xsl:param name="action" select="ldh:href(ac:build-uri(ac:absolute-path(ldh:base-uri(.)), map{ '_method': 'PUT' }))" as="xs:anyURI" tunnel="yes"/>
        <xsl:param name="enctype" select="'multipart/form-data'" as="xs:string?"/>
        <xsl:param name="create-resource" select="true()" as="xs:boolean"/>
        <!-- TO-DO: generate ontology classes from the OWL vocabulary -->
        <xsl:param name="class-uris" select="(xs:anyURI('&owl;Ontology'), xs:anyURI('&owl;Class'), xs:anyURI('&owl;DatatypeProperty'), xs:anyURI('&owl;ObjectProperty'), xs:anyURI('&owl;Restriction'), xs:anyURI('&ldh;Constructor'), xs:anyURI('&sh;NodeShape'), xs:anyURI('&sh;PropertyShape'), xs:anyURI('&acl;Authorization'), xs:anyURI('&foaf;Person'), xs:anyURI('&cert;PublicKey'), xs:anyURI('&sioc;UserAccount'), xs:anyURI('&foaf;Group'))" as="xs:anyURI*"/>
        <!-- on SaxonJS proxy via ldh:href (no browser catalog, cross-origin term URIs would otherwise hit mixed-content); on SAXON keep the raw URI so Jena's location-mapping resolves it locally -->
        <xsl:param name="classes" select="for $class-uri in $class-uris return key('resources', $class-uri, document(ldh:href(ac:document-uri($class-uri), map{ 'accept': 'application/rdf+xml' }, ())))" as="element()*" use-when="system-property('xsl:product-name') = 'SaxonJS'"/>
        <xsl:param name="classes" select="for $class-uri in $class-uris return key('resources', $class-uri, document(ac:document-uri($class-uri)))" as="element()*" use-when="system-property('xsl:product-name') = 'SAXON'"/>

        <xsl:next-match>
            <xsl:with-param name="id" select="$id"/>
            <xsl:with-param name="class" select="$class"/>
            <xsl:with-param name="method" select="$method"/>
            <xsl:with-param name="action" select="$action" tunnel="yes"/>
            <xsl:with-param name="enctype" select="$enctype"/>
            <xsl:with-param name="create-resource" select="$create-resource"/>
            <xsl:with-param name="classes" select="$classes"/>
        </xsl:next-match>
    </xsl:template>

    <!-- TABLE MODE -->

    <!-- SPARQL SELECT results ride the core DataTable. No colgroup: the column count is data-driven,
         so the widths are the table algorithm's to negotiate. The shadow adds the semantic-markup
         contract's visually-hidden caption and th scope on top of Web-Client's emitter -->
    <xsl:template match="srx:sparql" mode="ac:ResultsTable">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="title" as="xs:string?"/>
        <xsl:param name="class" select="'ac-table is-hoverable'" as="xs:string?"/>

        <table>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$title">
                <xsl:attribute name="title" select="$title"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <caption class="ac-vh">
                <xsl:apply-templates select="key('resources', 'query-results', ldh:translations())" mode="ac:label"/>
            </caption>

            <xsl:apply-templates mode="#current"/>
        </table>
    </xsl:template>

    <xsl:template match="srx:variable" mode="ac:ResultsTable">
        <th scope="col">
            <xsl:value-of select="@name"/>
        </th>
    </xsl:template>

    <xsl:template match="rdf:RDF" mode="ac:ResultsTable">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ac-table is-hoverable'" as="xs:string?"/>
        <xsl:param name="property-uris" select="distinct-values(*/*/concat(namespace-uri(), local-name()))" as="xs:string*"/>
        <xsl:param name="property-metadata" select="if (exists($property-uris)) then ldh:query-result(resolve-uri('ns', lds:base()), 'DESCRIBE $Type' || ' VALUES $Type { ' || string-join(for $uri in $property-uris return '&lt;' || $uri || '&gt;', ' ') || ' }') else ()" as="document-node()?" tunnel="yes"/>
        <xsl:param name="predicates" as="element()*">
            <xsl:for-each-group select="*/*" group-by="concat(namespace-uri(), local-name())">
                <xsl:sort select="if ($property-metadata) then ac:property-label(., $property-metadata) else ac:property-label(.)" order="ascending" lang="{ac:langs()[1]}"/>

                <xsl:sequence select="current-group()[1]"/>
            </xsl:for-each-group>
        </xsl:param>
        <xsl:param name="anchor-column" as="xs:boolean" select="true()" tunnel="yes"/>
        <xsl:param name="object-uris" select="rdf:Description/*/@rdf:resource[not(key('resources', .))]" as="xs:anyURI*"/>
        <xsl:param name="object-metadata" select="if (exists($object-uris)) then ldh:query-result(sd:endpoint(), $ldh:object-metadata-query || ' VALUES $this { ' || string-join(for $uri in $object-uris return '&lt;' || $uri || '&gt;', ' ') || ' }') else ()" as="document-node()?" tunnel="yes"/>

        <!-- the core DataTable, sized by the table algorithm rather than a colgroup: a described
             resource's predicates are the columns, so the count is data-driven; the shadow adds the
             semantic-markup contract's visually-hidden caption and th scope on top of Web-Client's -->
        <table>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <caption class="ac-vh">
                <xsl:apply-templates select="key('resources', 'resources', ldh:translations())" mode="ac:label"/>
            </caption>

            <thead>
                <tr>
                    <xsl:if test="$anchor-column">
                        <th scope="col">
                            <xsl:apply-templates select="key('resources', '&rdfs;Resource', document(ac:document-uri('&rdfs;')))" mode="ac:label" use-when="system-property('xsl:product-name') = 'SAXON'"/>
                            <xsl:value-of use-when="system-property('xsl:product-name') eq 'SaxonJS'">Resource</xsl:value-of>
                        </th>
                    </xsl:if>

                    <xsl:apply-templates select="$predicates" mode="ac:ResultsTableHeaderCell"/>
                </tr>
            </thead>
            <tbody>
                <xsl:apply-templates mode="#current">
                    <xsl:with-param name="predicates" select="$predicates" tunnel="yes"/>
                    <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                </xsl:apply-templates>
            </tbody>
        </table>
    </xsl:template>
    
    <!-- MAP -->
    
    <xsl:template match="rdf:RDF" mode="ac:Map">
        <xsl:param name="id" as="xs:string"/>
        <xsl:param name="class" select="'map-canvas'" as="xs:string?"/>
        <xsl:param name="draggable" select="false()" as="xs:boolean?"/> <!-- OpenLayers handles the map drag and drop events -->

        <div>
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
            <xsl:if test="$draggable = true()">
                <xsl:attribute name="draggable" select="'true'"/>
            </xsl:if>
            <xsl:if test="$draggable = false()">
                <xsl:attribute name="draggable" select="'false'"/>
            </xsl:if>
        </div>
    </xsl:template>
    
    <!-- CHART -->

    <!-- chart shell: the ldh:ChartControls controls, the canvas and the save action sit directly in the
         block body, as in the design's chart block - no form or fieldset chrome around them (the
         controls act through their own change handlers, nothing here ever submits) -->

    <xsl:template match="rdf:RDF | srx:sparql" mode="ldh:Chart">
        <xsl:param name="canvas-id" as="xs:string"/>
        <xsl:param name="canvas-class" select="'chart-canvas'" as="xs:string?"/>
        <xsl:param name="chart-type" select="xs:anyURI('&ac;Table')" as="xs:anyURI?"/> <!-- table is the default chart type -->
        <xsl:param name="category" as="xs:string?"/>
        <xsl:param name="series" as="xs:string*"/>
        <xsl:param name="chart-type-id" select="'chart-type'" as="xs:string"/>
        <xsl:param name="category-id" select="'category'" as="xs:string"/>
        <xsl:param name="series-id" select="'series'" as="xs:string"/>
        <xsl:param name="show-save" select="true()" as="xs:boolean"/>
        <!-- the id of the pager host of a chart that pages its rows (a SELECT chart drawn as a Table); none by default -->
        <xsl:param name="pager-id" as="xs:string?"/>
        <!-- whether the controls ship collapsed. A BLOCK collapses them: it has a card header, and so
             an ldh:ControlsToggle to clear the token with. A document or a resource card rendered in
             ChartMode is not a block - it has no such header, and the controls are the whole of the
             mode's interaction - so it keeps them, which is why this is false by default and opted
             into by the two block call sites rather than out of by everyone else -->
        <xsl:param name="collapsed" select="false()" as="xs:boolean"/>
        <xsl:param name="form-actions" as="element()?">
            <!-- saving PATCHes the current document, so the button only appears to an agent who may write to it -->
            <xsl:if test="$show-save and acl:mode() = '&acl;Write'">
                <div class="ldh-block-foot">
                    <button class="ac-btn in-primary ap-solid sz-md btn-save-chart" type="button">
                        <span class="msi sm" aria-hidden="true">save</span>
                        <xsl:apply-templates select="key('resources', 'save', ldh:translations())" mode="ac:label"/>
                    </button>
                </div>
            </xsl:if>
        </xsl:param>

        <xsl:apply-templates select="." mode="ldh:ChartControls">
            <xsl:with-param name="chart-type" select="$chart-type"/>
            <xsl:with-param name="category" select="$category"/>
            <xsl:with-param name="series" select="$series"/>
            <xsl:with-param name="chart-type-id" select="$chart-type-id"/>
            <xsl:with-param name="category-id" select="$category-id"/>
            <xsl:with-param name="series-id" select="$series-id"/>
            <xsl:with-param name="collapsed" select="$collapsed"/>
        </xsl:apply-templates>

        <div>
            <xsl:if test="$canvas-id">
                <xsl:attribute name="id" select="$canvas-id"/>
            </xsl:if>
            <xsl:if test="$canvas-class">
                <xsl:attribute name="class" select="$canvas-class"/>
            </xsl:if>
        </div>

        <!-- the view's pager host (ldh:RenderViewResults), in the same place: right after the rows, outside the canvas
             every draw replaces, ahead of the footer -->
        <xsl:if test="$pager-id">
            <div id="{$pager-id}" class="ldh-pager" role="navigation" aria-label="{ac:label(key('resources', 'pagination', ldh:translations()))}"></div>
        </xsl:if>

        <xsl:sequence select="$form-actions"/>
    </xsl:template>

    <!-- chart header (RDF/XML results): chart-controls grid, category/series options grouped from resource properties -->

    <xsl:template match="rdf:RDF" mode="ldh:ChartControls">
        <xsl:param name="chart-type" select="xs:anyURI('&ac;Table')" as="xs:anyURI?"/> <!-- table is the default chart type -->
        <xsl:param name="category" as="xs:string?"/>
        <xsl:param name="series" as="xs:string*"/>
        <xsl:param name="chart-type-id" select="'chart-type'" as="xs:string"/>
        <xsl:param name="category-id" select="'category'" as="xs:string"/>
        <xsl:param name="series-id" select="'series'" as="xs:string"/>
        <xsl:param name="collapsed" select="false()" as="xs:boolean"/>

        <div class="chart-controls{' is-collapsed'[$collapsed]}">
            <div class="field">
                <label class="ac-label sz-sm" for="{$chart-type-id}">
                    <span>
                        <xsl:apply-templates select="key('resources', '&ldh;chartType', document(ac:document-uri('&ldh;')))" mode="ac:label"/>
                    </span>
                </label>
                <xsl:apply-templates select="." mode="ac:SelectShell">
                    <xsl:with-param name="select" as="item()*">
                <select id="{$chart-type-id}" name="ou" class="chart-type">
                    <xsl:for-each select="key('resources-by-subclass', '&ac;Chart', document(ac:document-uri('&ldh;')))">
                        <xsl:sort select="ac:label(.)" lang="{ac:langs()[1]}"/>

                        <xsl:apply-templates select="." mode="xhtml:Option">
                            <xsl:with-param name="selected" select="@rdf:about = $chart-type"/>
                        </xsl:apply-templates>
                    </xsl:for-each>
                </select>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
            <div class="field">
                <label class="ac-label sz-sm" for="{$category-id}">
                    <span>
                        <xsl:apply-templates select="key('resources', 'category', ldh:translations())" mode="ac:label"/>
                    </span>
                </label>
                <xsl:apply-templates select="." mode="ac:SelectShell">
                    <xsl:with-param name="select" as="item()*">
                <select id="{$category-id}" name="ou" class="chart-category">
                    <option value="">
                        <!-- URI is the default category -->
                        <xsl:if test="not($category)">
                            <xsl:attribute name="selected" select="'selected'"/>
                        </xsl:if>

                        <xsl:text>[URI/ID]</xsl:text>
                    </option>

                    <xsl:for-each-group select="*/*" group-by="concat(namespace-uri(), local-name())">
                        <xsl:sort select="ac:property-label(.)" order="ascending" lang="{ac:langs()[1]}"/>

                        <option value="{current-grouping-key()}">
                            <xsl:if test="$category = current-grouping-key()">
                                <xsl:attribute name="selected" select="'selected'"/>
                            </xsl:if>

                            <xsl:value-of>
                                <xsl:apply-templates select="current-group()[1]" mode="ac:property-label"/>
                            </xsl:value-of>
                        </option>
                    </xsl:for-each-group>
                </select>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
            <div class="field">
                <label class="ac-label sz-sm" for="{$series-id}">
                    <span>
                        <xsl:apply-templates select="key('resources', 'series', ldh:translations())" mode="ac:label"/>
                    </span>
                </label>
                <xsl:apply-templates select="." mode="ac:SelectShell">
                    <xsl:with-param name="multiple" select="true()"/>
                    <xsl:with-param name="select" as="item()*">
                <select id="{$series-id}" name="ou" multiple="multiple" class="chart-series">
                    <xsl:for-each-group select="*/*" group-by="concat(namespace-uri(), local-name())">
                        <xsl:sort select="ac:property-label(.)" order="ascending" lang="{ac:langs()[1]}"/>

                        <option value="{current-grouping-key()}">
                            <xsl:if test="$series = current-grouping-key()">
                                <xsl:attribute name="selected" select="'selected'"/>
                            </xsl:if>

                            <xsl:value-of>
                                <xsl:apply-templates select="current-group()[1]" mode="ac:property-label"/>
                            </xsl:value-of>
                        </option>
                    </xsl:for-each-group>
                </select>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </div>
    </xsl:template>

    <!-- chart header (SPARQL XML results): chart-controls grid, category/series options from result variables -->

    <xsl:template match="srx:sparql" mode="ldh:ChartControls">
        <xsl:param name="chart-type" select="xs:anyURI('&ac;Table')" as="xs:anyURI?"/> <!-- table is the default chart type -->
        <xsl:param name="category" as="xs:string?"/>
        <xsl:param name="series" as="xs:string*"/>
        <xsl:param name="chart-type-id" select="'chart-type'" as="xs:string"/>
        <xsl:param name="category-id" select="'category'" as="xs:string"/>
        <xsl:param name="series-id" select="'series'" as="xs:string"/>
        <xsl:param name="collapsed" select="false()" as="xs:boolean"/>

        <div class="chart-controls{' is-collapsed'[$collapsed]}">
            <div class="field">
                <label class="ac-label sz-sm" for="{$chart-type-id}">
                    <span>
                        <xsl:apply-templates select="key('resources', '&ldh;chartType', document(ac:document-uri('&ldh;')))" mode="ac:label"/>
                    </span>
                </label>
                <xsl:apply-templates select="." mode="ac:SelectShell">
                    <xsl:with-param name="select" as="item()*">
                <select id="{$chart-type-id}" name="ou" class="chart-type">
                    <xsl:for-each select="key('resources-by-subclass', '&ac;Chart', document(ac:document-uri('&ldh;')))">
                        <xsl:sort select="ac:label(.)" lang="{ac:langs()[1]}"/>

                        <xsl:apply-templates select="." mode="xhtml:Option">
                            <xsl:with-param name="selected" select="@rdf:about = $chart-type"/>
                        </xsl:apply-templates>
                    </xsl:for-each>
                </select>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
            <div class="field">
                <label class="ac-label sz-sm" for="{$category-id}">
                    <span>
                        <xsl:apply-templates select="key('resources', 'category', ldh:translations())" mode="ac:label"/>
                    </span>
                </label>
                <xsl:apply-templates select="." mode="ac:SelectShell">
                    <xsl:with-param name="select" as="item()*">
                <select id="{$category-id}" name="ol" class="chart-category">
                    <xsl:for-each select="srx:head/srx:variable">
                        <!-- leave the original variable order so it can be controlled from query -->

                        <option value="{@name}">
                            <xsl:if test="$category = @name">
                                <xsl:attribute name="selected" select="'selected'"/>
                            </xsl:if>

                            <xsl:value-of select="@name"/>
                        </option>
                    </xsl:for-each>
                </select>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
            <div class="field">
                <label class="ac-label sz-sm" for="{$series-id}">
                    <span>
                        <xsl:apply-templates select="key('resources', 'series', ldh:translations())" mode="ac:label"/>
                    </span>
                </label>
                <xsl:apply-templates select="." mode="ac:SelectShell">
                    <xsl:with-param name="multiple" select="true()"/>
                    <xsl:with-param name="select" as="item()*">
                <select id="{$series-id}" name="ol" multiple="multiple" class="chart-series">
                    <xsl:for-each select="srx:head/srx:variable">
                        <!-- leave the original variable order so it can be controlled from query -->

                        <option value="{@name}">
                            <xsl:if test="$series = @name">
                                <xsl:attribute name="selected" select="'selected'"/>
                            </xsl:if>

                            <xsl:value-of select="@name"/>
                        </option>
                    </xsl:for-each>
                </select>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </div>
    </xsl:template>

    <!-- SHAPE -->
    
    <!-- converts sh:NodeShape into an rdf:Description of the new instance -->
    
    <xsl:template match="rdf:RDF" mode="ldh:Shape" as="document-node()">
        <xsl:document>
            <rdf:RDF>
                <xsl:apply-templates mode="#current"/>
            </rdf:RDF>
        </xsl:document>
    </xsl:template>

    <xsl:template match="*[rdf:type/@rdf:resource = '&sh;NodeShape']" mode="ldh:Shape">
        <rdf:Description rdf:nodeID="{generate-id()}-instance">
            <xsl:apply-templates mode="#current"/>
        </rdf:Description>
    </xsl:template>

    <xsl:template match="sh:targetClass[@rdf:resource]" mode="ldh:Shape">
        <rdf:type rdf:resource="{@rdf:resource}"/>
    </xsl:template>
    
    <xsl:template match="sh:property[key('resources', (@rdf:resource, @rdf:nodeID)[1])[sh:path/@rdf:resource][sh:minCount]]" mode="ldh:Shape" priority="1">
        <xsl:variable name="triple" as="element()*">
            <xsl:next-match/>
        </xsl:variable>

        <xsl:for-each select="1 to key('resources', (@rdf:resource, @rdf:nodeID)[1])/sh:minCount">
            <xsl:copy-of select="$triple"/>
        </xsl:for-each>
    </xsl:template>

    <xsl:template match="sh:property[key('resources', (@rdf:resource, @rdf:nodeID)[1])[sh:path/@rdf:resource]]" mode="ldh:Shape">
        <xsl:for-each select="key('resources', (@rdf:resource, @rdf:nodeID)[1])">
            <xsl:variable name="property" select="." as="element()"/>
            <xsl:variable name="namespace" select="if (contains(sh:path/@rdf:resource, '#')) then substring-before(sh:path/@rdf:resource, '#') || '#' else string-join(tokenize(sh:path/@rdf:resource, '/')[not(position() = last())], '/') || '/'" as="xs:string"/>
            <xsl:variable name="local-name" select="if (contains(sh:path/@rdf:resource, '#')) then substring-after(sh:path/@rdf:resource, '#') else tokenize(sh:path/@rdf:resource, '/')[last()]" as="xs:string"/>
            
            <xsl:element namespace="{$namespace}" name="{$local-name}">
                <rdf:Description>
                    <xsl:choose>
                        <xsl:when test="$property/sh:class/@rdf:resource">
                            <rdf:type rdf:resource="{$property/sh:class/@rdf:resource}"/>
                        </xsl:when>
                        <xsl:when test="$property/sh:nodeKind/@rdf:resource = ('&sh;BlankNode', '&sh;IRI', '&sh;BlankNodeOrIRI')">
                            <rdf:type rdf:resource="&rdfs;Resource"/>
                        </xsl:when>
                        <xsl:when test="$property/sh:datatype/@rdf:resource">
                            <rdf:type rdf:resource="{$property/sh:datatype/@rdf:resource}"/>
                        </xsl:when>
                        <xsl:when test="$property/sh:nodeKind/@rdf:resource = '&sh;Literal'">
                            <rdf:type rdf:resource="&rdfs;Literal"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:message>Warning: PropertyShape <xsl:value-of select="(@rdf:about, @rdf:nodeID)[1]"/> for path <xsl:value-of select="sh:path/@rdf:resource"/> has no sh:class, sh:nodeKind, or sh:datatype specified. Defaulting to rdfs:Resource.</xsl:message>
                            <rdf:type rdf:resource="&rdfs;Resource"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </rdf:Description>
            </xsl:element>
        </xsl:for-each>
    </xsl:template>
    
    <!-- ROW FORM -->
    
    <xsl:template match="rdf:RDF" mode="ac:ResourceForm" name="ac:ResourceForm">
        <xsl:param name="method" select="'post'" as="xs:string"/>
        <xsl:param name="base-uri" select="ldh:base-uri(.)" as="xs:anyURI" tunnel="yes"/>
        <xsl:param name="action" select="ldh:href(ac:absolute-path($base-uri))" as="xs:anyURI" tunnel="yes"/>
        <!-- predicate decides whether a given child resource is "required" (i.e. its fieldset hides the .btn-remove-resource); default treats no resource as required, callers opt in -->
        <xsl:param name="required" select="function($r as element()) as xs:boolean { false() }" as="function(element()) as xs:boolean" tunnel="yes"/>
        <xsl:param name="id" select="concat('form-', generate-id())" as="xs:string?"/>
        <xsl:param name="class" select="'ldh-edit-form'" as="xs:string?"/>
        <xsl:param name="form-actions-class" select="'ldh-form-bar pl-inline'" as="xs:string?"/>
        <xsl:param name="show-close-button" select="false()" as="xs:boolean"/>
        <xsl:param name="accept-charset" select="'UTF-8'" as="xs:string?"/>
        <xsl:param name="enctype" as="xs:string?"/>
        <xsl:param name="button-class" select="'ac-btn in-primary ap-solid sz-sm'" as="xs:string?"/>
        <xsl:param name="create-resource" select="true()" as="xs:boolean"/>
        <xsl:param name="classes" as="element()*"/>
        <xsl:param name="types" select="distinct-values(rdf:Description/rdf:type/@rdf:resource)" as="xs:anyURI*"/>
        <xsl:param name="constructors" select="if (exists($types)) then (ldh:query-result(resolve-uri('ns', lds:base()), $ldh:constructor-query || ' VALUES $Type { ' || string-join(for $type in $types return '&lt;' || $type || '&gt;', ' ') || ' }')) else ()" as="document-node()?" tunnel="yes"/>
        <xsl:param name="constraints" select="if (exists($types)) then (ldh:query-result(resolve-uri('ns', lds:base()), $ldh:constraint-query || ' VALUES $Type { ' || string-join(for $type in $types return '&lt;' || $type || '&gt;', ' ') || ' }')) else ()" as="document-node()?" tunnel="yes"/>
        <xsl:param name="shapes" select="if (exists($types)) then (ldh:query-result(resolve-uri('ns', lds:base()), $ldh:shape-query || ' VALUES $Type { ' || string-join(for $type in $types return '&lt;' || $type || '&gt;', ' ') || ' }')) else ()" as="document-node()?" tunnel="yes"/>
        <xsl:param name="type-metadata" select="if (exists($types)) then ldh:query-result(resolve-uri('ns', lds:base()), 'DESCRIBE $Type' || ' VALUES $Type { ' || string-join(for $type in $types return '&lt;' || $type || '&gt;', ' ') || ' }') else ()" as="document-node()?" tunnel="yes"/>
        <xsl:param name="property-uris" select="distinct-values(rdf:Description/*/concat(namespace-uri(), local-name()))" as="xs:string*"/>
        <!-- TO-DO: optimize using CONSTRUCT? -->
        <xsl:param name="property-metadata" select="if (exists($property-uris)) then ldh:query-result(resolve-uri('ns', lds:base()), 'DESCRIBE $Type' || ' VALUES $Type { ' || string-join(for $uri in $property-uris return '&lt;' || $uri || '&gt;', ' ') || ' }') else ()" as="document-node()?" tunnel="yes"/>
        <xsl:param name="object-uris" select="rdf:Description/*/@rdf:resource[not(key('resources', .))]" as="xs:anyURI*"/>
        <xsl:param name="object-metadata" select="if (exists($object-uris)) then ldh:query-result(resolve-uri('ns', lds:base()), $ldh:object-metadata-query || ' VALUES $this { ' || string-join(for $uri in $object-uris return '&lt;' || $uri || '&gt;', ' ') || ' }') else ()" as="document-node()?" tunnel="yes"/>
        <!-- inner form content; default is the exception alerts + primary/non-primary Description iteration. Override via xsl:with-param name="body" to substitute a different body (e.g. ldh:DocumentForm mode for declarative suppression) while reusing the form shell. -->
        <xsl:param name="body" as="node()*">
            <xsl:apply-templates mode="ldh:Exception"/>

            <xsl:variable name="abs-base-uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>
            <!-- show the current document on the top: it's the focus of this form, so it cannot be removed from its own form -->
            <xsl:apply-templates select="*[@rdf:about = $abs-base-uri]" mode="#current">
                <xsl:with-param name="inline" select="false()" tunnel="yes"/>
                <xsl:with-param name="constructors" select="$constructors" tunnel="yes"/>
                <xsl:with-param name="constraints" select="$constraints" tunnel="yes"/>
                <xsl:with-param name="shapes" select="$shapes" tunnel="yes"/>
                <xsl:with-param name="type-metadata" select="$type-metadata" tunnel="yes"/>
                <xsl:with-param name="property-metadata" select="$property-metadata" tunnel="yes"/>
                <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                <xsl:with-param name="required" select="true()" tunnel="yes"/>
            </xsl:apply-templates>
            <!-- show the rest of the resources (contents, instances) below it -->
            <xsl:for-each select="*[not(@rdf:about = $abs-base-uri)]">
                <xsl:sort select="ac:label(.)"/>
                <xsl:apply-templates select="." mode="#current">
                    <xsl:with-param name="inline" select="false()" tunnel="yes"/>
                    <xsl:with-param name="constructors" select="$constructors" tunnel="yes"/>
                    <xsl:with-param name="constraints" select="$constraints" tunnel="yes"/>
                    <xsl:with-param name="shapes" select="$shapes" tunnel="yes"/>
                    <xsl:with-param name="type-metadata" select="$type-metadata" tunnel="yes"/>
                    <xsl:with-param name="property-metadata" select="$property-metadata" tunnel="yes"/>
                    <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                    <xsl:with-param name="required" select="$required(.)" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:for-each>
        </xsl:param>

        <form method="{$method}" action="{$action}">
            <xsl:if test="$id">
                <xsl:attribute name="id" select="$id"/>
            </xsl:if>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>
            <xsl:if test="$accept-charset">
                <xsl:attribute name="accept-charset" select="$accept-charset"/>
            </xsl:if>
            <xsl:if test="$enctype">
                <xsl:attribute name="enctype" select="$enctype"/>
            </xsl:if>

            <xsl:comment>This form uses RDF/POST encoding: https://atomgraph.github.io/RDF-POST/</xsl:comment>
            <xsl:call-template name="xhtml:Input">
                <xsl:with-param name="name" select="'rdf'"/>
                <xsl:with-param name="type" select="'hidden'"/>
            </xsl:call-template>

            <xsl:sequence select="$body"/>

            <xsl:apply-templates select="." mode="ldh:FormFooter">
                <xsl:with-param name="class" select="$form-actions-class"/>
                <xsl:with-param name="button-class" select="$button-class"/>
                <xsl:with-param name="dismiss" select="if ($show-close-button) then 'close' else ()"/>
            </xsl:apply-templates>
        </form>
    </xsl:template>

    <!-- CREATE -->
    
    <xsl:template match="rdf:RDF | srx:sparql" mode="ac:Create" priority="1">
        <xsl:param name="class" select="'ldh-add-wrap ac-menu-anchor'" as="xs:string?"/>
        <xsl:param name="classes" as="element()*"/>
        <xsl:param name="create-graph" select="false()" as="xs:boolean"/>
        <xsl:param name="base-uri" select="ldh:base-uri(.)" as="xs:anyURI"/>
        <xsl:param name="show-instance" select="true()" as="xs:boolean"/>

        <div>
            <xsl:if test="$class">
                <xsl:attribute name="class" select="$class"/>
            </xsl:if>

            <button type="button" class="ac-btn in-primary ap-solid sz-md drop-toggle" title="{ac:label(key('resources', 'create-instance-title', ldh:translations()))}" aria-haspopup="menu" aria-expanded="false">
                <span class="msi sm" aria-hidden="true">add</span>
                <span>
                    <xsl:apply-templates select="key('resources', 'create', ldh:translations())" mode="ac:label"/>
                </span>
                <span class="msi caret" aria-hidden="true">expand_more</span>
            </button>

            <div class="ldh-add-menu">
                <div class="hd">
                    <xsl:apply-templates select="key('resources', 'create-instance-title', ldh:translations())" mode="ac:label"/>
                </div>
                <xsl:if test="$show-instance">
                    <xsl:apply-templates select="key('resources', '&owl;NamedIndividual', document(ac:document-uri('&owl;')))" mode="ldh:ConstructorListItem">
                        <xsl:with-param name="create-graph" select="$create-graph"/>
                        <xsl:with-param name="base-uri" select="$base-uri" tunnel="yes"/>
                        <xsl:sort select="ac:label(.)"/>
                    </xsl:apply-templates>

                    <span class="ldh-of-div" aria-hidden="true"></span>
                </xsl:if>
                
                <xsl:apply-templates select="$classes" mode="ldh:ConstructorListItem">
                    <xsl:with-param name="create-graph" select="$create-graph"/>
                    <xsl:with-param name="base-uri" select="$base-uri" tunnel="yes"/>
                    <xsl:sort select="ac:label(.)"/>
                </xsl:apply-templates>
            </div>
        </div>
    </xsl:template>

    <xsl:template match="*" mode="ac:Create"/>

    <!-- Admin app override: hide hardcoded NamedIndividual+divider so the dropdown only shows the admin $class-uris from ldh:BlockRow. -->
    <xsl:template match="rdf:RDF[$foaf:Agent][lds:dataspace-description()/rdf:type/@rdf:resource = '&lds;AdminDataspace']" mode="ac:Create" priority="2">
        <xsl:param name="classes" as="element()*"/>
        <xsl:param name="create-graph" select="false()" as="xs:boolean"/>
        <xsl:param name="base-uri" select="ldh:base-uri(.)" as="xs:anyURI"/>

        <div class="ldh-add-wrap ac-menu-anchor">
            <button type="button" class="ac-btn in-primary ap-solid sz-md drop-toggle" title="{ac:label(key('resources', 'create-instance-title', ldh:translations()))}" aria-haspopup="menu" aria-expanded="false">
                <span class="msi sm" aria-hidden="true">add</span>
                <span>
                    <xsl:apply-templates select="key('resources', 'create', ldh:translations())" mode="ac:label"/>
                </span>
                <span class="msi caret" aria-hidden="true">expand_more</span>
            </button>

            <div class="ldh-add-menu">
                <xsl:apply-templates select="$classes" mode="ldh:ConstructorListItem">
                    <xsl:with-param name="base-uri" select="$base-uri" tunnel="yes"/>
                    <xsl:with-param name="create-graph" select="$create-graph"/>
                    <xsl:sort select="ac:label(.)"/>
                </xsl:apply-templates>
            </div>
        </div>
    </xsl:template>

    <!-- OBJECT -->

    <xsl:template match="rdf:RDF" mode="ldh:Object">
        <xsl:apply-templates mode="#current"/>
    </xsl:template>

    <!-- HEADER -->

    <!-- A failed response is a block like any other - its card, its properties and its actions all stay. Only
         the header carries the failure (design system: Core → Status, InlineAlert): the headline is what the
         server called the response, and the sentence under it explains the status in the reader's own terms.
         The response's own metadata is the block body's business, and stays there. -->
    <xsl:template match="*[rdf:type/@rdf:resource = '&http;Response']" mode="ac:BlockHeader" priority="1">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ldh-block-head ac-alert va-negative'" as="xs:string?"/>

        <xsl:apply-templates select="." mode="ac:InlineAlert">
            <xsl:with-param name="id" select="$id"/>
            <xsl:with-param name="class" select="$class"/>
            <!-- the h2 rides in $body rather than the $title slot so the document outline survives -->
            <xsl:with-param name="body" as="item()*">
                <div class="ldh-res-titleline">
                    <h2 class="ac-alert-title">
                        <xsl:apply-templates select="." mode="ac:label"/>
                    </h2>

                    <xsl:apply-templates select="." mode="ac:ResourceTypes"/>
                </div>

                <span class="ac-alert-text">
                    <xsl:apply-templates select="key('resources', if (rdf:type/@rdf:resource = '&ldh;ResponseTooLarge') then 'http-error-response-too-large' else ac:http-error-key(xs:double(http:statusCodeValue)), ldh:translations())" mode="ac:label"/>
                </span>
            </xsl:with-param>
        </xsl:apply-templates>
    </xsl:template>

    <xsl:template match="*[rdf:type/@rdf:resource = '&http;Response'][lacl:requestAccess/@rdf:resource][$foaf:Agent]" mode="ac:BlockHeader" priority="2">
        <xsl:param name="id" as="xs:string?"/>
        <xsl:param name="class" select="'ac-alert va-informative'" as="xs:string?"/>

        <xsl:apply-templates select="." mode="ac:InlineAlert">
            <xsl:with-param name="id" select="$id"/>
            <xsl:with-param name="class" select="$class"/>
            <xsl:with-param name="icon" select="'info'"/>
            <xsl:with-param name="body" as="item()*">
                <h2 class="ac-alert-title">
                    <xsl:apply-templates select="." mode="ac:label"/>
                </h2>
                <button type="button" class="ac-btn in-primary ap-solid sz-md btn-access-form">
                    <xsl:value-of>
                        <xsl:apply-templates select="key('resources', 'request-access', ldh:translations())" mode="ac:label"/>
                    </xsl:value-of>
                </button>
            </xsl:with-param>
        </xsl:apply-templates>
    </xsl:template>

    <!-- the account menu of the agent a page is for: the server renders it for the agent it authenticated
         (layout.xsl, ldh:AccountMenu mode), the client for a page signed in by a Solid-OIDC token alone, which the server
         rendered for nobody (client.xsl). A logout endpoint ends the login the browser holds; a token session from
         another provider is only dropped by the page -->
    <xsl:template name="ldh:AccountMenu">
        <xsl:param name="label" as="xs:string?"/> <!-- the agent's label, whose initials the avatar shows -->
        <xsl:param name="agents" as="element()*"/> <!-- the agent descriptions the menu links to -->
        <xsl:param name="logout" as="xs:anyURI?"/>
        <xsl:param name="drop-token" select="false()" as="xs:boolean"/>

        <!-- .ldh-avatar-wrap is the design's avatar anchor; .ac-menu-anchor keeps the CSR menu handler and its is-open state -->
        <div class="ac-menu-anchor ldh-avatar-wrap">
            <xsl:variable name="agent-label" select="$label" as="xs:string?"/>
            <button type="button" class="drop-toggle ldh-avatar" aria-haspopup="menu" aria-expanded="false" title="{$agent-label}">
                <xsl:value-of select="string-join(for $word in tokenize(normalize-space($agent-label), ' ')[position() le 2] return upper-case(substring($word, 1, 1)))"/>
            </button>
            <div class="ac-menu al-end" role="menu">
                <xsl:for-each select="$agents">
                    <xsl:apply-templates select="@rdf:about" mode="xhtml:Anchor">
                        <xsl:with-param name="class" select="'ac-menu-item'"/>
                        <xsl:with-param name="role" select="'menuitem'"/>
                    </xsl:apply-templates>
                </xsl:for-each>
                <xsl:if test="exists($logout)">
                    <form method="post" action="{$logout}">
                        <button type="submit" class="ac-menu-item" role="menuitem">
                            <xsl:value-of>
                                <xsl:apply-templates select="key('resources', 'logout', ldh:translations())" mode="ac:label"/>
                            </xsl:value-of>
                        </button>
                    </form>
                </xsl:if>
                <xsl:if test="$drop-token">
                    <button type="button" class="ac-menu-item ldh-token-logout" role="menuitem">
                        <xsl:value-of>
                            <xsl:apply-templates select="key('resources', 'logout', ldh:translations())" mode="ac:label"/>
                        </xsl:value-of>
                    </button>
                </xsl:if>
            </div>
        </div>
    </xsl:template>

</xsl:stylesheet>
