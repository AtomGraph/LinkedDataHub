<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY lds        "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY def        "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY adm        "https://w3id.org/atomgraph/linkeddatahub/admin#">
    <!ENTITY ldh        "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY ac         "https://w3id.org/atomgraph/client#">
    <!ENTITY a          "https://w3id.org/atomgraph/core#">
    <!ENTITY rdf        "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY rdfs       "http://www.w3.org/2000/01/rdf-schema#">
    <!ENTITY xsd        "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY owl        "http://www.w3.org/2002/07/owl#">
    <!ENTITY geo        "http://www.w3.org/2003/01/geo/wgs84_pos#">
    <!ENTITY skos       "http://www.w3.org/2004/02/skos/core#">
    <!ENTITY srx        "http://www.w3.org/2005/sparql-results#">
    <!ENTITY http       "http://www.w3.org/2011/http#">
    <!ENTITY acl        "http://www.w3.org/ns/auth/acl#">
    <!ENTITY dh         "https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#">
    <!ENTITY sd         "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY void       "http://rdfs.org/ns/void#">
    <!ENTITY sh         "http://www.w3.org/ns/shacl#">
    <!ENTITY sp         "http://spinrdf.org/sp#">
    <!ENTITY dct        "http://purl.org/dc/terms/">
    <!ENTITY foaf       "http://xmlns.com/foaf/0.1/">
    <!ENTITY sioc       "http://rdfs.org/sioc/ns#">
    <!ENTITY nfo        "http://www.semanticdesktop.org/ontologies/2007/03/22/nfo#">
    <!ENTITY schema1    "http://schema.org/">
    <!ENTITY schema2    "https://schema.org/">
]>
<xsl:stylesheet version="3.0"
xmlns="http://www.w3.org/1999/xhtml"
xmlns:xhtml="http://www.w3.org/1999/xhtml"
xmlns:svg="http://www.w3.org/2000/svg"
xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
xmlns:ixsl="http://saxonica.com/ns/interactiveXSLT"
xmlns:prop="http://saxonica.com/ns/html-property"
xmlns:js="http://saxonica.com/ns/globalJS"
xmlns:style="http://saxonica.com/ns/html-style-property"
xmlns:xs="http://www.w3.org/2001/XMLSchema"
xmlns:map="http://www.w3.org/2005/xpath-functions/map"
xmlns:json="http://www.w3.org/2005/xpath-functions"
xmlns:array="http://www.w3.org/2005/xpath-functions/array"
xmlns:saxon="http://saxon.sf.net/"
xmlns:a="&a;"
xmlns:ac="&ac;"
xmlns:lds="&lds;"
xmlns:ldh="&ldh;"
xmlns:rdf="&rdf;"
xmlns:rdfs="&rdfs;"
xmlns:owl="&owl;"
xmlns:geo="&geo;"
xmlns:acl="&acl;"
xmlns:dh="&dh;"
xmlns:srx="&srx;"
xmlns:http="&http;"
xmlns:sd="&sd;"
xmlns:sh="&sh;"
xmlns:sp="&sp;"
xmlns:dct="&dct;"
xmlns:foaf="&foaf;"
xmlns:sioc="&sioc;"
xmlns:skos="&skos;"
xmlns:schema1="&schema1;"
xmlns:schema2="&schema2;"
xmlns:rdfae="https://w3id.org/atomgraph/rdfa-editor#"
exclude-result-prefixes="#all"
extension-element-prefixes="ixsl"
>

    <!-- the import tree, not this list, is the precedence order: Web-Client's common layer (no page
         layout - the client bootstraps its own) below the open modes (hooks.xsl and its browser-only
         half) below LinkedDataHub's shared layer - see §3.10.3. The package stylesheets an application
         imports are composed in right after client/hooks.xsl, so they outrank the open modes' fallbacks
         and nothing else -->
    <xsl:import href="../../../../com/atomgraph/client/xsl/common.xsl"/>
    <xsl:import href="hooks.xsl"/>
    <xsl:import href="client/hooks.xsl"/>
    <xsl:import href="common.xsl"/>
    <xsl:import href="converters/RDFXML2DataTable.xsl"/>
    <xsl:import href="converters/SPARQLXMLResults2DataTable.xsl"/>
    <xsl:import href="converters/RDFXML2GeoJSON.xsl"/>
    <xsl:import href="rdfa-editor/index.xsl"/>

    <xsl:include href="admin/signup.xsl"/>
    <xsl:include href="client/signup.xsl"/>
    <xsl:include href="client/query-transforms.xsl"/>
    <xsl:include href="client/combobox.xsl"/>
    <xsl:include href="client/functions.xsl"/>
    <xsl:include href="client/tree.xsl"/>
    <xsl:include href="client/navigation.xsl"/>
    <xsl:include href="client/chat.xsl"/>
    <xsl:include href="client/block.xsl"/>
    <xsl:include href="client/modal.xsl"/>
    <xsl:include href="client/memento.xsl"/>
    <xsl:include href="client/packages.xsl"/>
    <xsl:include href="client/form.xsl"/>
    <xsl:include href="client/map.xsl"/> <!-- include in view.xsl and object.xsl instead? -->
    <xsl:include href="client/graph3d.xsl"/>
    <xsl:include href="client/constructor.xsl"/>

    <xsl:param name="ldh:ajaxRendering" select="true()" as="xs:boolean"/>
    <!-- the Solid-OIDC provider of the token the page is signed in by, when the server rendered it for nobody: the agent
         is the token's ($acl:agent), and what the page shows is what the token may read (js/fetch.js) -->
    <xsl:param name="ldh:tokenIssuer" as="xs:string?"/>
    <xsl:param name="ldh:renderSystemResources" select="false()" as="xs:boolean"/>
    <xsl:param name="ac:contextUri" as="xs:anyURI"/>
    <xsl:param name="lds:origin" select="lds:origin(ldh:request-uri())" as="xs:anyURI"/> <!-- emulates the server-side writer-set param: the shell origin serving static assets, as opposed to the pane-scoped lds:origin() -->
    <xsl:param name="ac:query" select="ldh:query-params()?query" as="xs:string?"/>
    <xsl:param name="ldh:sparql-parser" select="ixsl:call(ixsl:window(), 'Reflect.construct', [ ixsl:get(ixsl:get(ixsl:window(), 'LDH_SPARQL'), 'Parser'), [] ] )"/>
    <xsl:param name="ldh:sparql-generator" select="ixsl:call(ixsl:window(), 'Reflect.construct', [ ixsl:get(ixsl:get(ixsl:window(), 'LDH_SPARQL'), 'Generator'), [] ] )"/>
    <xsl:param name="ldh:page-size" select="20" as="xs:integer"/>
    <!-- RDF triple syntaxes a dropped file may carry, keyed by file extension. Top-level because two
         things read it: the drop handler, which infers the request's Content-Type, and the drop
         overlay, which lists the extensions so they cannot drift apart -->
    <xsl:param name="ldh:rdf-media-types" as="map(xs:string, xs:string)">
        <xsl:map>
            <xsl:map-entry key="'nt'" select="'application/n-triples'"/>
            <xsl:map-entry key="'ttl'" select="'text/turtle'"/>
            <xsl:map-entry key="'rdf'" select="'application/rdf+xml'"/>
            <xsl:map-entry key="'owl'" select="'application/rdf+xml'"/>
            <xsl:map-entry key="'jsonld'" select="'application/ld+json'"/>
        </xsl:map>
    </xsl:param>
    <xsl:param name="ldh:select-labelled-string" as="xs:string">
<![CDATA[
PREFIX  rdfs: <http://www.w3.org/2000/01/rdf-schema#>
PREFIX  skos: <http://www.w3.org/2004/02/skos/core#>
PREFIX  sh:   <http://www.w3.org/ns/shacl#>
PREFIX  foaf: <http://xmlns.com/foaf/0.1/>
PREFIX  sioc: <http://rdfs.org/sioc/ns#>
PREFIX  dc:   <http://purl.org/dc/elements/1.1/>
PREFIX  dct:  <http://purl.org/dc/terms/>
PREFIX  schema1: <http://schema.org/>
PREFIX  schema2: <https://schema.org/>

SELECT DISTINCT  ?resource
WHERE
  {
    {
    GRAPH ?graph
      { ?resource  a  $Type .
        ?resource rdfs:label|sh:name|dc:title|dct:title|foaf:name|foaf:givenName|foaf:familyName|sioc:name|skos:prefLabel|schema1:name|schema2:name $label
        FILTER isURI(?resource)
      }
    }
    UNION
    {
        ?resource  a  $Type .
        ?resource rdfs:label|sh:name|dc:title|dct:title|foaf:name|foaf:givenName|foaf:familyName|sioc:name|skos:prefLabel|schema1:name|schema2:name $label
        FILTER isURI(?resource)
    }
  }
ORDER BY ?label
]]>
    </xsl:param>
    <xsl:param name="ldh:backlinks-string" as="xs:string">
<![CDATA[
DESCRIBE ?subject
WHERE
  { SELECT DISTINCT  ?subject
    WHERE
      {   { ?subject  ?p  $this }
        UNION
          { GRAPH ?g
              { ?subject  ?p  $this }
          }
        FILTER isURI(?subject)
      }
    LIMIT   10
  }
]]></xsl:param>
    <!-- graph-free variant of object-metadata-query for the /ns ontology endpoint: its dataset is the in-memory OntModel served as the default graph (no named graphs), so a GRAPH ?graph pattern would match nothing -->
    <xsl:param name="ldh:body-id" select="'visible-body'" as="xs:string"/>
    
    <xsl:key name="resources" match="*[*][@rdf:about][not(ancestor::*[@rdf:parseType = 'Literal'])] | *[*][@rdf:nodeID][not(ancestor::*[@rdf:parseType = 'Literal'])]" use="@rdf:about | @rdf:nodeID"/>
    <xsl:key name="elements-by-class" match="*" use="tokenize(@class, ' ')"/>
    <xsl:key name="status-by-code" match="*[@rdf:about][not(ancestor::*[@rdf:parseType = 'Literal'])] | *[@rdf:nodeID][not(ancestor::*[@rdf:parseType = 'Literal'])]" use="http:statusCodeNumber/xs:integer(.)"/>

    <xsl:strip-space elements="*"/>
    
    <!-- INITIAL TEMPLATE -->
    
    <xsl:template name="main">
        <xsl:message>xsl:product-name: <xsl:value-of select="system-property('xsl:product-name')"/></xsl:message>
        <xsl:message>saxon:platform: <xsl:value-of select="system-property('saxon:platform')"/></xsl:message>
        <xsl:message>$ac:contextUri: <xsl:value-of select="$ac:contextUri"/></xsl:message>

        <xsl:message>ac:langs(): <xsl:value-of select="ac:langs()" separator=" "/></xsl:message>
        <xsl:message>$acl:agent: <xsl:value-of select="$acl:agent"/></xsl:message>
        <xsl:message>ac:uri(): <xsl:value-of select="ac:uri()"/></xsl:message>
        <xsl:message>UTC offset: <xsl:value-of select="implicit-timezone()"/></xsl:message>

        <!-- create a LinkedDataHub namespace -->
        <ixsl:set-property name="LinkedDataHub" select="ldh:new-object()"/>
        <ixsl:set-property name="contents" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
        <ixsl:set-property name="etags" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- the validators of the documents loaded or written so far, keyed by document URI (ldh:document-etag) -->
        <ixsl:set-property name="combobox" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- used by combobox.xsl -->
        <ixsl:set-property name="graphs" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- used by graph3d.xsl -->
        <ixsl:set-property name="services" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- the ldh:service descriptions loaded so far, keyed by service URI (ldh:load-service) -->
        <ixsl:set-property name="yasqe" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
        <ixsl:set-property name="chat" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- the assistant's plans, keyed by card id (client/chat.xsl) -->
        <ixsl:set-property name="chatResults" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- what each executed plan returned, keyed by card id: the next question's "them" -->
        <ixsl:set-property name="chatExecutions" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- what each executed plan reported, keyed by card id: what its turn stores (client/chat.xsl) -->
        <ixsl:set-property name="pending-scrolls" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/> <!-- deferred fragment scrolls awaiting block hydration, keyed by scroll id (ldh:RenderTab/ldh:block-hydrated) -->
        <!-- MUST exist from bootstrap, empty, before any document response fills it: acl:mode() reaches it with
             ixsl:contains(), which THROWS on a missing intermediate segment rather than returning false, and
             Saxon-JS swallows a throw raised inside a match pattern - the rule then silently does not match, with
             no console error. Until this was initialized here, every acl:mode()-guarded PATTERN (click-to-edit on
             XHTML content, the Write-gated dragover/drop rules) was dead between bootstrap and the first
             ldh:SetAclModes, while the same call in a template BODY threw visibly. Empty is the right start: it
             reads as "no modes known yet", which fails closed -->
        <ixsl:set-property name="acl-modes" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
        <!-- raised by ixsl:onbeforeunload below, read by ldh:promise-failure: a rejection arriving after the page started
             leaving is the browser cancelling the page's requests, not a failure to report -->
        <ixsl:set-property name="unloading" select="false()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>

        <!-- create the RDFa editor state container (editor chrome initializes lazily, on the first editable region) -->
        <xsl:call-template name="rdfae:init-state"/>

        <!-- an OAuth login's ID token is no business of the page: the server sets it as a cookie scripts cannot read -->
                <!-- only show first time message for authenticated agents -->
                <xsl:if test="$acl:agent and not(contains(ixsl:get(ixsl:page(), 'cookie'), 'LinkedDataHub.first-time-message'))">
                    <xsl:for-each select="ixsl:page()//body">
                        <xsl:result-document href="?." method="ixsl:append-content">
                            <xsl:call-template name="ldh:FirstTimeMessage"/>
                        </xsl:result-document>
                    </xsl:for-each>
                </xsl:if>
                <!-- initialize navigation (e.g. the left sidebar) -->
                <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')][@data-base]">
                    <xsl:result-document href="?." method="ixsl:append-content">
                        <xsl:call-template name="ldh:DataspaceDrawer"/>
                    </xsl:result-document>
                </xsl:for-each>
                <!-- if the URI is external, set it in the address bar -->
                <xsl:if test="ac:uri()">
                    <xsl:for-each select="id('uri', ixsl:page())">
                        <ixsl:set-property name="value" select="ac:uri()" object="."/>
                    </xsl:for-each>
                </xsl:if>

                <!-- doc URI: proxied target if ?uri= set (keep its query — part of the resource identity), else local request URI (strip display params, keep representation-selecting ones).
                     fragment: always from the OUTER URL (ldh:request-uri()) per RFC 3986 — LDH-built URLs put the fragment outside ?uri= -->
                <xsl:call-template name="ldh:DocumentNavigate">
                    <xsl:with-param name="doc-uri" select="if (ac:uri()) then ac:document-uri(ac:uri()) else ac:absolute-path(ldh:request-uri())"/>
                    <xsl:with-param name="fragment" select="ac:fragment-id(ldh:request-uri())"/>
                    <!-- a proxied page keeps one display parameter of the outer URL: the service whose DESCRIBE it is -->
                    <xsl:with-param name="query-params" select="if (ac:uri()) then (if (exists(ldh:query-params()?service)) then map{ 'service': ldh:query-params()?service } else map{}) else ldh:query-params()"/>
                    <xsl:with-param name="push-state" select="false()"/>
                    <!-- this is the only flow where a server-rendered document body is already in the DOM, so stamp it here rather than have the shared response handler infer it from page state. Not for proxied URIs: ProxyRequestFilter bypasses rendering and returns the local shell, so no body for the external resource was rendered -->
                    <!-- nor for a page signed in by a token alone, whose server render was for nobody -->
                    <xsl:with-param name="server-rendered" select="not(ac:uri()) and empty($ldh:tokenIssuer)"/>
                </xsl:call-template>

                <!-- the header of a page signed in by a token alone shows the token's agent, as the server shows its own -->
                <xsl:if test="exists($ldh:tokenIssuer) and $acl:agent">
                    <xsl:variable name="request" select="map{ 'method': 'GET', 'href': ldh:href(ac:document-uri($acl:agent), map{}), 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                    <ixsl:promise select="ixsl:http-request($request) => ixsl:then(ldh:token-account-menu#1)" on-failure="ldh:promise-failure((), 'client-error', ?)"/>
                </xsl:if>
    </xsl:template>

    <!-- replaces the sign-up controls of a page signed in by a token alone with its agent's account menu. Logging out
         ends the login at this deployment's provider, which ends the token's grant; a token of another provider's is
         only dropped by the page -->
    <xsl:function name="ldh:token-account-menu" ixsl:updating="yes">
        <xsl:param name="response" as="map(*)"/>

        <xsl:if test="$response?status = 200 and $response?body instance of document-node()">
            <xsl:variable name="agent" select="key('resources', $acl:agent, $response?body)" as="element()*"/>
            <xsl:variable name="deployment-issuer" select="$ldh:tokenIssuer = string($ac:contextUri)" as="xs:boolean"/>
            <xsl:for-each select="ixsl:page()//div[contains-token(@class, 'ldh-header-actions')]">
                <xsl:for-each select="div[contains-token(@class, 'ldh-sign-up')]">
                    <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>
                <xsl:result-document href="?." method="ixsl:append-content">
                    <xsl:call-template name="ldh:AccountMenu">
                        <xsl:with-param name="label" select="if (exists($agent)) then ac:label($agent[1]) else string($acl:agent)"/>
                        <xsl:with-param name="agents" select="$agent[1]"/>
                        <xsl:with-param name="logout" select="if ($deployment-issuer) then resolve-uri('oauth2/logout', $ldh:tokenIssuer) else ()"/>
                        <xsl:with-param name="drop-token" select="not($deployment-issuer)"/>
                    </xsl:call-template>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:if>
    </xsl:function>

    <!-- a token session of another provider's ends where the page drops it -->
    <xsl:template match="button[contains-token(@class, 'ldh-token-logout')]" mode="ixsl:onclick">
        <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'LDH_OIDC'), 'logout', [])[current-date() lt xs:date('2000-01-01')]"/>
        <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'location'), 'reload', [])[current-date() lt xs:date('2000-01-01')]"/>
    </xsl:template>

    <!-- TEMPLATES -->

    <!-- CALLBACKS -->

    <xsl:template name="ldh:PopulateBreadcrumb">
        <xsl:param name="container" as="element()"/>
        <xsl:param name="response" as="map(*)"/>
        <xsl:param name="uri" as="xs:anyURI"/>

        <!-- the container is the pills list itself; clear it before the crumbs stream in -->
        <xsl:for-each select="$container">
            <xsl:result-document href="?." method="ixsl:replace-content"/>
        </xsl:for-each>
        <xsl:sequence select="ldh:breadcrumb-resource-response(map{
            'response': $response,
            'container': $container,
            'uri': $uri,
            'leaf': true()
        })"/>
    </xsl:template>

    <xsl:function name="ldh:rdf-document-response" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="fragment" select="$context('fragment')" as="xs:string?"/>
        <xsl:variable name="query-params" select="if (map:contains($context, 'query-params')) then $context('query-params') else map{}" as="map(xs:string, xs:string*)"/>
        <xsl:variable name="refresh-content" select="$context('refresh-content')" as="xs:boolean?"/>
        <xsl:variable name="server-rendered" select="$context('server-rendered')" as="xs:boolean?"/>

        <xsl:for-each select="$response">
            <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>

            <!-- extract acl:mode from the response Link headers here because this template is called after every document load (also the initial load) and has access to ?headers -->
            <!-- for proxied documents these are the *remote* node's modes, forwarded by ProxyRequestFilter -->
            <xsl:variable name="acl-modes" select="ldh:link-targets(?headers?link, '&acl;mode')" as="xs:anyURI*"/>
            <!-- set LinkedDataHub.acl-modes flags which are later used by the acl:mode function; re-synced per pane by ldh:ActivateTab -->
            <xsl:call-template name="ldh:SetAclModes">
                <xsl:with-param name="acl-modes" select="$acl-modes"/>
            </xsl:call-template>

            <xsl:variable name="etag" select="?headers?etag" as="xs:string?"/>
            <!-- the pane records the status of the response it shows, which is what tells a tab switch whether the pane
                 holds its document (ldh:document-loaded) - an error is rendered into a pane too -->
            <xsl:variable name="status" select="?status" as="xs:double"/>

            <xsl:choose>
                <!-- both shapes a document can answer in take this path: ldh:DocumentBody and ldh:TabPanel match srx:sparql as
                     well as rdf:RDF, and everything between here and them dispatches on the document element rather than
                     assuming one. The RDF-only steps inside guard themselves - a result set has no diff, no object metadata,
                     no blocks and no canvas -->
                <xsl:when test="?status = 200 and ?media-type = ('application/rdf+xml', 'application/sparql-results+xml')">
                    <!-- store external SPARQL endpoint from Link header, same pattern as acl:mode above -->
                    <xsl:variable name="endpoint" select="ldh:link-targets(?headers?link, '&sd;endpoint')[1]" as="xs:anyURI?"/>
                    <xsl:if test="$endpoint">
                        <ixsl:set-property name="endpoint" select="$endpoint" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
                    </xsl:if>
                    <!-- the property functions that endpoint supports, one Link each beside it: the search asks a text index where
                         they name one. Read here, with the endpoint, and stamped on the pane the same way -->
                    <xsl:variable name="property-features" select="ldh:link-targets(?headers?link, '&sd;propertyFeature')" as="xs:anyURI*"/>
                    <!-- the dataset that endpoint serves, whose VoID description counts its instances per class: the class list
                         ranks by it, and counts live where a store links none. Stamped on the pane with the property functions -->
                    <xsl:variable name="void-dataset" select="ldh:link-targets(?headers?link, '&void;inDataset')[1]" as="xs:anyURI?"/>
                    <!-- store application URI from Link header -->
                    <xsl:variable name="application" select="ldh:link-targets(?headers?link, '&lds;dataspace')[1]" as="xs:anyURI?"/>
                    <xsl:if test="$application">
                        <ixsl:set-property name="application" select="$application" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
                    </xsl:if>
                    <!-- store the dataspace's ontology from the Link header, the vocabulary its domain data is described in; blank
                         when absent (a proxied document advertises none), so the assistant does not hand a plan the previous document's -->
                    <xsl:variable name="ontology" select="ldh:link-targets(?headers?link, '&lds;ontology')[1]" as="xs:anyURI?"/>
                    <ixsl:set-property name="ontology" select="($ontology, '')[1]" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
                    <!-- store TimeMap URI from Link header (present when the document is versioned); blank it when absent so non-versioned documents don't show the History link -->
                    <xsl:variable name="timemap" select="ldh:link-targets(?headers?link, 'rel=&quot;timemap&quot;')[1]" as="xs:anyURI?"/>
                    <ixsl:set-property name="timemap" select="($timemap, '')[1]" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
                    <xsl:for-each select="?body">
                        <xsl:variable name="results" select="." as="document-node()"/>
                        <!-- ?diff= view: render the union of both versions' descriptions, with the one-sided triple keys classifying added/removed content -->
                        <xsl:variable name="diff-results" select="if ($context('diff-response')?status = 200 and $context('diff-response')?media-type = 'application/rdf+xml') then $context('diff-response')?body else ()" as="document-node()?"/>
                        <xsl:variable name="result-triples" select="if (exists($diff-results)) then ldh:triples-map($results, false()) else map{}" as="map(xs:string, element())"/>
                        <xsl:variable name="diff-triples" select="if (exists($diff-results)) then ldh:triples-map($diff-results, false()) else map{}" as="map(xs:string, element())"/>
                        <xsl:variable name="diff-added-keys" select="map:keys($result-triples)[not(map:contains($diff-triples, .))]" as="xs:string*"/>
                        <xsl:variable name="diff-removed-keys" select="map:keys($diff-triples)[not(map:contains($result-triples, .))]" as="xs:string*"/>
                        <xsl:variable name="render-results" select="if (exists($diff-results)) then ldh:diff-union($results, $diff-results, $diff-removed-keys) else $results" as="document-node()"/>
                        <!-- the state the document's own canvases keep starts afresh -->
                        <ixsl:set-property name="{'`' || $doc-uri || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
                        <!-- store ETag header value under window.LinkedDataHub.etags[$doc-uri]. Not a memento's: its tag is
                             the commit SHA, which validates no write to the live document filed under the same key - a restore
                             started from a ?version= view quoted it and was refused 412 -->
                        <xsl:if test="not(map:contains($query-params, 'version'))">
                            <xsl:sequence select="ldh:set-document-etag($doc-uri, $etag)"/>
                        </xsl:if>

                        <xsl:variable name="pane" select="ldh:document-pane($doc-uri)" as="element()?"/>
                        <xsl:variable name="mode" select="ac:mode($results)" as="xs:anyURI"/>
                        <xsl:variable name="tab-body-id" select="'ldh-pane-' || ac:uuid()" as="xs:string"/>
                        <xsl:variable name="tab-base" select="if ($application) then resolve-uri('/', lds:origin($doc-uri)) else ()" as="xs:anyURI?"/>

                        <!-- set document title from RDF; look up by the resource URI (with fragment) since SKOS Concepts etc. live at doc/#frag -->
                        <xsl:variable name="resource-uri" select="xs:anyURI($doc-uri || (if ($fragment) then '#' || $fragment else ''))" as="xs:anyURI"/>
                        <!-- an answer that names no resource by its address (a DESCRIBE on a service's endpoint) is labelled by the one resource it describes, if it describes one -->
                        <xsl:variable name="described" select="$results/rdf:RDF/rdf:Description[@rdf:about][not(@rdf:about = preceding-sibling::rdf:Description/@rdf:about)]" as="element()*"/>
                        <xsl:variable name="label" select="if (exists(key('resources', $resource-uri, $results))) then ac:label(key('resources', $resource-uri, $results)) else if (count($described) = 1) then ac:label($described) else string($resource-uri)" as="xs:string"/>

                        <!-- align title and URL with the mode detected from the RDF document -->
                        <xsl:call-template name="ldh:SetDocumentState">
                            <xsl:with-param name="doc-uri" select="$doc-uri"/>
                            <xsl:with-param name="fragment" select="$fragment"/>
                            <xsl:with-param name="query-params" select="$query-params"/>
                            <xsl:with-param name="mode" select="$mode"/>
                            <xsl:with-param name="label" select="$label"/>
                        </xsl:call-template>

                        <!-- reuse exact-match pane, or same-origin pane (avoids accumulating panes for the same dataspace) -->
                        <xsl:variable name="reuse-pane" select="($pane, id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][./div[contains-token(@class, 'document-body')][starts-with(@about, lds:origin($doc-uri))]])[1]" as="element()?"/>
                        <xsl:variable name="effective-pane-id" select="if ($reuse-pane) then $reuse-pane/@id else $tab-body-id" as="xs:string"/>

                        <!-- external-only, new pane only: add tab bar item and hide local pane -->
                        <xsl:if test="not(starts-with($doc-uri, lds:origin(ldh:request-uri()))) and not($reuse-pane)">
                            <xsl:call-template name="ldh:AddDataspaceTab">
                                <xsl:with-param name="doc-uri" select="$doc-uri"/>
                                <xsl:with-param name="fragment" select="$fragment"/>
                                <xsl:with-param name="label" select="$label"/>
                                <xsl:with-param name="mode" select="$mode"/>
                            </xsl:call-template>

                            <!-- is-active is the whole visibility contract (ldh.css owns display) -->
                            <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][./div[contains-token(@class, 'document-body')][ldh:is-local(@about)]]">
                                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
                            </xsl:for-each>
                        </xsl:if>

                        <xsl:choose>
                            <!-- pane exists: replace document-body content, leave sidebar intact -->
                            <xsl:when test="$reuse-pane">
                                <xsl:variable name="old-about" select="string($reuse-pane/div[contains-token(@class, 'document-body')]/@about)" as="xs:string"/>

                                <!-- on the initial load the server already rendered this body: keep it instead of re-rendering over it. The client SEF carries no package stylesheet imports (SEF is generated at build time), so re-rendering silently drops every rule a package stylesheet contributed to the server's rendering. ldh:RenderTab below still runs, so the content-block factories populate the pane as usual -->
                                <!-- unless the page was opened from a service that describes what it names (the service display parameter): the
                                     server knows no service, so its links go to documents, and the client draws them again -->
                                <xsl:if test="not($server-rendered and $old-about = string($doc-uri) and empty($context('service')))">
                                    <xsl:for-each select="$reuse-pane/div[contains-token(@class, 'document-body')]">
                                        <xsl:result-document href="?." method="ixsl:replace-element">
                                            <xsl:apply-templates select="$render-results/*" mode="ldh:DocumentBody">
                                                <xsl:with-param name="mode" select="$mode"/>
                                                <xsl:with-param name="about" select="$doc-uri"/>
                                                <xsl:with-param name="service" select="$context('service')" tunnel="yes"/>
                                                <xsl:with-param name="object-metadata" select="$context('object-metadata')" tunnel="yes"/>
                                                <xsl:with-param name="property-metadata" select="$context('property-metadata')" tunnel="yes"/>
                                                <xsl:with-param name="diff-added-keys" select="$diff-added-keys" tunnel="yes"/>
                                                <xsl:with-param name="diff-removed-keys" select="$diff-removed-keys" tunnel="yes"/>
                                            </xsl:apply-templates>
                                        </xsl:result-document>
                                    </xsl:for-each>
                                </xsl:if>

                                <!-- re-stamp the pane's modes: acl:mode is per-document, and the reused pane now shows a different document -
                                     as is the document layout, which the same navigation is free to change -->
                                <xsl:for-each select="$reuse-pane">
                                    <ixsl:set-attribute name="data-acl-modes" select="string-join($acl-modes, ' ')" object="."/>
                                    <ixsl:set-attribute name="data-mode" select="string($mode)" object="."/>
                                    <!-- the server-rendered pane learns its endpoint's property functions here, from the response that
                                         the client fetched for it: the server stamps the endpoint alone -->
                                    <ixsl:set-attribute name="data-property-features" select="string-join($property-features, ' ')" object="."/>
                                    <xsl:choose>
                                        <xsl:when test="$void-dataset">
                                            <ixsl:set-attribute name="data-void-dataset" select="string($void-dataset)" object="."/>
                                        </xsl:when>
                                        <xsl:otherwise>
                                            <ixsl:remove-attribute name="data-void-dataset" object="."/>
                                        </xsl:otherwise>
                                    </xsl:choose>
                                </xsl:for-each>

                                <!-- sync the corresponding tab <li> to the new doc URI; data-uri keys downstream lookups -->
                                <xsl:if test="string($doc-uri) ne $old-about">
                                    <xsl:for-each select="id('tab-bar-list', ixsl:page())/li[ixsl:get(., 'dataset.uri') = $old-about]">
                                        <ixsl:set-attribute name="data-uri" select="string($doc-uri)" object="."/>
                                        <xsl:for-each select="a">
                                            <ixsl:set-attribute name="href" select="string(ldh:href($doc-uri, ldh:build-query($mode), $fragment))" object="."/>
                                            <ixsl:set-attribute name="title" select="string($resource-uri)" object="."/>
                                            <xsl:result-document href="?." method="ixsl:replace-content">
                                                <xsl:value-of select="$label"/>
                                            </xsl:result-document>
                                        </xsl:for-each>
                                    </xsl:for-each>
                                </xsl:if>
                            </xsl:when>
                            <!-- no pane: create one with sidebar -->
                            <xsl:otherwise>
                                <xsl:variable name="tab-body" as="element()">
                                    <!-- inert class: ldh:ActivateTab (called from ldh:RenderTab below) is the single source of truth for the 'is-active' token. Defaulting to 'ldh-pane is-active' here would briefly leave two panes active (this one + the currently-active local one) and crash lds:base()/sd:endpoint() in any code that runs between append and ActivateTab (e.g. ldh:DataspaceDrawer). -->
                                    <xsl:apply-templates select="$render-results/*" mode="ldh:TabPanel">
                                        <xsl:with-param name="id" select="$tab-body-id"/>
                                        <xsl:with-param name="class" select="'ldh-pane'"/>
                                        <xsl:with-param name="mode" select="$mode"/>
                                        <xsl:with-param name="base" select="$tab-base"/>
                                        <xsl:with-param name="endpoint" select="$endpoint"/>
                                        <xsl:with-param name="property-features" select="$property-features"/>
                                        <xsl:with-param name="void-dataset" select="$void-dataset"/>
                                        <xsl:with-param name="application" select="$application"/>
                                        <xsl:with-param name="acl-modes" select="$acl-modes"/>
                                        <xsl:with-param name="about" select="$doc-uri"/>
                                        <xsl:with-param name="service" select="$context('service')" tunnel="yes"/>
                                        <xsl:with-param name="object-metadata" select="$context('object-metadata')" tunnel="yes"/>
                                        <xsl:with-param name="property-metadata" select="$context('property-metadata')" tunnel="yes"/>
                                        <xsl:with-param name="diff-added-keys" select="$diff-added-keys" tunnel="yes"/>
                                        <xsl:with-param name="diff-removed-keys" select="$diff-removed-keys" tunnel="yes"/>
                                    </xsl:apply-templates>
                                </xsl:variable>

                                <xsl:result-document href="#tab-content" method="ixsl:append-content">
                                    <xsl:sequence select="$tab-body"/>
                                </xsl:result-document>

                                <!-- populate sidebar for newly created pane -->
                                <xsl:if test="$tab-base">
                                    <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][last()]">
                                        <xsl:result-document href="?." method="ixsl:append-content">
                                            <xsl:call-template name="ldh:DataspaceDrawer">
                                                <xsl:with-param name="base" select="$tab-base"/>
                                            </xsl:call-template>
                                        </xsl:result-document>
                                    </xsl:for-each>
                                </xsl:if>
                            </xsl:otherwise>
                        </xsl:choose>

                        <ixsl:set-attribute name="data-status" select="string($status)" object="id($effective-pane-id, ixsl:page())"/>

                        <!-- a write that added blocks takes the reader to the first of them (ldh:DocumentNavigate's $known-blocks):
                             the document's rdf:_N members in order, less the ones the page already showed. Only the scroll
                             gets it - the address stays the document's, as the reader did not navigate to the block.
                             A block placing a chat is not one: the blocks noted when its first question was asked predate the chat
                             block that question writes, and that block is where the reader already is, not what the plan wrote.
                             The whole path is parenthesized before [1]: unparenthesized, [1] applies per member and every new
                             block comes back, which the zero-or-one variable refuses - the reload stopped there, the body
                             drawn but no breadcrumb, no scroll and the chat card never finished -->
                        <xsl:variable name="new-block" as="xs:anyURI?">
                            <xsl:if test="map:contains($context, 'known-blocks') and not($fragment)">
                                <xsl:variable name="members" as="element()*">
                                    <xsl:perform-sort select="key('resources', $doc-uri, $results)/*[namespace-uri() = '&rdf;'][starts-with(local-name(), '_')][@rdf:resource]">
                                        <xsl:sort select="xs:integer(substring-after(local-name(), '_'))"/>
                                    </xsl:perform-sort>
                                </xsl:variable>
                                <xsl:sequence select="($members/xs:anyURI(@rdf:resource)[not(. = array:flatten($context('known-blocks')))][not(key('resources', key('resources', ., $results)/rdf:value/@rdf:resource, $results)/rdf:type/@rdf:resource = '&ldh;Chat')])[1]"/>
                            </xsl:if>
                        </xsl:variable>

                        <xsl:call-template name="ldh:RenderTab">
                            <xsl:with-param name="pane-id" select="$effective-pane-id"/>
                            <xsl:with-param name="doc-uri" select="$doc-uri"/>
                            <xsl:with-param name="fragment" select="($fragment, $new-block[starts-with(., $doc-uri || '#')]!substring-after(., '#'))[1]"/>
                            <xsl:with-param name="mode" select="$mode"/>
                            <xsl:with-param name="response" select="$response"/>
                            <xsl:with-param name="refresh-content" select="$refresh-content"/>
                        </xsl:call-template>

                        <!-- a ?diff= whose compared version could not be read renders this version alone, which would read as nothing having changed -->
                        <xsl:if test="map:contains($context, 'diff-response') and empty($diff-results)">
                            <xsl:sequence select="ldh:render-failure(id($effective-pane-id, ixsl:page())/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')], 'version-not-read', ldh:http-error-key($context('diff-response')), ldh:response-detail($context('diff-response')))"/>
                        </xsl:if>

                        <!-- the canvases to initialize are the rendered document's own, so the lookups search the pane it
                             was rendered into and not the page: every open tab lives on the page, and a search of the whole
                             of it drew each newly loaded document as a table into every other tab's chart canvas and created
                             a second map in every other tab's map canvas (measured 2026-09-28 with three dataspace tabs) -->
                        <xsl:variable name="rendered-pane" select="id($effective-pane-id, ixsl:page())" as="element()"/>

                        <!-- the document's canvases - a map, a chart, a 3D graph, whichever its mode rendered - drawn from it,
                             their state kept with the document's -->
                        <xsl:if test="not(ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $doc-uri || '`'))">
                            <ixsl:set-property name="{'`' || $doc-uri || '`'}" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.contents')"/>
                        </xsl:if>
                        <xsl:apply-templates select="key('elements-by-class', $ldh:canvas-classes?*, $rendered-pane)" mode="ldh:InitCanvas">
                            <xsl:with-param name="results" select="$results" tunnel="yes"/>
                            <xsl:with-param name="cache" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.contents'), '`' || $doc-uri || '`')" tunnel="yes"/>
                            <xsl:with-param name="object-metadata" select="$context('object-metadata')" tunnel="yes"/>
                        </xsl:apply-templates>
                    </xsl:for-each>
                </xsl:when>
                <!-- an external document whose RDF could not be retrieved is a page for people: open it as a target="_blank"
                     link would, and leave the address bar, history and tab bar on the current document. That is any error but
                     the ones a reader can act on here (401/403 render the login and access request; a 429 that outlasted
                     ldh:handle-response's retries is this platform's own rate limit, not the origin's): the proxy answers 405
                     when the Linked Data proxy is disabled and 406 for an HTML page carrying no JSON-LD, and relays the
                     origin's own error, e.g. a 500 from a site that fails on an RDF Accept but serves the page to a browser.
                     Opened without the user activation of a click (it expired during the request, or the page loaded with
                     ?uri= in the address bar) the popup is blocked, and the window navigates there itself.
                     Only an http(s) document is opened: ?uri= is anyone's to set, and a javascript: URL opened here would run
                     in this origin. Any other scheme renders its error in the pane -->
                <xsl:when test="?status ge 400 and not(?status = (401, 403, 429)) and matches($doc-uri, '^https?://') and not(starts-with($doc-uri, lds:origin(ldh:request-uri())))">
                    <xsl:variable name="href" select="$doc-uri || (if ($fragment) then '#' || $fragment else '')" as="xs:string"/>
                    <!-- ldh:DocumentNavigate pushed an entry for this document before requesting it, and pointed the address bar
                         and the active pane at it: the entry that stands for it is the one to step back from, not to leave behind -->
                    <xsl:variable name="state" select="ixsl:get(ixsl:window(), 'history.state')"/>
                    <xsl:variable name="pushed" select="exists($state) and map:contains($state, 'href') and map:get(ldh:parse-href(xs:anyURI(map:get($state, 'href'))), 'doc-uri') = $doc-uri" as="xs:boolean"/>
                    <xsl:variable name="window" select="ixsl:call(ixsl:window(), 'open', [ $href, '_blank' ])" as="item()?"/>
                    <xsl:choose>
                        <xsl:when test="exists($window)">
                            <!-- what rel="noopener" does for a link: the external page gets no handle on this one -->
                            <ixsl:set-property name="opener" select="()" object="$window"/>
                            <!-- back to the document being read: its popstate switches to the tab it is still open in -->
                            <xsl:if test="$pushed">
                                <xsl:sequence select="ixsl:call(ixsl:window(), 'history.back', [])[current-date() lt xs:date('2000-01-01')]"/>
                            </xsl:if>
                        </xsl:when>
                        <!-- replacing the entry: one that stayed would fail again on Back and send the reader straight out again -->
                        <xsl:otherwise>
                            <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'location'), if ($pushed) then 'replace' else 'assign', [ $href ])[current-date() lt xs:date('2000-01-01')]"/>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:when>
                <xsl:otherwise>
                    <!-- LDH error responses arrive as http:Response RDF; non-LDH errors (e.g. 401 JSON from an external API) carry no RDF body, so synthesize a matching http:Response so the same render path can show the error -->
                    <xsl:variable name="results" as="document-node()">
                        <xsl:choose>
                            <xsl:when test="?media-type = 'application/rdf+xml' and exists(?body)">
                                <xsl:sequence select="?body"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:variable name="status-resource" select="key('status-by-code', xs:integer(?status), document(resolve-uri('static/com/atomgraph/linkeddatahub/xsl/http-statusCodes.rdf', $lds:origin)))" as="element()?"/>
                                <xsl:document>
                                    <rdf:RDF>
                                        <rdf:Description rdf:nodeID="error">
                                            <rdf:type rdf:resource="&http;Response"/>
                                            <http:statusCodeValue rdf:datatype="&xsd;int"><xsl:value-of select="?status"/></http:statusCodeValue>
                                            <xsl:if test="?message">
                                                <http:reasonPhrase><xsl:value-of select="?message"/></http:reasonPhrase>
                                                <dct:title><xsl:value-of select="?message"/></dct:title>
                                            </xsl:if>
                                            <xsl:if test="$status-resource">
                                                <http:sc rdf:resource="{resolve-uri($status-resource/@rdf:about, base-uri($status-resource))}"/>
                                            </xsl:if>
                                        </rdf:Description>
                                    </rdf:RDF>
                                </xsl:document>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:variable>

                    <xsl:variable name="mode" select="xs:anyURI('&ac;ReadMode')" as="xs:anyURI"/>
                    <xsl:variable name="pane" select="ldh:document-pane($doc-uri)" as="element()?"/>
                    <xsl:variable name="tab-body-id" select="'ldh-pane-' || ac:uuid()" as="xs:string"/>
                    <xsl:variable name="effective-pane-id" select="if ($pane) then $pane/@id else $tab-body-id" as="xs:string"/>
                    <xsl:variable name="label" select="concat('HTTP ', ?status, if (?message) then ' ' || ?message else '')" as="xs:string"/>

                    <xsl:call-template name="ldh:SetDocumentState">
                        <xsl:with-param name="doc-uri" select="$doc-uri"/>
                        <xsl:with-param name="fragment" select="$fragment"/>
                        <xsl:with-param name="query-params" select="$query-params"/>
                        <xsl:with-param name="mode" select="$mode"/>
                        <xsl:with-param name="label" select="$label"/>
                    </xsl:call-template>

                    <!-- external-only, new pane only: add tab bar item and hide local panes (mirrors the 200/RDF success path) -->
                    <xsl:if test="not(starts-with($doc-uri, lds:origin(ldh:request-uri()))) and not($pane)">
                        <xsl:call-template name="ldh:AddDataspaceTab">
                            <xsl:with-param name="doc-uri" select="$doc-uri"/>
                            <xsl:with-param name="fragment" select="$fragment"/>
                            <xsl:with-param name="label" select="$label"/>
                            <xsl:with-param name="mode" select="$mode"/>
                            <xsl:with-param name="error" select="true()"/>
                        </xsl:call-template>

                        <!-- is-active is the whole visibility contract (ldh.css owns display) -->
                        <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][./div[contains-token(@class, 'document-body')][ldh:is-local(@about)]]">
                            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
                        </xsl:for-each>
                    </xsl:if>

                    <xsl:choose>
                        <xsl:when test="$pane">
                            <xsl:for-each select="$pane/div[contains-token(@class, 'document-body')]">
                                <xsl:result-document href="?." method="ixsl:replace-element">
                                    <xsl:apply-templates select="$results/rdf:RDF" mode="ldh:DocumentBody">
                                        <xsl:with-param name="mode" select="$mode"/>
                                        <xsl:with-param name="about" select="$doc-uri"/>
                                    </xsl:apply-templates>
                                </xsl:result-document>
                            </xsl:for-each>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:variable name="tab-body" as="element()">
                                <xsl:apply-templates select="$results/rdf:RDF" mode="ldh:TabPanel">
                                    <xsl:with-param name="id" select="$tab-body-id"/>
                                    <xsl:with-param name="class" select="'ldh-pane'"/>
                                    <xsl:with-param name="mode" select="$mode"/>
                                    <xsl:with-param name="about" select="$doc-uri"/>
                                </xsl:apply-templates>
                            </xsl:variable>
                            <xsl:result-document href="#tab-content" method="ixsl:append-content">
                                <xsl:sequence select="$tab-body"/>
                            </xsl:result-document>
                        </xsl:otherwise>
                    </xsl:choose>

                    <ixsl:set-attribute name="data-status" select="string($status)" object="id($effective-pane-id, ixsl:page())"/>

                    <xsl:call-template name="ldh:RenderTab">
                        <xsl:with-param name="pane-id" select="$effective-pane-id"/>
                        <xsl:with-param name="doc-uri" select="$doc-uri"/>
                        <xsl:with-param name="fragment" select="$fragment"/>
                        <xsl:with-param name="mode" select="$mode"/>
                        <xsl:with-param name="response" select="$response"/>
                        <xsl:with-param name="refresh-content" select="$refresh-content"/>
                    </xsl:call-template>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <!-- TAB MANAGEMENT TEMPLATES -->

    <!-- Create a new tab for an external URI and render its content into #external-pane -->
    <xsl:template name="ldh:AddDataspaceTab">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="label" as="xs:string"/>
        <xsl:param name="mode" as="xs:anyURI"/>
        <xsl:param name="error" select="false()" as="xs:boolean"/>

        <!-- append the new tab <li> to the tab bar; data-uri keys lookups (document scope), @href round-trips the fragment for the user -->
        <xsl:result-document href="#tab-bar-list" method="ixsl:append-content">
            <li data-uri="{$doc-uri}">
                <a class="ldh-tab" href="{ldh:href($doc-uri, ldh:build-query($mode), $fragment)}" title="{$doc-uri}{if ($fragment) then '#' || $fragment else ''}">
                    <xsl:if test="$error">
                        <span class="msi sm" aria-hidden="true">warning</span>
                        <xsl:text> </xsl:text>
                    </xsl:if>
                    <xsl:value-of select="$label"/>
                </a>
                <!-- a SIBLING of the anchor, never nested: a button inside an anchor is invalid HTML (§17b) -->
                <button type="button" class="tab-close" aria-label="{ac:label(key('resources', 'close', ldh:translations()))}"><span class="msi">close</span></button>
            </li>
        </xsl:result-document>

        <!-- the tab bar's visibility and the chrome offset derive from the tab count (ldh.css :has rules) -->
    </xsl:template>

    <!-- activate an existing tab; matches pane by @about = $doc-uri (document scope, no fragment) -->
    <xsl:template match="ul[@id = 'tab-bar-list']/li" mode="ldh:ActivateTab">
        <xsl:param name="doc-uri" select="xs:anyURI(ixsl:get(., 'dataset.uri'))" as="xs:anyURI"/>

        <!-- deactivate all tab <li>s (the state rides the li so the underline spans the close button; aria-current rides the anchor) -->
        <xsl:for-each select="id('tab-bar-list', ixsl:page())/li">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
            <xsl:for-each select="a">
                <ixsl:remove-attribute name="aria-current"/>
            </xsl:for-each>
        </xsl:for-each>
        <!-- activate this tab <li> -->
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', true())"/>
        <xsl:for-each select="a">
            <ixsl:set-attribute name="aria-current" select="'page'"/>
        </xsl:for-each>

        <!-- deactivate all tab panes; is-active is the whole visibility contract (ldh.css owns display) -->
        <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
        </xsl:for-each>
        <!-- activate the tab pane -->
        <xsl:for-each select="ldh:document-pane($doc-uri)">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', true())"/>

            <!-- sync acl:mode() to this pane's data-acl-modes (stamped from its document's Link header); the window flags otherwise go stale on fetch-less tab switches between panes -->
            <xsl:call-template name="ldh:SetAclModes">
                <xsl:with-param name="acl-modes" select="if (ixsl:contains(., 'dataset.aclModes')) then (for $mode in tokenize(ixsl:get(., 'dataset.aclModes'), ' ')[.] return xs:anyURI($mode)) else ()"/>
            </xsl:call-template>

            <!-- adopt the singleton editor toolbar into this pane's editor-bar when the pane is in editing mode (fetch-less switches don't re-render regions, so form.xsl's region-init adoption never fires here) -->
            <xsl:if test=".//div[contains-token(@class, 'rdfa-editor-content')] and exists(id('edit-toolbar', ixsl:page()))">
                <xsl:for-each select="rdfae:toolbar-host()[not(descendant::*[@id = 'edit-toolbar'])]">
                    <xsl:sequence select="ixsl:call(., 'appendChild', [ id('edit-toolbar', ixsl:page()) ])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>
            </xsl:if>
        </xsl:for-each>
    </xsl:template>

    <!-- set the LinkedDataHub.acl-modes flags read by acl:mode(); called on document load (from the response Link headers) and on tab activation (from the pane's data-acl-modes) -->
    <xsl:template name="ldh:SetAclModes">
        <xsl:param name="acl-modes" as="xs:anyURI*"/>

        <ixsl:set-property name="acl-modes" select="ldh:new-object()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
        <xsl:if test="$acl-modes = '&acl;Read'">
            <ixsl:set-property name="read" select="true()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.acl-modes')"/>
        </xsl:if>
        <xsl:if test="$acl-modes = '&acl;Append'">
            <ixsl:set-property name="append" select="true()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.acl-modes')"/>
        </xsl:if>
        <xsl:if test="$acl-modes = '&acl;Write'">
            <ixsl:set-property name="write" select="true()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.acl-modes')"/>
        </xsl:if>
        <xsl:if test="$acl-modes = '&acl;Control'">
            <ixsl:set-property name="control" select="true()" object="ixsl:get(ixsl:window(), 'LinkedDataHub.acl-modes')"/>
        </xsl:if>
    </xsl:template>

    <!-- render RDF results into a tab pane identified by @about = $doc-uri -->
    <!-- works for both local (#content-body) and external panes -->
    <xsl:template name="ldh:RenderTab">
        <xsl:param name="pane-id" as="xs:string"/>
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="tab-list-item" select="id('tab-bar-list', ixsl:page())/li[ixsl:get(., 'dataset.uri') = $doc-uri]" as="element()?"/>
        <xsl:param name="mode" as="xs:anyURI"/>
        <xsl:param name="response" as="map(*)"/>
        <xsl:param name="refresh-content" select="()" as="xs:boolean?"/>

        <!-- activate tab list item, or show pane directly for local docs (no tab bar item) -->
        <xsl:choose>
            <xsl:when test="$tab-list-item">
                <xsl:apply-templates select="$tab-list-item" mode="ldh:ActivateTab"/>
            </xsl:when>
            <xsl:otherwise>
                <!-- is-active is the whole visibility contract (ldh.css owns display) -->
                <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')]">
                    <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
                </xsl:for-each>
                <xsl:for-each select="id($pane-id, ixsl:page())">
                    <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', true())"/>
                </xsl:for-each>
            </xsl:otherwise>
        </xsl:choose>

        <!-- update sidebar against the now-active pane (sd:endpoint() reads its data-endpoint) -->
        <xsl:call-template name="ldh:NavigationUpdate">
            <xsl:with-param name="href" select="ldh:href($doc-uri, ldh:build-query($mode), $fragment)"/>
        </xsl:call-template>

        <!-- fire factories for top-level content blocks in the rendered pane -->
        <xsl:variable name="content-body" select="id($pane-id, ixsl:page())/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()?"/>
        <xsl:variable name="factories" as="(function(item()?) as item()*)*">
            <xsl:for-each select="$content-body/div">
                <xsl:apply-templates select="." mode="ldh:RenderRow">
                    <xsl:with-param name="refresh-content" select="$refresh-content"/>
                </xsl:apply-templates>
            </xsl:for-each>
        </xsl:variable>
        <xsl:choose>
            <!-- a fragment scroll cannot run until the blocks hydrate (their async loads shift the layout under it): chain each factory so ldh:block-hydrated counts them down and scrolls on the last one -->
            <xsl:when test="$fragment and exists($factories)">
                <xsl:variable name="scroll-id" select="ac:uuid()" as="xs:string"/>
                <ixsl:set-property name="{'`' || $scroll-id || '`'}" select="count($factories)" object="ixsl:get(ixsl:window(), 'LinkedDataHub.pending-scrolls')"/>
                <xsl:for-each select="$factories">
                    <xsl:variable name="factory" select="."/>
                    <ixsl:promise select="$factory(()) => ixsl:then(ldh:block-hydrated($scroll-id, $doc-uri, $fragment, ?))" on-failure="ldh:block-hydration-failure($content-body, $scroll-id, $doc-uri, $fragment, ?)"/>
                </xsl:for-each>
            </xsl:when>
            <xsl:otherwise>
                <xsl:for-each select="$factories">
                    <xsl:variable name="factory" select="."/>
                    <ixsl:promise select="$factory(())" on-failure="ldh:block-load-failure($content-body, ?)"/>
                </xsl:for-each>
            </xsl:otherwise>
        </xsl:choose>

        <!-- ac:ActionBar always renders the .ldh-bc pills list inside ac:ActionBarMain -->
        <xsl:variable name="pane-breadcrumb-nav" select="id($pane-id, ixsl:page())//*[contains-token(@class, 'ldh-bc')]" as="element()?"/>
        <xsl:if test="$pane-breadcrumb-nav">
            <xsl:call-template name="ldh:PopulateBreadcrumb">
                <xsl:with-param name="container" select="$pane-breadcrumb-nav"/>
                <xsl:with-param name="response" select="$response"/>
                <xsl:with-param name="uri" select="$doc-uri"/>
            </xsl:call-template>
        </xsl:if>

        <!-- with content blocks pending, the fragment scroll is deferred to ldh:block-hydrated (chained above); otherwise scroll now -->
        <xsl:if test="not($fragment and exists($factories))">
            <xsl:call-template name="ldh:ScrollToFragment">
                <xsl:with-param name="doc-uri" select="$doc-uri"/>
                <xsl:with-param name="fragment" select="$fragment"/>
            </xsl:call-template>
        </xsl:if>

    </xsl:template>

    <!-- scroll to the fragment-targeted element if present, otherwise to top -->
    <xsl:template name="ldh:ScrollToFragment">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>

        <xsl:variable name="resource-uri" select="xs:anyURI($doc-uri || (if ($fragment) then '#' || $fragment else ''))" as="xs:anyURI"/>
        <xsl:variable name="active-pane" select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]" as="element()*"/>
        <!-- look up the rendered RDFa resource container in the active pane via @about; sidesteps the multi-pane @id uniqueness constraint (two panes may both render a resource at the same fragment). Fall back to @id for fragments no RDFa container carries (e.g. anchors authored inside XHTML content) -->
        <xsl:variable name="scroll-target" as="element()?" select="if ($fragment) then ($active-pane//*[@about = $resource-uri], $active-pane//*[@id = $fragment])[1] else ()"/>
        <xsl:choose>
            <xsl:when test="exists($scroll-target)">
                <xsl:sequence select="ixsl:call($scroll-target, 'scrollIntoView', [])[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ixsl:call(ixsl:window(), 'scrollTo', [ 0, 0 ])[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- counts down one hydrated block for the deferred fragment scroll (LinkedDataHub.pending-scrolls); the last block triggers the scroll, unless the user has switched to another document's pane meanwhile -->
    <xsl:function name="ldh:block-hydrated" ixsl:updating="yes">
        <xsl:param name="scroll-id" as="xs:string"/>
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string"/>
        <xsl:param name="context" as="item()*"/> <!-- resolved factory chain value, unused -->

        <xsl:if test="ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub.pending-scrolls'), '`' || $scroll-id || '`')">
            <xsl:variable name="pending" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub.pending-scrolls'), '`' || $scroll-id || '`')" as="xs:double"/>
            <xsl:choose>
                <xsl:when test="$pending gt 1">
                    <ixsl:set-property name="{'`' || $scroll-id || '`'}" select="$pending - 1" object="ixsl:get(ixsl:window(), 'LinkedDataHub.pending-scrolls')"/>
                </xsl:when>
                <xsl:otherwise>
                    <ixsl:remove-property name="{'`' || $scroll-id || '`'}" object="ixsl:get(ixsl:window(), 'LinkedDataHub.pending-scrolls')"/>
                    <xsl:if test="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'document-body')]/@about = $doc-uri">
                        <xsl:call-template name="ldh:ScrollToFragment">
                            <xsl:with-param name="doc-uri" select="$doc-uri"/>
                            <xsl:with-param name="fragment" select="$fragment"/>
                        </xsl:call-template>
                    </xsl:if>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:if>
    </xsl:function>

    <!-- reports a content block's failed load in its pane. A pane that has left the page was replaced by a later
         navigation, which superseded the load: the chain ran on against a detached block and failed there, and that is
         nothing to report - no host, so ldh:promise-failure only resets the cursor and the busy regions. Checked when the
         failure arrives, not when the load starts -->
    <xsl:function name="ldh:block-load-failure" ixsl:updating="yes">
        <xsl:param name="host" as="element()?"/> <!-- the pane's content body -->
        <xsl:param name="error" as="map(*)"/>

        <xsl:sequence select="ldh:promise-failure($host[ancestor::body], 'failed-to-load-block-data', $error)"/>
    </xsl:function>

    <!-- failure twin of ldh:block-hydrated: reports the error like ldh:block-load-failure, then counts the block down all the same so the deferred scroll is not stuck pending -->
    <xsl:function name="ldh:block-hydration-failure" ixsl:updating="yes">
        <xsl:param name="host" as="element()?"/> <!-- the pane's content body -->
        <xsl:param name="scroll-id" as="xs:string"/>
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string"/>
        <xsl:param name="error" as="map(*)"/>

        <xsl:sequence select="ldh:block-load-failure($host, $error)"/>
        <xsl:sequence select="ldh:block-hydrated($scroll-id, $doc-uri, $fragment, ())"/>
    </xsl:function>

    <!-- push state -->

    <xsl:template name="ldh:PushState">
         <!-- $href has to be a proxied URI with the actual URI encoded as ?uri, otherwise we get a "DOMException: The operation is insecure" -->
        <xsl:param name="href" as="xs:anyURI"/>
        <xsl:param name="title" as="xs:string?"/>
        <xsl:param name="container" as="element()" select="id($ldh:body-id, ixsl:page())"/>
        <xsl:param name="query" as="xs:string?"/>
        <xsl:param name="replace" select="false()" as="xs:boolean"/>

        <xsl:variable name="state" as="map(xs:string, item())">
            <xsl:map>
                <xsl:map-entry key="'href'" select="$href"/>
                <xsl:map-entry key="'container-id'" select="string($container/@id)"/>
            </xsl:map>
        </xsl:variable>
        <xsl:variable name="state-obj" select="ixsl:json-parse($state => serialize(map{ 'method': 'json' }))"/>

        <!-- push the latest state into history, or overwrite the current entry when it already stands for this navigation (ldh:SetDocumentState) -->
        <xsl:sequence select="ixsl:call(ixsl:window(), if ($replace) then 'history.replaceState' else 'history.pushState', [ $state-obj, $title, $href ])[current-date() lt xs:date('2000-01-01')]"/>
    </xsl:template>

    <!-- reflect the loaded document in the browser chrome: page title, and the address bar aligned with the mode the document resolves to.
    Overwrites the current history entry instead of adding one: that entry already stands for this navigation - pushed by ldh:DocumentNavigate, or the browser's own on a full page load or back-navigation - and the resolved mode is the default the bare URL already denotes, so pushing would cost two back presses per navigation and would append after a popstate, dropping the forward stack. -->
    <xsl:template name="ldh:SetDocumentState">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="query-params" select="map{}" as="map(xs:string, xs:string*)"/>
        <xsl:param name="mode" as="xs:anyURI"/>
        <xsl:param name="label" as="xs:string"/>

        <ixsl:set-property name="title" select="$label" object="ixsl:page()"/>

        <xsl:call-template name="ldh:PushState">
            <xsl:with-param name="href" select="ldh:href($doc-uri, map:merge(($query-params, ldh:build-query($mode))), $fragment)"/>
            <xsl:with-param name="title" select="$label"/>
            <xsl:with-param name="replace" select="true()"/>
        </xsl:call-template>
    </xsl:template>

    <!-- switch to a tab whose pane already shows its document (ldh:document-loaded): no fetch, no re-render -->
    <xsl:template name="ldh:TabSwitch">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="query-params" select="map{}" as="map(xs:string, xs:string*)"/>
        <xsl:param name="tab-li" as="element()"/>
        <xsl:param name="push-state" select="true()" as="xs:boolean"/>
        <xsl:param name="container" as="element()" select="id($ldh:body-id, ixsl:page())"/>

        <!-- the user has switched intent; cancel any in-flight DocumentNavigate fetch so its response doesn't reactivate the previous tab -->
        <xsl:if test="ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub'), 'saxonController')">
            <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'LinkedDataHub.saxonController'), 'abort', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:if>
        <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>

        <xsl:variable name="href" select="ldh:href($doc-uri, $query-params, $fragment)" as="xs:anyURI"/>

        <!-- address bar always shows the document URI (with fragment), as in the design system's Header -->
        <xsl:for-each select="id('uri', ixsl:page())">
            <ixsl:set-property name="value" select="$doc-uri || (if ($fragment) then '#' || $fragment else '')" object="."/>
        </xsl:for-each>

        <xsl:if test="$push-state">
            <xsl:call-template name="ldh:PushState">
                <xsl:with-param name="href" select="$href"/>
                <xsl:with-param name="title" select="()"/>
                <xsl:with-param name="container" select="$container"/>
            </xsl:call-template>
        </xsl:if>

        <xsl:apply-templates select="$tab-li" mode="ldh:ActivateTab">
            <xsl:with-param name="doc-uri" select="$doc-uri"/>
        </xsl:apply-templates>

        <xsl:call-template name="ldh:NavigationUpdate">
            <xsl:with-param name="href" select="$href"/>
        </xsl:call-template>

        <!-- the pane's blocks are already hydrated, so the fragment scroll can run right away -->
        <xsl:call-template name="ldh:ScrollToFragment">
            <xsl:with-param name="doc-uri" select="$doc-uri"/>
            <xsl:with-param name="fragment" select="$fragment"/>
        </xsl:call-template>
    </xsl:template>

    <!-- document navigation: handles local/external branching -->

    <xsl:template name="ldh:DocumentNavigate">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="query-params" select="map{}" as="map(xs:string, xs:string*)"/>
        <xsl:param name="push-state" select="true()" as="xs:boolean"/>
        <xsl:param name="container" as="element()" select="id($ldh:body-id, ixsl:page())"/>
        <!-- true when the document body currently in the DOM was rendered by the server; see the caller in the 'main' template -->
        <xsl:param name="server-rendered" select="false()" as="xs:boolean"/>
        <!-- the blocks the page showed before a write to this document, when the caller wants the reader taken to what the
             write added: with no $fragment, the first block of the reloaded document not among them is scrolled to. An empty
             array is a page that had no blocks; absent, nothing is looked for -->
        <xsl:param name="known-blocks" as="array(xs:anyURI)?"/>

        <xsl:sequence select="ldh:busy-cursor()"/>
        <xsl:if test="ixsl:contains(ixsl:get(ixsl:window(), 'LinkedDataHub'), 'saxonController')">
            <xsl:message>Aborting HTTP request that has already been sent</xsl:message>
            <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'LinkedDataHub.saxonController'), 'abort', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:if>
        <xsl:variable name="controller" select="ixsl:abort-controller()"/>
        <ixsl:set-property name="saxonController" select="$controller" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>

        <!-- a navigation that could not load its document reports above the panes (ldh:RDFDocumentLoad); the next one clears it -->
        <xsl:for-each select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-failure')]">
            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>

        <xsl:variable name="href" select="ldh:href($doc-uri, $query-params, $fragment)" as="xs:anyURI"/>

        <!-- address bar always shows the document URI (with fragment), as in the design system's Header -->
        <xsl:for-each select="id('uri', ixsl:page())">
            <ixsl:set-property name="value" select="$doc-uri || (if ($fragment) then '#' || $fragment else '')" object="."/>
        </xsl:for-each>

        <!-- deactivate the local tab pane for external URIs; is-active is the whole visibility contract
             (an inline display here outlived the switch back and kept the reactivated pane hidden) -->
        <xsl:if test="not(ldh:is-local($doc-uri))">
            <xsl:for-each select="ldh:document-pane(ac:absolute-path(ldh:request-uri()))">
                <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
            </xsl:for-each>
        </xsl:if>

        <xsl:if test="$push-state">
            <xsl:call-template name="ldh:PushState">
                <xsl:with-param name="href" select="$href"/>
                <xsl:with-param name="title" select="()"/>
                <xsl:with-param name="container" select="$container"/>
            </xsl:call-template>

            <!-- keep the matching tab's @href in lockstep with the address bar; data-uri is the document URI -->
            <xsl:for-each select="id('tab-bar-list', ixsl:page())/li[ixsl:get(., 'dataset.uri') = string($doc-uri)]/a">
                <ixsl:set-attribute name="href" select="string($href)" object="."/>
            </xsl:for-each>
        </xsl:if>

        <xsl:call-template name="ldh:RDFDocumentLoad">
            <xsl:with-param name="doc-uri" select="$doc-uri"/>
            <xsl:with-param name="fragment" select="$fragment"/>
            <xsl:with-param name="query-params" select="$query-params"/>
            <xsl:with-param name="controller" select="$controller"/>
            <xsl:with-param name="server-rendered" select="$server-rendered"/>
            <xsl:with-param name="known-blocks" select="$known-blocks"/>
        </xsl:call-template>
    </xsl:template>

    <!-- load RDF document -->

    <xsl:template name="ldh:RDFDocumentLoad">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="fragment" as="xs:string?"/>
        <xsl:param name="query-params" select="map{}" as="map(xs:string, xs:string*)"/>
        <xsl:param name="refresh-content" as="xs:boolean?"/>
        <xsl:param name="server-rendered" select="false()" as="xs:boolean"/>
        <xsl:param name="controller" select="ixsl:get(ixsl:get(ixsl:window(), 'LinkedDataHub'), 'saxonController')"/>
        <!-- see ldh:DocumentNavigate -->
        <xsl:param name="known-blocks" as="array(xs:anyURI)?"/>
        <!-- representation-selecting params (?version=, ?timemap, the SPARQL protocol's) ride along on the request; display params do not -->
        <xsl:variable name="representation-params" select="ldh:representation-params($query-params)" as="map(xs:string, xs:string*)"/>
        <!-- ?diff= is display state (like ?mode=): the compared version is fetched client-side, the param never reaches the server but must survive into ldh:PushState -->
        <xsl:variable name="diff-version" select="if (map:contains($query-params, 'diff')) then $query-params('diff')[1] else ()" as="xs:string?"/>
        <!-- ?service= is display state too: the service whose DESCRIBE this page is (ldh:resource-href). Its description is
             loaded with the document, and the page links what it names the way that service says -->
        <xsl:variable name="service-uri" select="if (map:contains($query-params, 'service')) then xs:anyURI($query-params('service')[1]) else ()" as="xs:anyURI?"/>
        <!-- if the URI is external, dereference it through the proxy -->
        <!-- HTTP requests carry no fragment (protocol-level) -->
        <xsl:variable name="request-uri" select="ldh:href($doc-uri, $representation-params, ())" as="xs:anyURI"/>
        <!-- a document asked a query answers in whichever of the two shapes the query form has - a result set for SELECT and
             ASK, a graph for CONSTRUCT and DESCRIBE - and which one is not knowable without parsing it, so both are accepted
             and the response's own media type decides how it is rendered. Asking for RDF alone is answered 406 by half of them -->
        <xsl:variable name="accept" select="if (map:contains($representation-params, 'query')) then 'application/sparql-results+xml,application/rdf+xml' else 'application/rdf+xml'" as="xs:string"/>
        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': $accept } }" as="map(*)"/>
        <xsl:variable name="context" as="map(*)" select="
          map:merge((
            map{
              'request': $request,
              'doc-uri': $doc-uri,
              'fragment': $fragment,
              'query-params': map:merge(($representation-params, if (exists($diff-version)) then map{ 'diff': $diff-version } else map{}, if (exists($service-uri)) then map{ 'service': string($service-uri) } else map{})),
              'refresh-content': $refresh-content,
              'server-rendered': $server-rendered,
              'endpoint': sd:endpoint()
            },
            if (exists($diff-version)) then map{ 'diff-request': map{ 'method': 'GET', 'href': ldh:href($doc-uri, map{ 'version': $diff-version }, ()), 'headers': map{ 'Accept': 'application/rdf+xml' } } } else map{},
            if (exists($known-blocks)) then map{ 'known-blocks': $known-blocks } else map{}
          ))"/>
        <ixsl:promise select="ixsl:http-request($context('request'), $controller) =>
            ixsl:then(ldh:rethread-response($context, ?)) =>
            ixsl:then(ldh:handle-response#1) =>
            ixsl:then(ldh:load-service(?, $service-uri)) =>
            ixsl:then(ldh:load-diff-version#1) =>
            ixsl:then(ldh:fire-load-set-parallel(?, [
              [ ldh:load-object-metadata#1,   'metadata-request',          'metadata-response',          ldh:set-object-metadata#1 ],
              [ ldh:load-object-metadata#1,   'ns-metadata-request',       'ns-metadata-response',       ldh:set-object-metadata-ns#1 ],
              [ ldh:load-property-metadata#1, 'property-metadata-request', 'property-metadata-response', ldh:set-property-metadata#1 ]
            ])) =>
            ixsl:then(ldh:merge-object-metadata#1) =>
            ixsl:then(ldh:rdf-document-response#1)"
            on-failure="ldh:promise-failure(id('tab-content', ixsl:page()), 'document-not-loaded', ?)"/>
    </xsl:template>

    <!-- EVENT LISTENERS -->

    <!-- beforeunload -->

    <!-- The page is being left: every request still in flight is about to be cancelled by the browser, and the fetch it
         rejects with is a plain TypeError - SXJS0009, the code of a request that never got a response. ldh:promise-failure
         reads this flag to say nothing for those, as it already does for a request the abort controller superseded.
         beforeunload rather than pagehide: the browsers cancel the old document's loads between the two events, so only
         the earlier one is raised by the time the rejections run -->
    <xsl:template match="." mode="ixsl:onbeforeunload">
        <ixsl:set-property name="unloading" select="true()" object="ixsl:get(ixsl:window(), 'LinkedDataHub')"/>
    </xsl:template>

    <!-- popstate -->
    
    <xsl:template match="." mode="ixsl:onpopstate">
        <xsl:variable name="state" select="ixsl:get(ixsl:event(), 'state')"/>
        <xsl:if test="not(empty($state))">
            <xsl:variable name="href" select="map:get($state, 'href')" as="xs:anyURI?"/>

            <xsl:variable name="parsed" select="ldh:parse-href($href)" as="map(xs:string, item()?)"/>
            <xsl:variable name="doc-uri" select="map:get($parsed, 'doc-uri')" as="xs:anyURI"/>
            <xsl:variable name="query-params" select="map:get($parsed, 'query-params')" as="map(xs:string, xs:string*)"/>
            <xsl:variable name="fragment" select="map:get($parsed, 'fragment')" as="xs:string?"/>
            <xsl:variable name="tab-li" select="id('tab-bar-list', ixsl:page())/li[ixsl:get(., 'dataset.uri') = string($doc-uri)]" as="element()?"/>

            <xsl:choose>
                <xsl:when test="exists($tab-li) and ldh:document-loaded($doc-uri) and deep-equal($query-params, map:remove(ldh:query-params(), 'uri'))">
                    <xsl:call-template name="ldh:TabSwitch">
                        <xsl:with-param name="doc-uri" select="$doc-uri"/>
                        <xsl:with-param name="fragment" select="$fragment"/>
                        <xsl:with-param name="query-params" select="$query-params"/>
                        <xsl:with-param name="tab-li" select="$tab-li"/>
                        <xsl:with-param name="push-state" select="false()"/>
                    </xsl:call-template>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:call-template name="ldh:DocumentNavigate">
                        <xsl:with-param name="doc-uri" select="$doc-uri"/>
                        <xsl:with-param name="fragment" select="$fragment"/>
                        <xsl:with-param name="query-params" select="$query-params"/>
                        <xsl:with-param name="push-state" select="false()"/>
                    </xsl:call-template>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:if>
    </xsl:template>

    <!-- intercept all HTML and SVG link clicks except to /uploads/ and those in the header (except breadcrumb bar, .ldh-wordmark and app list) and the footer -->
    <!-- resolve URLs against the current document URL because they can be relative -->
    <xsl:template match="a[not(@target)][starts-with(resolve-uri(@href, ldh:base-uri(.)), 'http://') or starts-with(resolve-uri(@href, ldh:base-uri(.)), 'https://')][not(starts-with(resolve-uri(@href, ldh:base-uri(.)), resolve-uri('uploads/', lds:base())))][ancestor::div[contains-token(@class, 'breadcrumb-nav')] or not(ancestor::div[tokenize(@class, ' ') = ('ldh-header', 'ldh-footer')])] | a[contains-token(@class, 'ldh-wordmark')] | div[button[contains-token(@class, 'btn-apps')]]/div//a | svg:a[not(@target)][starts-with(resolve-uri(@href, ldh:base-uri(.)), 'http://') or starts-with(resolve-uri(@href, ldh:base-uri(.)), 'https://')][not(starts-with(resolve-uri(@href, ldh:base-uri(.)), resolve-uri('uploads/', lds:base())))]" mode="ixsl:onclick">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="href" select="xs:anyURI(resolve-uri(@href, ldh:base-uri(.)))" as="xs:anyURI"/>
        <xsl:variable name="parsed" select="ldh:parse-href($href)" as="map(xs:string, item()?)"/>
        <xsl:variable name="doc-uri" select="map:get($parsed, 'doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="query-params" select="map:get($parsed, 'query-params')" as="map(xs:string, xs:string*)"/>
        <xsl:variable name="fragment" select="map:get($parsed, 'fragment')" as="xs:string?"/>
        <xsl:variable name="tab-li" select="id('tab-bar-list', ixsl:page())/li[ixsl:get(., 'dataset.uri') = string($doc-uri)]" as="element()?"/>

        <xsl:choose>
            <!-- same-doc cached AND non-uri query params unchanged: switch (no fetch, no re-render), just scroll to the new fragment if any -->
            <xsl:when test="ldh:document-loaded($doc-uri) and exists($tab-li) and deep-equal($query-params, map:remove(ldh:query-params(), 'uri'))">
                <xsl:call-template name="ldh:TabSwitch">
                    <xsl:with-param name="doc-uri" select="$doc-uri"/>
                    <xsl:with-param name="fragment" select="$fragment"/>
                    <xsl:with-param name="query-params" select="$query-params"/>
                    <xsl:with-param name="tab-li" select="$tab-li"/>
                </xsl:call-template>
            </xsl:when>
            <xsl:otherwise>
                <xsl:call-template name="ldh:DocumentNavigate">
                    <xsl:with-param name="doc-uri" select="$doc-uri"/>
                    <xsl:with-param name="fragment" select="$fragment"/>
                    <xsl:with-param name="query-params" select="$query-params"/>
                </xsl:call-template>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <xsl:template match="form[contains-token(@class, 'ldh-address')]" mode="ixsl:onsubmit">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="uri-string" select=".//input[@name = 'uri']/ixsl:get(., 'value')" as="xs:string?"/>

        <!-- ignore form submission unless the input value is an http(s):// URI. Its syntax is not checked here: casting to
             xs:anyURI accepts any string -->
        <xsl:if test="starts-with($uri-string, 'http://') or starts-with($uri-string, 'https://')">
            <xsl:variable name="href" select="xs:anyURI($uri-string)" as="xs:anyURI"/>
            <xsl:variable name="parsed" select="ldh:parse-href($href)" as="map(xs:string, item()?)"/>
            <xsl:variable name="doc-uri" select="map:get($parsed, 'doc-uri')" as="xs:anyURI"/>
            <xsl:variable name="query-params" select="map:get($parsed, 'query-params')" as="map(xs:string, xs:string*)"/>
            <xsl:variable name="fragment" select="map:get($parsed, 'fragment')" as="xs:string?"/>

            <xsl:call-template name="ldh:DocumentNavigate">
                <xsl:with-param name="doc-uri" select="$doc-uri"/>
                <xsl:with-param name="fragment" select="$fragment"/>
                <xsl:with-param name="query-params" select="$query-params"/>
            </xsl:call-template>
        </xsl:if>
    </xsl:template>
    
    <xsl:function name="ldh:delete-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>
        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>

        <xsl:choose>
            <xsl:when test="$response?status = 204"> <!-- No Content -->
                <!-- the dialog has served its purpose -->
                <xsl:for-each select="$context('form')/ancestor::div[contains-token(@class, 'modal')]">
                    <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>

                <!-- parent directory; no fragment relevant here -->
                <xsl:variable name="parent-doc-uri" select="resolve-uri('..', $doc-uri)" as="xs:anyURI"/>

                <xsl:call-template name="ldh:DocumentNavigate">
                    <xsl:with-param name="doc-uri" select="$parent-doc-uri"/>
                    <xsl:with-param name="fragment" select="()"/>
                </xsl:call-template>
            </xsl:when>
            <!-- Conflict: a container that still has documents. Told in the dialog, which stays open -->
            <xsl:when test="$response?status = 409">
                <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>
                <xsl:sequence select="ldh:render-failure($context('form'), 'document-not-deleted', 'container-not-empty-explanation', ())"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ldh:response-error($response)"/>
            </xsl:otherwise>
        </xsl:choose>

        <xsl:sequence select="$context"/>
    </xsl:function>
    
    <!-- open drop-down by toggling its CSS class. The menu flips upward ('drop-up') when the group
         has less viewport space below it than above, and end-ward ('drop-left') when it has less space
         to its right than to its left, so it never opens into the nearer viewport edge on either axis;
         having chosen a side it is then sized to what that side holds (ldh-menu-avail below) -->

    <xsl:template match="*[contains-token(@class, 'ac-menu-anchor')][*[contains-token(@class, 'drop-toggle')]]" mode="ixsl:onclick">
        <xsl:variable name="group" select="." as="element()"/>
        <xsl:variable name="rect" select="ixsl:call(., 'getBoundingClientRect', [])"/>
        <xsl:variable name="drop-up" select="(ixsl:get(ixsl:window(), 'innerHeight') - ixsl:get($rect, 'bottom')) lt ixsl:get($rect, 'top')" as="xs:boolean"/>
        <xsl:variable name="drop-left" select="(ixsl:get(ixsl:window(), 'innerWidth') - ixsl:get($rect, 'left')) lt ixsl:get($rect, 'right')" as="xs:boolean"/>
        <xsl:variable name="open" select="not(contains-token(@class, 'is-open'))" as="xs:boolean"/>

        <!-- one drop-down at a time: whichever group was open yields to this one -->
        <xsl:apply-templates select="ixsl:page()//*[contains-token(@class, 'ac-menu-anchor')][contains-token(@class, 'is-open')][not(. is $group)]" mode="ldh:CloseMenu"/>

        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'drop-up', $drop-up)"/>
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'drop-left', $drop-left)"/>
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', $open)"/>

        <!-- the flip above picks the roomier side; this measures how much room that side has, because a
             panel taller than the gap overflows it regardless of which way it opened (the Create menu
             grows with the ontology's class list). Upward the gap ends at the sticky chrome's lower edge
             rather than the viewport's: the header and the action bar paint over anything that reaches
             them, and a panel inside the create dock - a stacking context of its own - stays under them
             at any z-index. The 12px comes off the panel's 6px offset from its trigger plus as much
             again of breathing room. The panel rules cap their max-height against the ldh-menu-avail
             custom property, so a long menu scrolls inside the gap instead of running out of it. The
             declaration is written as the style attribute because ixsl:set-style compiles to an
             assignment on the style object, which reaches the CSS properties that have an IDL name and
             no custom property (SaxonJS3.rt.js); these wraps carry no other inline style -->
        <xsl:variable name="chrome-bottom" select="max((0e0, for $bar in ixsl:page()//*[contains-token(@class, 'ldh-header') or contains-token(@class, 'ldh-actionbar')] return ixsl:get(ixsl:call($bar, 'getBoundingClientRect', []), 'bottom')[. le ixsl:get($rect, 'top')]))" as="xs:double"/>
        <xsl:variable name="available" select="if ($drop-up) then ixsl:get($rect, 'top') - $chrome-bottom - 12 else ixsl:get(ixsl:window(), 'innerHeight') - ixsl:get($rect, 'bottom') - 12" as="xs:double"/>
        <ixsl:set-attribute name="style" select="'--ldh-menu-avail: ' || round($available) || 'px'"/>

        <!-- a core Menu panel takes its placement class on open, measured against the viewport (the
             component's autoFlip); the drop-up/drop-left stamps above stay for the app-kit menus
             (.ldh-add-menu, .ldh-of-menu, .modes-pop) whose placement rules key on the wrap -->
        <xsl:for-each select="*[contains-token(@class, 'ac-menu')]">
            <xsl:variable name="menu" select="." as="element()"/>
            <xsl:variable name="placement" select="'al-' || (if ($drop-up) then 'up-' else '') || (if ($drop-left) then 'end' else 'start')" as="xs:string"/>
            <xsl:for-each select="('al-start', 'al-end', 'al-up-start', 'al-up-end')[. ne $placement]">
                <ixsl:set-attribute name="class" select="ldh:set-token($menu/@class, ., false())" object="$menu"/>
            </xsl:for-each>
            <ixsl:set-attribute name="class" select="ldh:set-token($menu/@class, $placement, true())" object="$menu"/>
        </xsl:for-each>
        <!-- the trigger reports the menu state, and carries it: the design keys trigger styling
             (the avatar ring) on the trigger's own is-open -->
        <xsl:for-each select="*[contains-token(@class, 'drop-toggle')]">
            <ixsl:set-property name="ariaExpanded" select="if ($open) then 'true' else 'false'" object="."/>
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', $open)"/>
        </xsl:for-each>
        <!-- focus moves INTO the menu on open, so Escape has something to restore from (§20) -->
        <xsl:if test="$open">
            <xsl:for-each select="(*[contains-token(@class, 'ac-menu')]//*[contains-token(@class, 'ac-menu-item')])[1]">
                <xsl:sequence select="ixsl:call(., 'focus', [])[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:for-each>
        </xsl:if>
    </xsl:template>

    <!-- the role="menu" keyboard model (§20): Arrow/Home/End rove focus across the menu items,
         Escape dismisses and restores focus to the trigger -->

    <xsl:template match="*[contains-token(@class, 'ac-menu-anchor')][contains-token(@class, 'is-open')]" mode="ixsl:onkeydown">
        <xsl:variable name="key" select="ixsl:get(ixsl:event(), 'key')" as="xs:string"/>

        <xsl:choose>
            <xsl:when test="$key = 'Escape'">
                <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])[current-date() lt xs:date('2000-01-01')]"/>
                <xsl:apply-templates select="." mode="ldh:CloseMenu"/>
                <xsl:for-each select="(*[contains-token(@class, 'drop-toggle')])[1]">
                    <xsl:sequence select="ixsl:call(., 'focus', [])[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:for-each>
            </xsl:when>
            <xsl:when test="$key = ('ArrowDown', 'ArrowUp', 'Home', 'End')">
                <xsl:variable name="items" select=".//*[contains-token(@class, 'ac-menu-item')]" as="element()*"/>
                <xsl:if test="exists($items)">
                    <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:variable name="active" select="ixsl:get(ixsl:page(), 'activeElement')"/>
                    <xsl:variable name="index" select="(for $i in 1 to count($items) return $i[$items[$i] is $active])[1]" as="xs:integer?"/>
                    <xsl:variable name="target" as="element()?" select="if ($key = 'Home') then $items[1] else if ($key = 'End') then $items[last()] else if ($key = 'ArrowDown') then (if (exists($index)) then ($items[$index + 1], $items[1])[1] else $items[1]) else (if (exists($index)) then ($items[$index - 1], $items[last()])[1] else $items[last()])"/>
                    <xsl:for-each select="$target">
                        <xsl:sequence select="ixsl:call(., 'focus', [])[current-date() lt xs:date('2000-01-01')]"/>
                    </xsl:for-each>
                </xsl:if>
            </xsl:when>
        </xsl:choose>
    </xsl:template>

    <!-- dismisses an open drop-down by dropping the state tokens the toggle above sets. Applied from the
         places a drop-down stops being current: another one opens, a press lands outside it (below), a
         click lands outside it (the body handler in view.xsl), or a menu pick mounts a modal (ldh:ShowModalForm) -->

    <xsl:template match="*[contains-token(@class, 'ac-menu-anchor')]" mode="ldh:CloseMenu">
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>
        <xsl:for-each select="*[contains-token(@class, 'drop-toggle')]">
            <ixsl:set-property name="ariaExpanded" select="'false'" object="."/>
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>
        </xsl:for-each>
    </xsl:template>

    <!-- the form Actions overflow shares the drop-down lifecycle: the wrap's is-open shows the menu
         (bridge rule) and the trigger's is-open rotates its caret (app.css). Menu-item clicks match their
         own onclick rules, so this only fires for presses on the trigger -->

    <xsl:template match="div[contains-token(@class, 'ldh-form-actions-wrap')]" mode="ixsl:onclick">
        <xsl:variable name="wrap" select="." as="element()"/>
        <xsl:variable name="open" select="not(contains-token(@class, 'is-open'))" as="xs:boolean"/>

        <!-- one drop-down at a time: whichever group or wrap was open yields to this one -->
        <xsl:apply-templates select="ixsl:page()//*[contains-token(@class, 'ac-menu-anchor')][contains-token(@class, 'is-open')] | ixsl:page()//*[contains-token(@class, 'ldh-form-actions-wrap')][contains-token(@class, 'is-open')][not(. is $wrap)]" mode="ldh:CloseMenu"/>

        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', $open)"/>
        <xsl:for-each select="*[contains-token(@class, 'ldh-form-action')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', $open)"/>
            <ixsl:set-property name="ariaExpanded" select="if ($open) then 'true' else 'false'" object="."/>
        </xsl:for-each>
    </xsl:template>

    <xsl:template match="*[contains-token(@class, 'ldh-form-actions-wrap')]" mode="ldh:CloseMenu">
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>
        <xsl:for-each select="*[contains-token(@class, 'ldh-form-action')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-open', false())"/>
            <ixsl:set-property name="ariaExpanded" select="'false'" object="."/>
        </xsl:for-each>
    </xsl:template>

    <!-- every press dismisses the open drop-downs that do not contain it. This rides on pointerdown rather
         than click because an event reaches exactly one template rule - the target, or the nearest ancestor
         matching it - so a click rule on body only ever sees the clicks no specific handler took, and pressing
         something like btn-delete would leave a drop-down open. No other template claims pointerdown, so the
         walk up from the target always arrives here. Keep it that way: an ixsl:onpointerdown rule matching
         anything more specific would shadow this one for that subtree.

         Presses only - keyboard activation raises click with no pointerdown before it, and that case stays
         with the body click handler. The containment test is what lets a toggle still close its own group:
         pointerdown precedes click, so closing here first would leave the toggle re-opening what it closed. -->

    <xsl:template match="body" mode="ixsl:onpointerdown">
        <xsl:variable name="target" select="ixsl:get(ixsl:event(), 'target')" as="node()?"/>
        <xsl:for-each select="ixsl:page()//*[contains-token(@class, 'ac-menu-anchor')][contains-token(@class, 'is-open')] | ixsl:page()//*[contains-token(@class, 'ldh-form-actions-wrap')][contains-token(@class, 'is-open')]">
            <xsl:if test="not($target/ancestor-or-self::node()[. is current()])">
                <xsl:apply-templates select="." mode="ldh:CloseMenu"/>
            </xsl:if>
        </xsl:for-each>

        <!-- a press also leaves a block whose form it lands outside of, which ldh:DismissEditing narrows to
             the untouched ones. A modal mounts on the body, outside the block it was opened from, so a press
             inside one is not a press outside the block -->
        <xsl:if test="empty($target/ancestor-or-self::*[contains-token(@class, 'modal')])">
            <xsl:for-each select="ixsl:page()//div[contains-token(@class, 'block')][@about][descendant::form[tokenize(@class, ' ') = ('ldh-prop-form', 'ldh-edit-form')]]">
                <xsl:if test="not($target/ancestor-or-self::node()[. is current()])">
                    <xsl:apply-templates select="." mode="ldh:DismissEditing"/>
                </xsl:if>
            </xsl:for-each>
        </xsl:if>
    </xsl:template>

    <!-- deleting the document is asked in a dialog of its own, which is also where a refusal is reported: a failure is
         told on the surface of the action that caused it, never in the document's content -->
    <xsl:template match="button[contains-token(@class, 'btn-delete')][not(contains-token(@class, 'disabled'))]" mode="ixsl:onclick">
        <xsl:variable name="pane" select="ancestor::div[contains-token(@class, 'ldh-pane')]" as="element()"/>
        <xsl:variable name="content-body" select="$pane/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="doc-uri" select="ac:absolute-path(ldh:base-uri(.))" as="xs:anyURI"/>

        <xsl:variable name="modal" as="element()">
            <div class="ac-backdrop pos-center modal modal-delete" id="{'delete-modal-' || $pane/@id}">
                <xsl:apply-templates select="." mode="ldh:Modal">
                    <xsl:with-param name="size" select="'sz-sm'"/>
                    <xsl:with-param name="title" as="item()*">
                        <xsl:apply-templates select="key('resources', 'delete-document', ldh:translations())" mode="ac:label"/>
                    </xsl:with-param>
                    <xsl:with-param name="sub" select="$doc-uri"/>
                    <xsl:with-param name="body" as="item()*">
                        <form class="ldh-delete-form" action="{$doc-uri}">
                            <fieldset>
                                <p>
                                    <xsl:apply-templates select="key('resources', 'delete-document-explanation', ldh:translations())" mode="ac:label"/>
                                </p>
                            </fieldset>

                            <div class="ldh-form-bar">
                                <span class="fb-end">
                                    <button type="button" class="ac-btn in-neutral ap-outline sz-sm btn-close">
                                        <span>
                                            <xsl:apply-templates select="key('resources', 'close', ldh:translations())" mode="ac:label"/>
                                        </span>
                                    </button>
                                    <button type="submit" class="ac-btn in-negative ap-solid sz-sm btn-confirm-delete">
                                        <span class="msi outline sm" aria-hidden="true">delete</span>
                                        <span>
                                            <xsl:apply-templates select="key('resources', 'delete', ldh:translations())" mode="ac:label"/>
                                        </span>
                                    </button>
                                </span>
                            </div>
                        </form>
                    </xsl:with-param>
                </xsl:apply-templates>
            </div>
        </xsl:variable>

        <xsl:call-template name="ldh:ShowModalForm">
            <xsl:with-param name="form" select="$modal"/>
            <xsl:with-param name="target" select="$content-body"/>
        </xsl:call-template>
    </xsl:template>

    <xsl:template match="form[contains-token(@class, 'ldh-delete-form')]" mode="ixsl:onsubmit">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="doc-uri" select="xs:anyURI(@action)" as="xs:anyURI"/>
        <xsl:variable name="context" as="map(*)" select="
          map{
            (: the RDF/XML variant's tag is the one the client holds, and If-Match is evaluated against the negotiated variant :)
            'request': map{ 'method': 'DELETE', 'href': ldh:href($doc-uri, map{}), 'headers': ldh:conditional-headers(map{ 'Accept': 'application/rdf+xml' }, ldh:document-etag($doc-uri)) },
            'doc-uri': $doc-uri,
            'form': .
          }"/>

        <xsl:sequence select="ldh:busy-cursor()"/>
        <!-- no ixsl:finally here: on success the chain hands over to ldh:DocumentNavigate, which raises the busy
             cursor for its own load, and a finally would settle first and clear it. The failure branch resets. -->
        <ixsl:promise select="ixsl:http-request($context('request')) =>
            ixsl:then(ldh:rethread-response($context, ?)) =>
            ixsl:then(ldh:delete-response#1)"
            on-failure="ldh:promise-failure(., 'document-not-deleted', ?)"/>
    </xsl:template>

    <!-- content tabs (markup from Bootstrap) -->
    
    <xsl:template match="div[contains-token(@class, 'ac-tabs')]/ul[contains-token(@class, 'ac-tablist')]/li/a" mode="ixsl:onclick">
        <!-- deactivate other tabs -->
        <xsl:for-each select="../../li">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
        </xsl:for-each>
        <!-- activate this tab -->
        <xsl:for-each select="..">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', true())"/>
        </xsl:for-each>
        <!-- deactivate other tab panes -->
        <xsl:for-each select="../../following-sibling::*[contains-token(@class, 'ldh-panes')]/*[contains-token(@class, 'ldh-pane')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', false())"/>
        </xsl:for-each>
        <!-- activate this tab -->
        <xsl:for-each select="../../following-sibling::*[contains-token(@class, 'ldh-panes')]/*[contains-token(@class, 'ldh-pane')][count(preceding-sibling::*[contains-token(@class, 'ldh-pane')]) = count(current()/../preceding-sibling::li)]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-active', true())"/>
        </xsl:for-each>
    </xsl:template>
    
    <!-- copy resource's URI into clipboard -->
    
    <xsl:template match="button[contains-token(@class, 'btn-copy-uri')]" mode="ixsl:onclick">
        <!-- resolve the URI by placement: the block header's title anchor (ac:BlockActions), the subject URI/bnode ID inputs (the .ldh-subject row hosting the button in edit forms), or the host block's @about (view toolbar and XHTML content corner, which render no title anchor) -->
        <xsl:variable name="uri-or-bnode" select="(ancestor::div[contains-token(@class, 'ldh-block-head')][1]//h2/a/@title, ancestor::div[contains-token(@class, 'ldh-subject')][1]//input[@name = ('su', 'sb')]/@value, ldh:host-block(.)/@about)[1]" as="xs:string"/>
        <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'navigator.clipboard'), 'writeText', [ $uri-or-bnode ])"/>

        <!-- transient confirmation: the glyph flips to a check and reverts after a beat -->
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-confirmed', true())"/>
        <xsl:for-each select="descendant::span[contains-token(@class, 'msi')][1]">
            <ixsl:set-property name="textContent" select="'check'" object="."/>
        </xsl:for-each>
        <ixsl:schedule-action wait="1500">
            <xsl:call-template name="ldh:ResetCopyConfirmation">
                <xsl:with-param name="button" select="."/>
            </xsl:call-template>
        </ixsl:schedule-action>
    </xsl:template>

    <!-- copy a code sample into clipboard -->

    <xsl:template match="button[contains-token(@class, 'btn-copy-code')]" mode="ixsl:onclick">
        <!-- the sample is the pre the button was rendered alongside - ldh:CodeBlock wraps the two together,
             and is the only thing that does, so there is always exactly one -->
        <xsl:variable name="code" select="string(../pre)" as="xs:string"/>
        <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'navigator.clipboard'), 'writeText', [ $code ])"/>

        <!-- transient confirmation: the glyph flips to a check and reverts after a beat -->
        <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-confirmed', true())"/>
        <xsl:for-each select="descendant::span[contains-token(@class, 'msi')][1]">
            <ixsl:set-property name="textContent" select="'check'" object="."/>
        </xsl:for-each>
        <ixsl:schedule-action wait="1500">
            <xsl:call-template name="ldh:ResetCopyConfirmation">
                <xsl:with-param name="button" select="."/>
            </xsl:call-template>
        </ixsl:schedule-action>
    </xsl:template>

    <!-- shared by both copy buttons: what was copied is the handler's business, the confirmation is not -->

    <xsl:template name="ldh:ResetCopyConfirmation">
        <xsl:param name="button" as="element()"/>

        <ixsl:set-attribute name="class" select="ldh:set-token($button/@class, 'is-confirmed', false())" object="$button"/>
        <xsl:for-each select="$button/descendant::span[contains-token(@class, 'msi')][1]">
            <ixsl:set-property name="textContent" select="'content_copy'" object="."/>
        </xsl:for-each>
    </xsl:template>

    <!-- open a form to save RDF document (do nothing if the button is disabled) -->
    
    <xsl:template match="button[contains-token(@class, 'btn-save-as')][not(contains-token(@class, 'disabled'))]" mode="ixsl:onclick">
        <xsl:variable name="target" select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')]" as="element()"/>
        <xsl:variable name="graph" select="ldh:base-uri(.)" as="xs:anyURI"/>

        <xsl:call-template name="ldh:ShowModalForm">
            <xsl:with-param name="form" as="element()">
                <xsl:call-template name="ldh:AddDataForm">
                    <xsl:with-param name="source" select="$graph"/> <!-- the arg should really be the RDF/XML document-node() -->
                </xsl:call-template>
            </xsl:with-param>
            <xsl:with-param name="target" select="$target"/>
        </xsl:call-template>

        <!-- seed the target graph combobox with the local dataspace document (request URI); ldh:base-uri resolves to the proxied remote resource when viewing one, which is never a valid write target -->
        <xsl:call-template name="ldh:LoadComboboxes">
            <xsl:with-param name="comboboxes" select="(id('upload-rdf-doc', ixsl:page()), id('remote-rdf-doc', ixsl:page()))/ancestor::div[contains-token(@class, 'ac-combobox')][1]"/>
            <xsl:with-param name="graph" select="ac:absolute-path(ldh:request-uri())"/>
        </xsl:call-template>
    </xsl:template>
    
    <!-- tab bar: click on a tab link to activate it -->
    <xsl:template match="ul[@id = 'tab-bar-list']/li[not(contains-token(@class, 'is-active'))]/a" mode="ixsl:onclick">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <xsl:variable name="href" select="xs:anyURI(resolve-uri(@href, ldh:base-uri(.)))" as="xs:anyURI"/>
        <xsl:variable name="parsed" select="ldh:parse-href($href)" as="map(xs:string, item()?)"/>
        <xsl:variable name="doc-uri" select="map:get($parsed, 'doc-uri')" as="xs:anyURI"/>
        <xsl:variable name="query-params" select="map:get($parsed, 'query-params')" as="map(xs:string, xs:string*)"/>
        <xsl:variable name="fragment" select="map:get($parsed, 'fragment')" as="xs:string?"/>

        <xsl:choose>
            <!-- cache populated AND non-uri query params unchanged: pure CSS toggle + scroll, no fetch, no re-render -->
            <xsl:when test="ldh:document-loaded($doc-uri) and deep-equal($query-params, map:remove(ldh:query-params(), 'uri'))">
                <xsl:call-template name="ldh:TabSwitch">
                    <xsl:with-param name="doc-uri" select="$doc-uri"/>
                    <xsl:with-param name="fragment" select="$fragment"/>
                    <xsl:with-param name="query-params" select="$query-params"/>
                    <xsl:with-param name="tab-li" select=".."/>
                    <xsl:with-param name="container" select=".."/>
                </xsl:call-template>
            </xsl:when>
            <xsl:otherwise>
                <xsl:call-template name="ldh:DocumentNavigate">
                    <xsl:with-param name="doc-uri" select="$doc-uri"/>
                    <xsl:with-param name="fragment" select="$fragment"/>
                    <xsl:with-param name="query-params" select="$query-params"/>
                    <xsl:with-param name="container" select=".."/>
                </xsl:call-template>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <xsl:template match="ul[@id = 'tab-bar-list']/li/button[contains-token(@class, 'tab-close')]" mode="ixsl:onclick">
        <xsl:variable name="tab-li" select=".." as="element()"/>
        <xsl:variable name="doc-uri" select="xs:anyURI(ixsl:get($tab-li, 'dataset.uri'))" as="xs:anyURI"/>
        <xsl:variable name="was-active" select="contains-token($tab-li/@class, 'is-active')" as="xs:boolean"/>

        <!-- pick fallback BEFORE removing this li; prefer previous sibling, fall back to next -->
        <xsl:variable name="fallback-li" select="($tab-li/preceding-sibling::li[1], $tab-li/following-sibling::li[1])[1]" as="element()?"/>

        <!-- remove the associated tab pane (matched by document-body/@about = $doc-uri) -->
        <xsl:for-each select="ldh:document-pane($doc-uri)">
            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>

        <!-- remove the tab <li> from the DOM -->
        <xsl:sequence select="ixsl:call($tab-li, 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>

        <!-- if the closed tab was active, switch to the fallback (TabSwitch if cached; otherwise DocumentNavigate → RenderTab will activate after fetch) -->
        <xsl:if test="$was-active and $fallback-li">
            <xsl:variable name="fallback-href" select="xs:anyURI(resolve-uri($fallback-li/a/@href, ldh:base-uri(.)))" as="xs:anyURI"/>
            <xsl:variable name="fallback-parsed" select="ldh:parse-href($fallback-href)" as="map(xs:string, item()?)"/>
            <xsl:variable name="fallback-doc-uri" select="map:get($fallback-parsed, 'doc-uri')" as="xs:anyURI"/>
            <xsl:variable name="fallback-query-params" select="map:get($fallback-parsed, 'query-params')" as="map(xs:string, xs:string*)"/>
            <xsl:variable name="fallback-fragment" select="map:get($fallback-parsed, 'fragment')" as="xs:string?"/>

            <xsl:choose>
                <xsl:when test="ldh:document-loaded($fallback-doc-uri) and deep-equal($fallback-query-params, map:remove(ldh:query-params(), 'uri'))">
                    <xsl:call-template name="ldh:TabSwitch">
                        <xsl:with-param name="doc-uri" select="$fallback-doc-uri"/>
                        <xsl:with-param name="fragment" select="$fallback-fragment"/>
                        <xsl:with-param name="query-params" select="$fallback-query-params"/>
                        <xsl:with-param name="tab-li" select="$fallback-li"/>
                    </xsl:call-template>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:call-template name="ldh:DocumentNavigate">
                        <xsl:with-param name="doc-uri" select="$fallback-doc-uri"/>
                        <xsl:with-param name="fragment" select="$fallback-fragment"/>
                        <xsl:with-param name="query-params" select="$fallback-query-params"/>
                    </xsl:call-template>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:if>

        <!-- the tab bar's visibility and the chrome offset derive from the tab count (ldh.css :has rules) -->
    </xsl:template>

    <!-- file drop -->

    <!-- Page-level RDF import. ONE fixed overlay owns the drag, rather than rules matched on content
         elements: it mounts on the first dragenter carrying files and, being topmost, becomes the target
         of every dragover/dragleave/drop that follows. That keeps the enter/leave bookkeeping on a single
         element - crossing a child boundary no longer fires dragleave on the thing holding the state -
         and it keeps file drags away from the block DnD rules in block.xsl, which match every element
         inside a block row at priority 1 and used to swallow them.

         Three drag gestures coexist, told apart by payload alone, each yielding on a payload it does not
         own: Files here, application/vnd.atomgraph.linkeddatahub.block in block.xsl, and
         application/vnd.atomgraph.rdfa-editor.block in rdfa-editor/edit.xsl.

         No layout-mode condition. Dropping RDF POSTs triples into the document's graph, which is
         orthogonal to the mode rendering it; the ReadMode test this used to carry was avoiding the block
         DnD collision that the payload marker now handles, and it made the drop dead on every container
         (a container's graph carries rdf:_1 <#select-children>, so it resolves to ContentMode). What the
         mode does decide is where you land afterwards - see ldh:onRDFFileUpload. -->

    <!-- what a drop does is decided per file, by media type, at drop time (ixsl:ondrop below). A drag carries no
         file names - only dataTransfer.items[].type, which is empty for most RDF extensions - so the overlay
         cannot say which of the two a given drag is; it advertises both outcomes, one lane each, and lets the
         chip name the kind -->
    <xsl:template name="ldh:FileDropOverlay">
        <div id="file-drop" class="ac-dropzone-overlay">
            <div class="ac-dropzone-panel">
                <span class="msi" aria-hidden="true">upload_file</span>
                <span class="ac-dropzone-title">
                    <xsl:apply-templates select="key('resources', 'drop-files', ldh:translations())" mode="ac:label"/>
                </span>
                <div class="ac-dropzone-lanes">
                    <div class="ac-dropzone-lane">
                        <xsl:apply-templates select="." mode="ac:AnnotationTag">
                            <xsl:with-param name="class" select="'ac-tag sz-sm em-quiet co-informative'"/>
                            <xsl:with-param name="label" as="item()*">
                                <xsl:apply-templates select="key('resources', 'rdf', ldh:translations())" mode="ac:label"/>
                            </xsl:with-param>
                        </xsl:apply-templates>
                        <span>
                            <xsl:apply-templates select="key('resources', 'rdf-imported-as-data', ldh:translations())" mode="ac:label"/>
                        </span>
                        <span class="ac-dropzone-sub">
                            <xsl:value-of select="sort(map:keys($ldh:rdf-media-types)) ! ('.' || .)" separator=" "/>
                        </span>
                    </div>
                    <div class="ac-dropzone-lane">
                        <xsl:apply-templates select="." mode="ac:AnnotationTag">
                            <xsl:with-param name="class" select="'ac-tag sz-sm em-quiet co-neutral'"/>
                            <xsl:with-param name="label" as="item()*">
                                <xsl:apply-templates select="key('resources', 'file', ldh:translations())" mode="ac:label"/>
                            </xsl:with-param>
                        </xsl:apply-templates>
                        <span>
                            <xsl:apply-templates select="key('resources', 'file-uploaded-to-document', ldh:translations())" mode="ac:label"/>
                        </span>
                    </div>
                </div>
            </div>
        </div>
    </xsl:template>

    <!-- last-resort dragenter (match="*" scores -0.5), so a region that wants file drags for itself still
         gets them first. Mounting is idempotent: dragenter fires again for every element crossed on the
         way to the overlay taking over -->
    <xsl:template match="*" mode="ixsl:ondragenter">
        <xsl:if test="array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'Files' and acl:mode() = '&acl;Write' and empty(id('file-drop', ixsl:page()))">
            <xsl:for-each select="ixsl:page()//body">
                <xsl:result-document href="?." method="ixsl:append-content">
                    <xsl:call-template name="ldh:FileDropOverlay"/>
                </xsl:result-document>
            </xsl:for-each>
        </xsl:if>
    </xsl:template>

    <!-- covers the frame between the overlay mounting and the pointer landing on it. preventDefault runs
         even where the drop will be refused, because it is also what stops the browser from navigating
         away to the dropped file; dropEffect carries the accept/refuse signal to the cursor instead -->
    <xsl:template match="*" mode="ixsl:ondragover">
        <xsl:if test="array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'Files'">
            <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
            <ixsl:set-property name="dataTransfer.dropEffect" select="if (acl:mode() = '&acl;Write') then 'copy' else 'none'" object="ixsl:event()"/>
        </xsl:if>
    </xsl:template>

    <!-- swallow a file dropped anywhere the overlay is not, so it cannot navigate the page away -->
    <xsl:template match="*" mode="ixsl:ondrop">
        <xsl:if test="array:flatten(ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'types')) = 'Files'">
            <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        </xsl:if>
    </xsl:template>

    <xsl:template match="div[@id = 'file-drop']" mode="ixsl:ondragover" priority="1">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>
        <ixsl:set-property name="dataTransfer.dropEffect" select="'copy'" object="ixsl:event()"/>
    </xsl:template>

    <!-- any dragleave that does not land inside the overlay means the drag left the window: once mounted, the
         overlay is the topmost hit target, so the only in-page transition is element -> overlay, and its panel is
         pointer-events: none. Matched on every element rather than the overlay alone, because the browser moves
         its current target onto the overlay only at the next drag tick - a drag that leaves before then fires
         dragleave on the element underneath, and the overlay would stay stuck. This is the unmount path that
         matters for an external drag: dragend fires on the drag's source element, and a file dragged in from
         the desktop has none in this document -->
    <xsl:template match="*" mode="ixsl:ondragleave">
        <xsl:variable name="related" select="ixsl:get(ixsl:event(), 'relatedTarget')" as="element()?"/>
        <xsl:if test="empty($related/ancestor-or-self::*[@id = 'file-drop'])">
            <xsl:for-each select="id('file-drop', ixsl:page())">
                <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
            </xsl:for-each>
        </xsl:if>
    </xsl:template>

    <!-- belt-and-braces unmount: a stuck overlay covers the whole page, so a drag that ends any other way
         still clears it -->
    <xsl:template match="*" mode="ixsl:ondragend">
        <xsl:for-each select="id('file-drop', ixsl:page())">
            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>
    </xsl:template>

    <xsl:template match="div[@id = 'file-drop']" mode="ixsl:ondrop" priority="1">
        <xsl:sequence select="ixsl:call(ixsl:event(), 'preventDefault', [])"/>

        <!-- resolved before the overlay leaves the DOM -->
        <xsl:variable name="base-uri" select="ldh:base-uri(.)" as="xs:anyURI"/>
        <xsl:variable name="files" select="ixsl:get(ixsl:get(ixsl:event(), 'dataTransfer'), 'files')"/>

        <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>

        <xsl:for-each select="0 to xs:integer(ixsl:get($files, 'length')) - 1">
            <xsl:variable name="file" select="map:get($files, .)"/>
            <xsl:variable name="file-ext" select="replace(ixsl:get($file, 'name'), '.*\.', '')" as="xs:string?"/>
            <xsl:variable name="file-type" select="if (ixsl:contains($file, 'type')) then ixsl:get($file, 'type') else ()" as="xs:string?"/>

            <xsl:choose>
                <!-- file extension is a map key or media type is a map value -->
                <xsl:when test="map:contains($ldh:rdf-media-types, $file-ext) or $file-type = $ldh:rdf-media-types?*">
                    <!-- attempt to infer RDF media type from file extension first, fallback to file type -->
                    <xsl:variable name="media-type" select="if (map:contains($ldh:rdf-media-types, $file-ext)) then map:get($ldh:rdf-media-types, $file-ext) else $file-type" as="xs:string"/>
                    <xsl:message>Importing RDF file. Name: '<xsl:value-of select="ixsl:get($file, 'name')"/>' Media type: '<xsl:value-of select="$media-type"/>'</xsl:message>

                    <xsl:variable name="headers" select="ldh:new-object()"/>
                    <ixsl:set-property name="Content-Type" select="$media-type" object="$headers"/>
                    <ixsl:set-property name="Accept" select="'application/rdf+xml'" object="$headers"/>

                    <!-- the drop appends to the document being read, which is one this browser loaded, so its
                         validator is already cached and the append can say which state it was made against -->
                    <xsl:for-each select="ldh:document-etag(ac:absolute-path($base-uri))">
                        <ixsl:set-property name="If-Match" select="." object="$headers"/>
                    </xsl:for-each>

                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <xsl:sequence select="js:fetchDispatchXML($base-uri, 'POST', $headers, $file, (), (), (), (), 'RDFFileUpload')[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:when>
                <!-- anything else is a file, and is uploaded: the RDF/POST multipart body ldh add file sends
                     (AddFile.buildMultiPart), which postMultipart() stores under uploads/ by content hash and
                     describes in this document. The encoding is positional, so the fields are appended in
                     document order rather than built inside an expression. The file part carries its name,
                     which is how the server pairs it with nfo:fileName; the browser writes the part's media
                     type, an untyped file arriving as application/octet-stream. The name doubles as the title
                     the ontology requires of a file -->
                <xsl:otherwise>
                    <xsl:message>Uploading file. Name: '<xsl:value-of select="ixsl:get($file, 'name')"/>' Media type: '<xsl:value-of select="$file-type"/>'</xsl:message>

                    <xsl:variable name="form-data" select="ixsl:new('FormData', [])"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'rdf', '' ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'sb', 'file' ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'pu', '&nfo;fileName' ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'ol', $file, ixsl:get($file, 'name') ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'pu', '&dct;title' ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'ol', ixsl:get($file, 'name') ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'pu', '&rdf;type' ])[current-date() lt xs:date('2000-01-01')]"/>
                    <xsl:sequence select="ixsl:call($form-data, 'append', [ 'ou', '&nfo;FileDataObject' ])[current-date() lt xs:date('2000-01-01')]"/>

                    <!-- no Content-Type: the browser writes the multipart boundary -->
                    <xsl:variable name="headers" select="ldh:new-object()"/>
                    <ixsl:set-property name="Accept" select="'application/rdf+xml'" object="$headers"/>
                    <xsl:for-each select="ldh:document-etag(ac:absolute-path($base-uri))">
                        <ixsl:set-property name="If-Match" select="." object="$headers"/>
                    </xsl:for-each>

                    <xsl:sequence select="ldh:busy-cursor()"/>

                    <xsl:sequence select="js:fetchDispatchXML($base-uri, 'POST', $headers, $form-data, (), (), (), (), 'FileUpload')[current-date() lt xs:date('2000-01-01')]"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:template>

    <!-- one callback per file the drop sent, and one per outcome: the event name says which path the file
         took, and the label a failure reports under is the only thing the two differ in. Each success
         navigates, so a drop of several files navigates once per file - the later ones abort the earlier
         fetches (ldh:DocumentNavigate); a pre-existing limit of the RDF path that the fallback inherits -->

    <xsl:template match="." mode="ixsl:onRDFFileUpload">
        <xsl:call-template name="ldh:FileDropResponse">
            <xsl:with-param name="response" select="ixsl:get(ixsl:get(ixsl:event(), 'detail'), 'response')"/>
            <xsl:with-param name="failure-key" select="'file-not-imported'"/>
        </xsl:call-template>
    </xsl:template>

    <xsl:template match="." mode="ixsl:onFileUpload">
        <xsl:call-template name="ldh:FileDropResponse">
            <xsl:with-param name="response" select="ixsl:get(ixsl:get(ixsl:event(), 'detail'), 'response')"/>
            <xsl:with-param name="failure-key" select="'file-not-uploaded'"/>
        </xsl:call-template>
    </xsl:template>

    <xsl:template name="ldh:FileDropResponse">
        <xsl:param name="response"/>
        <xsl:param name="failure-key" as="xs:string"/>
        <xsl:variable name="status" select="ixsl:get($response, 'status')" as="xs:double"/>

        <xsl:choose>
            <xsl:when test="$status = (200, 204)">
                <!-- post-upload reload of the current document; ldh:base-uri already strips fragment.
                     Lands in ReadMode: the triples just imported are the document's own properties, and
                     ReadMode is the view that renders them - reloading a ContentMode document into
                     ContentMode redraws the same blocks, so a successful import would look like it did
                     nothing. On failure the branch below leaves the reader where they were, which makes
                     the mode change read as confirmation rather than an unconditional side effect -->
                <xsl:call-template name="ldh:DocumentNavigate">
                    <xsl:with-param name="doc-uri" select="ldh:base-uri(.)"/>
                    <xsl:with-param name="fragment" select="()"/>
                    <xsl:with-param name="query-params" select="ldh:build-query(xs:anyURI('&ac;ReadMode'))"/>
                </xsl:call-template>
            </xsl:when>
            <xsl:otherwise>
                <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>

                <xsl:sequence select="ldh:render-failure(ldh:active-pane()/div[contains-token(@class, 'document-body')]/div[contains-token(@class, 'content-body')], $failure-key, ac:http-error-key($status), ldh:response-detail(map{ 'status': $status, 'message': ixsl:get($response, 'statusText') }))"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>
    
</xsl:stylesheet>
