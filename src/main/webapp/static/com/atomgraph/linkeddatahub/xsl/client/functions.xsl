<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xsl:stylesheet [
    <!ENTITY lds    "https://w3id.org/atomgraph/linkeddatahub/dataspaces#">
    <!ENTITY def    "https://w3id.org/atomgraph/linkeddatahub/default#">
    <!ENTITY ldh    "https://w3id.org/atomgraph/linkeddatahub#">
    <!ENTITY ac     "https://w3id.org/atomgraph/client#">
    <!ENTITY rdf    "http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <!ENTITY xsd    "http://www.w3.org/2001/XMLSchema#">
    <!ENTITY srx    "http://www.w3.org/2005/sparql-results#">
    <!ENTITY acl    "http://www.w3.org/ns/auth/acl#">
    <!ENTITY sd     "http://www.w3.org/ns/sparql-service-description#">
    <!ENTITY void   "http://rdfs.org/ns/void#">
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
xmlns:fn="http://www.w3.org/2005/xpath-functions"
xmlns:lds="&lds;"
xmlns:ac="&ac;"
xmlns:ldh="&ldh;"
xmlns:rdf="&rdf;"
xmlns:srx="&srx;"
xmlns:acl="&acl;"
xmlns:sd="&sd;"
xmlns:void="&void;"
xmlns:sioc="&sioc;"
extension-element-prefixes="ixsl"
exclude-result-prefixes="#all"
>

    <xsl:function name="ldh:request-uri" as="xs:anyURI">
        <xsl:sequence select="xs:anyURI(ixsl:location())"/>
    </xsl:function>

    <xsl:function name="ac:uri" as="xs:anyURI?">
        <xsl:sequence select="if (ldh:query-params()?uri) then xs:anyURI(ldh:query-params()?uri) else ()"/>
    </xsl:function>

    <!-- overrides the Web-Client stub; server-side ac:uuid() is the com.atomgraph.client.writer.function.UUID extension function.
         crypto.randomUUID() is the platform's own generator, which retires the hand-written UUID.js the page used to load for this
         alone. It is a secure-context API, and LDH is served over https - on an insecure origin crypto.randomUUID is undefined -->
    <xsl:function name="ac:uuid" as="xs:string">
        <xsl:value-of select="ixsl:call(ixsl:get(ixsl:window(), 'crypto'), 'randomUUID', [])"/>
    </xsl:function>

    <!-- deterministic 32-bit djb2 over the string's codepoints, for identifiers that have to survive a reload -
         the counterpart to ac:uuid() wherever the thing being named is re-derived rather than stored.
         Multiplication and addition only: XPath 3.1 has no bitwise operators, so FNV-1a's XOR is out. The running
         value stays below 2^38, well inside exact double range, so the result is identical under Saxon-HE and
         Saxon-JS however each of them backs xs:integer -->
    <xsl:function name="ldh:hash-code" as="xs:integer">
        <xsl:param name="string" as="xs:string"/>

        <xsl:sequence select="fold-left(string-to-codepoints($string), 5381, function($acc as xs:integer, $codepoint as xs:integer) as xs:integer { ($acc * 33 + $codepoint) mod 4294967296 })"/>
    </xsl:function>

    <!-- ldh:query-params is defined once in imports/default.xsl and works in both contexts via ldh:request-uri -->

    <xsl:function name="ldh:base-uri" as="xs:anyURI">
        <xsl:param name="arg" as="node()"/>

        <!-- content loaded from another document (an ldh:Object embed, possibly with an ldh:graph override)
             carries its source's URI on a data-base-uri ancestor, stamped by the loading flow - the browser
             offers no per-subtree base (HTML never honored xml:base and Node.baseURI is document-wide) -->
        <xsl:variable name="stamped" select="$arg/ancestor-or-self::*[@data-base-uri][1]/@data-base-uri" as="attribute()?"/>
        <xsl:choose>
            <xsl:when test="$stamped">
                <xsl:sequence select="xs:anyURI($stamped)"/>
            </xsl:when>
            <xsl:when test="ac:uri()">
                <xsl:sequence select="ac:document-uri(ac:uri())"/>
            </xsl:when>
            <xsl:otherwise>
                <!-- ignore query params such as ?mode -->
                <xsl:sequence select="ac:absolute-path(ldh:request-uri())"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>
    
    <!-- the pane a dataspace is browsed in carries its base and endpoint as dataset attributes; both
         lds:base() and sd:endpoint() read the active one, so the lookup lives here once -->
    <xsl:function name="ldh:active-pane" as="element()?">
        <xsl:sequence select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][contains-token(@class, 'is-active')]"/>
    </xsl:function>

    <!-- the pane a document is shown in -->
    <xsl:function name="ldh:document-pane" as="element()?">
        <xsl:param name="doc-uri" as="xs:anyURI"/>

        <xsl:sequence select="id('tab-content', ixsl:page())/div[contains-token(@class, 'ldh-pane')][./div[contains-token(@class, 'document-body')]/@about = $doc-uri]"/>
    </xsl:function>

    <!-- whether a document is shown in a pane as it loaded: ldh:rdf-document-response stamps the status of the response a
         pane renders, an error included, and ldh:chat-catch-up clears it from a pane whose document the assistant wrote -->
    <xsl:function name="ldh:document-loaded" as="xs:boolean">
        <xsl:param name="doc-uri" as="xs:anyURI"/>

        <xsl:sequence select="exists(ldh:document-pane($doc-uri)[@data-status = '200'])"/>
    </xsl:function>

    <xsl:function name="lds:base" as="xs:anyURI">
        <xsl:variable name="active-pane" select="ldh:active-pane()" as="element()?"/>
        <xsl:sequence select="if ($active-pane and ixsl:contains($active-pane, 'dataset.base')) then xs:anyURI(ixsl:get($active-pane, 'dataset.base')) else xs:anyURI(lds:origin(ldh:request-uri()) || '/')"/>
    </xsl:function>

    <xsl:function name="acl:mode" as="xs:anyURI*">
        <xsl:sequence select="(
            if (ixsl:contains(ixsl:window(), 'LinkedDataHub.acl-modes.read')) then xs:anyURI('&acl;Read') else (),
            if (ixsl:contains(ixsl:window(), 'LinkedDataHub.acl-modes.append')) then xs:anyURI('&acl;Append') else (),
            if (ixsl:contains(ixsl:window(), 'LinkedDataHub.acl-modes.write')) then xs:anyURI('&acl;Write') else (),
            if (ixsl:contains(ixsl:window(), 'LinkedDataHub.acl-modes.control')) then xs:anyURI('&acl;Control') else ()
        )"/>
    </xsl:function>

    <!-- acl:mode() above answers "what may this agent do HERE". These two answer it about ANOTHER document,
         which is what an affordance writing somewhere else has to ask: a constructor editor PATCHing an
         ontology graph, a version restore PATCHing the live document behind a snapshot view, a create
         button PUTting into a container.

         The request builder is named for what it is rather than for what its callers want out of it: there
         is no "modes request" on the server, only a HEAD whose response happens to carry them.

         The server already knows. AuthorizationFilter maps HEAD to acl:Read but deliberately does not narrow
         the ACL query to the requested mode - "we want to provide the AuthorizationContext with all of the
         agent's authorizations" - so a HEAD comes back carrying every mode the agent holds on that document,
         and ResponseHeadersFilter writes them out as acl:mode link relations. Asking beats re-deriving the
         ACLs here, which would be a second implementation of authorization to keep in step with the first.

         The Accept is load-bearing, not decoration. A document on another origin - an ontology graph on the
         admin app, say - is wrapped by ldh:href in ?uri= on the page origin, which is what keeps the request
         same-origin and therefore carrying the agent's credentials, but also hands it to ProxyRequestFilter,
         which BYPASSES the proxy for HTML and returns the local application shell. Measured: the same HEAD
         sent with Accept */* comes back text/html carrying the modes for the CURRENT document, which for an
         owner says Write - passing a gate while answering about the wrong document entirely. -->
    <xsl:function name="ldh:head-request" as="map(*)">
        <xsl:param name="uri" as="xs:anyURI"/>

        <xsl:sequence select="map{ 'method': 'HEAD', 'href': ldh:href($uri), 'headers': map{ 'Accept': 'application/rdf+xml' } }"/>
    </xsl:function>

    <!-- The validator of a document the browser has loaded, for a conditional write. The server requires
         If-Match of any write to a document that already exists, because it applies one by reading the graph,
         changing it in memory and writing the whole thing back - two unconditional writers overwrite each
         other with nothing to show for it. LinkedDataHub.etags only holds documents this browser fetched or
         wrote, keyed by document URI, so a write to a document it never loaded gets nothing here and has to HEAD for the tag instead
         (ldh:head-request above), which is what the constructor dialog and the import chain do. -->
    <xsl:function name="ldh:document-etag" as="xs:string?">
        <xsl:param name="doc-uri" as="xs:anyURI"/>

        <xsl:variable name="etags" select="ixsl:get(ixsl:window(), 'LinkedDataHub.etags')"/>

        <xsl:sequence select="if (ixsl:contains($etags, '`' || $doc-uri || '`')) then ixsl:get($etags, '`' || $doc-uri || '`') else ()"/>
    </xsl:function>

    <!-- The headers a conditional write sends. An absent validator sends no If-Match rather than an empty one:
         the server reads a blank header as no header at all, so the write is refused with 428 and says so,
         where an empty value would have looked like a precondition that passed.

         The Accept travels WITH the If-Match, because the validator is per representation: the server adds
         a variant hash to the graph's content digest, so one graph has one tag as RDF/XML and another as
         HTML, and it evaluates the precondition against the variant the WRITE's own Accept selects. The tag
         quoted here always comes from an application/rdf+xml read - that is the only branch of
         ldh:rdf-document-response that stores one, and ldh:head-request asks for nothing else - while the
         write itself named no representation and went out as */*, which resolves to HTML. Measured
         2026-09-28: HEAD Accept: application/rdf+xml answered ETag "..b724c67a", the PATCH quoted it under
         Accept: */* and was refused 412 against an HTML tag, and the same PATCH naming application/rdf+xml
         is accepted. The default is merged FIRST so a caller naming its own Accept still wins. -->
    <xsl:function name="ldh:conditional-headers" as="map(*)">
        <xsl:param name="headers" as="map(*)"/>
        <xsl:param name="etag" as="xs:string?"/>

        <xsl:sequence select="map:merge((map{ 'Accept': 'application/rdf+xml' }, $headers, $etag[. ne ''] ! map{ 'If-Match': . }), map{ 'duplicates': 'use-last' })"/>
    </xsl:function>

    <!-- Records the validator a response carried, so the next conditional write to the same document
         quotes the state that response left behind rather than the one the page was loaded with. A write
         answers with the entity tag of the graph it has just produced, and nothing stored it: the FIRST
         block move of a page session was accepted and every one after it was refused 412, quoting a tag
         the move itself had invalidated. Measured 2026-09-28 - two consecutive moves, one page, the same
         If-Match on both: 204 then 412, with "Could not move block" on the second.

         A response without a tag leaves the stored one in place. -->
    <xsl:function name="ldh:set-document-etag" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="doc-uri" as="xs:anyURI"/>
        <xsl:param name="etag" as="xs:string?"/>

        <xsl:for-each select="$etag[. ne '']">
            <ixsl:set-property name="{'`' || $doc-uri || '`'}" select="string(.)" object="ixsl:get(ixsl:window(), 'LinkedDataHub.etags')"/>
        </xsl:for-each>
    </xsl:function>

    <!-- Supplies the validator a pending conditional write has to quote, HEADing the document when the
         browser holds none. A server-rendered page never fetches its own document as RDF, so
         LinkedDataHub.etags is empty until something navigates and ldh:document-etag() returns nothing;
         the write then went out with no If-Match at all and the server refused it 428 Precondition
         Required - the same "Could not move block" as above, from a page that was opened rather than
         navigated to. The HEAD asks for application/rdf+xml because the tag is per REPRESENTATION and that
         is the one the write negotiates; measured, HEAD and GET answer the same tag for the same variant.

         Returns a promise on both branches so the caller's chain does not have to fork, which is what
         ixsl:resolve is for here. $context('doc-uri') is the document being written, NOT the page URI:
         a block embedding another resource is written through its host's URI. -->
    <xsl:function name="ldh:with-document-etag" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:variable name="doc-uri" select="$context('doc-uri')" as="xs:anyURI"/>
        <xsl:choose>
            <xsl:when test="exists(ldh:document-etag($doc-uri))">
                <xsl:sequence select="ixsl:resolve($context)"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ixsl:http-request(ldh:head-request($doc-uri)) =>
                    ixsl:then(ldh:document-etag-response($context, ?))"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Folds the tag the HEAD answered with into the pending request, and records it for the writes after
         this one. A response carrying no tag leaves the request exactly as it was: the server then refuses
         the write and says why, which is the honest outcome - there is no validator to invent, and sending
         the write unconditionally would turn a refusal into a silent overwrite of whatever landed meanwhile. -->
    <xsl:function name="ldh:document-etag-response" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="response" as="map(*)"/>

        <xsl:variable name="etag" select="$response?headers?etag" as="xs:string?"/>
        <xsl:sequence select="ldh:set-document-etag($context('doc-uri'), $etag)"/>
        <xsl:sequence select="map:put($context, 'request',
            map:put($context('request'), 'headers', ldh:conditional-headers($context('request')?headers, $etag)))"/>
    </xsl:function>

    <!-- Whether the agent may PATCH the document such a response came from. A response that is not 200 has no
         modes to read and is not writable, which is the safe reading of an authorization that could not be
         established. -->
    <xsl:function name="ldh:writable-response" as="xs:boolean">
        <xsl:param name="response" as="map(*)"/>

        <xsl:sequence select="$response?status = 200 and xs:anyURI('&acl;Write') = ldh:link-targets($response?headers?link, '&acl;mode')"/>
    </xsl:function>

    <xsl:function name="sd:endpoint" as="xs:anyURI">
        <xsl:variable name="active-pane" select="ldh:active-pane()" as="element()?"/>
        <xsl:sequence select="if ($active-pane and ixsl:contains($active-pane, 'dataset.endpoint')) then xs:anyURI(ixsl:get($active-pane, 'dataset.endpoint')) else resolve-uri('sparql', lds:base())"/>
    </xsl:function>

    <!-- the dataset the active pane's endpoint serves, as its document's response linked it (rel=void:inDataset): its VoID
         description, at the URI without the fragment, counts the dataset's instances per class. A pane the server rendered
         is stamped once the client has read its response, so until then a pane on the dataspace's own endpoint names the
         dataspace's dataset; a pane on another endpoint that linked none has none, and its classes are counted live -->
    <xsl:function name="void:inDataset" as="xs:anyURI?">
        <xsl:variable name="active-pane" select="ldh:active-pane()" as="element()?"/>
        <xsl:sequence select="if ($active-pane and ixsl:contains($active-pane, 'dataset.voidDataset')) then xs:anyURI(ixsl:get($active-pane, 'dataset.voidDataset')) else if (sd:endpoint() = resolve-uri('sparql', lds:base())) then resolve-uri('.well-known/void#dataset', lds:base()) else ()"/>
    </xsl:function>

    <!-- the property functions the active pane's endpoint supports, as its document's response declared them in Link
         headers (rel=sd:propertyFeature) beside the endpoint's; none for a pane whose document declared none -->
    <xsl:function name="sd:property-features" as="xs:anyURI*">
        <xsl:variable name="active-pane" select="ldh:active-pane()" as="element()?"/>
        <xsl:sequence select="if ($active-pane and ixsl:contains($active-pane, 'dataset.propertyFeatures')) then tokenize(ixsl:get($active-pane, 'dataset.propertyFeatures'), ' ')[. != ''] ! xs:anyURI(.) else ()"/>
    </xsl:function>

    <!-- what the search box types, as a Lucene query over the index's one field: each word a prefix, every word
         required, in any order. Lower-cased, because the query parser does not analyze a wildcard term and the index
         is lower-cased; split where the analyzer splits, on anything that is not a letter or a digit, so "1:87" asks
         for 1* AND 87*, and nothing is left that Lucene would read as syntax -->
    <xsl:function name="ldh:lucene-prefix-query" as="xs:string?">
        <xsl:param name="text" as="xs:string"/>
        <xsl:variable name="words" select="tokenize(lower-case($text), '[^\p{L}\p{N}]+')[. != '']" as="xs:string*"/>
        <xsl:sequence select="if (exists($words)) then string-join($words ! (. || '*'), ' AND ') else ()"/>
    </xsl:function>

    <xsl:function name="lds:dataspace" as="xs:anyURI?">
        <xsl:sequence select="if (ixsl:contains(ixsl:window(), 'LinkedDataHub.application')) then xs:anyURI(ixsl:get(ixsl:window(), 'LinkedDataHub.application')) else ()"/>
    </xsl:function>

    <!-- the public dataspace context, preloaded into the document pool by the bootstrap ($ldh:location-mapping in layout.xsl).
         Read from the shell origin: every origin's /context describes all the dataspaces, so one copy serves every pane -->
    <xsl:function name="lds:context" as="document-node()?">
        <xsl:variable name="uri" select="resolve-uri('context', $lds:origin || '/')" as="xs:anyURI"/>
        <xsl:sequence select="if (doc-available($uri)) then document($uri) else ()"/>
    </xsl:function>

    <!-- the dataspace's ontology, extracted from the Link response header by ldh:rdf-document-response; empty when the document advertised none -->
    <xsl:function name="lds:ontology" as="xs:anyURI?">
        <xsl:sequence select="if (ixsl:contains(ixsl:window(), 'LinkedDataHub.ontology') and not(ixsl:get(ixsl:window(), 'LinkedDataHub.ontology') = '')) then xs:anyURI(ixsl:get(ixsl:window(), 'LinkedDataHub.ontology')) else ()"/>
    </xsl:function>

    <!-- TimeMap URI extracted from the Link response header by ldh:rdf-document-response; blank when the document is not versioned -->
    <xsl:function name="ldh:timemap" as="xs:anyURI?">
        <xsl:sequence select="if (ixsl:contains(ixsl:window(), 'LinkedDataHub.timemap') and not(ixsl:get(ixsl:window(), 'LinkedDataHub.timemap') = '')) then xs:anyURI(ixsl:get(ixsl:window(), 'LinkedDataHub.timemap')) else ()"/>
    </xsl:function>

    <!-- the composed client stylesheet's URL is consumed when the bootstrap is written, which only
         happens server-side; by the time this stylesheet runs, it is the one already running -->
    <xsl:function name="ldh:client-stylesheet" as="xs:anyURI?">
        <xsl:sequence select="()"/>
    </xsl:function>

    <!-- Memento-Datetime is a response header, not available in the client context; ?version= pages render server-side -->
    <xsl:function name="ldh:memento-datetime" as="xs:string?">
        <xsl:sequence select="()"/>
    </xsl:function>

    <xsl:function name="lds:origin" as="xs:anyURI">
        <xsl:sequence select="lds:origin(lds:base())"/>
    </xsl:function>

    <!-- whether a document is in the document pool: ixsl:doc-fetched looks nowhere else, where doc-available() would fall
         back to a synchronous request, which fetch.js does not see (server.xsl has the twin) -->
    <xsl:function name="ldh:document-held" as="xs:boolean">
        <xsl:param name="uri" as="xs:anyURI"/>

        <xsl:sequence select="ixsl:doc-fetched($uri)"/>
    </xsl:function>

    <xsl:function name="ldh:label-document" as="document-node()?">
        <xsl:param name="uri" as="xs:anyURI"/>

        <xsl:sequence select="if (ixsl:doc-fetched($uri)) then document($uri) else ()"/>
    </xsl:function>

    <!-- the browser's own language preferences, overriding the Web-Client body that reads the writer-supplied parameter.
         Same normalisation as that one: primary subtags, deduped, 'en' when the browser offers nothing.

         navigator.languages comes back as a sequence of xs:untypedAtomic, so a for clause iterates the tags themselves -
         measured in the browser, where reaching into it with ?* instead reports "Required item type is function(*);
         supplied value is xs:untypedAtomic". Not every JS array converts this way: DataTransfer.types arrives as an XDM
         array and does need flattening, so check the shape rather than assuming either. -->
    <xsl:function name="ac:langs" as="xs:string*">
        <xsl:variable name="langs" select="distinct-values(for $lang in ixsl:get(ixsl:window(), 'navigator.languages') return tokenize($lang, '-')[1])[not(. = ('', '*'))]" as="xs:string*"/>

        <xsl:sequence select="if (exists($langs)) then $langs else 'en'"/>
    </xsl:function>

    <!-- Parse through Traqula in the browser and through the Jena extension on the server. Both results use the
         Traqula term and pattern shape consumed by ldh:construct-instance and ldh:triples-to-descriptions. -->
    <xsl:function name="ldh:parse-query" as="xs:string">
        <xsl:param name="query" as="xs:string"/>

        <!-- read the parse tree through JSON serialization - SaxonJS does not marshal plain JS arrays for ixsl:get() access -->
        <xsl:sequence select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'stringify', [ ixsl:call($ldh:sparql-parser, 'parse', [ $query ]) ])"/>
    </xsl:function>

    <xsl:function name="ldh:url-decode" as="xs:string">
        <xsl:param name="encoded-string" as="xs:string"/>
        
        <xsl:sequence select="ixsl:call(ixsl:window(), 'decodeURIComponent', [ $encoded-string ])"/>
    </xsl:function>

    <xsl:function name="ldh:query-type" as="xs:string?">
        <xsl:param name="query-string" as="xs:string"/>
        
        <xsl:sequence select="analyze-string($query-string, '[^a-zA-Z]?(SELECT|ASK|DESCRIBE|CONSTRUCT)[^a-zA-Z]', 'i')/fn:match[1]/fn:group[@nr = '1']/string() => upper-case()"/>
    </xsl:function>

    <xsl:function name="ldh:new-object">
        <xsl:sequence select="ixsl:new('Object', [])"/>
    </xsl:function>

    <!-- the block's identity: the BlockRow/Block split keeps @id on the div.ldh-block-row scaffolding,
         not on the div.block card the event handlers resolve, while a modal-hosted block carries its own -->
    <xsl:function name="ldh:block-id" as="xs:string?">
        <xsl:param name="block" as="element()"/>

        <xsl:sequence select="($block/@id, $block/ancestor::div[contains-token(@class, 'ldh-block-row')][1]/@id)[1]"/>
    </xsl:function>

    <!-- resolved value of a design token (CSS custom property on the root element), for canvas
         libraries (Google Charts, 3d-force-graph, OpenLayers) that take concrete color strings -->
    <xsl:function name="ldh:css-token" as="xs:string">
        <xsl:param name="name" as="xs:string"/>

        <!-- asked for by name: ixsl:style() builds its map by enumerating getComputedStyle, and Chromium 131 (still
             Playwright's bundled build) enumerates no custom properties, so every token came back empty and Google Charts failed on the
             empty colours ("Cannot read properties of null (reading 'color')") -->
        <xsl:sequence select="normalize-space(ixsl:call(ixsl:call(ixsl:window(), 'getComputedStyle', [ ixsl:page()/* ]), 'getPropertyValue', [ $name ]))"/>
    </xsl:function>
    
    <!-- format URLs in DataTable as HTML links. !!! Saxon-JS cannot intercept Google Charts events, therefore set a full proxied URL !!! -->
    <!-- the Table chart is the only one whose cells are rendered as HTML (the allowHtml draw option); every other
         chart type prints the cell as text - as a category axis tick, in the legend, in a tooltip - where the markup
         shows through as markup, so those get the resource's label instead of a link -->
    <xsl:template match="@rdf:about[starts-with(., 'http://')] | @rdf:about[starts-with(., 'https://')] | @rdf:resource[starts-with(., 'http://')] | @rdf:resource[starts-with(., 'https://')] | srx:uri[starts-with(., 'http://')] | srx:uri[starts-with(., 'https://')]" mode="ac:DataTable">
        <xsl:param name="chart-type" select="xs:anyURI('&ac;Table')" as="xs:anyURI" tunnel="yes"/>

        <xsl:choose>
            <xsl:when test="$chart-type = '&ac;Table'">
                <json:string key="v">&lt;a href="<xsl:value-of select="ldh:href(xs:anyURI(.), map{})"/>"&gt;<xsl:value-of select="."/>&lt;/a&gt;</json:string>
            </xsl:when>
            <xsl:otherwise>
                <!-- the mode, not ac:object-label(), so that the $object-metadata the caller tunnelled in reaches it -->
                <xsl:variable name="labels" as="xs:string*">
                    <xsl:apply-templates select="." mode="ac:object-label"/>
                </xsl:variable>
                <json:string key="v"><xsl:value-of select="$labels[1]"/></json:string>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- escape < > in literals so they don't get interpreted as HTML tags -->
    <xsl:template match="rdf:Description/*/text()[../@rdf:datatype = '&xsd;string' or not(../@rdf:datatype)] | srx:literal[@datatype = '&xsd;string' or not(@datatype)] " mode="ac:DataTable">
        <json:string key="v"><xsl:value-of select="replace(replace(., '&lt;', '&amp;lt;'), '&gt;', '&amp;gt;')"/></json:string>
    </xsl:template>
    
    <!-- the data table of a graph, with the columns the caller chose: $properties in that order, every property when
         there are none, and the resource URI/ID first when $resource-ids -->
    <xsl:function name="ac:rdf-data-table">
        <xsl:param name="results" as="document-node()"/>
        <xsl:param name="properties" as="xs:anyURI*"/>
        <xsl:param name="resource-ids" as="xs:boolean"/>
        <xsl:param name="chart-type" as="xs:anyURI"/>
        <xsl:param name="object-metadata" as="document-node()?"/> <!-- labels of the resources the results link to, where the caller has them -->
        
        <xsl:variable name="json" as="xs:string">
            <xsl:value-of>
                <xsl:apply-templates select="$results" mode="ac:DataTable">
                    <xsl:with-param name="resource-ids" select="$resource-ids" tunnel="yes"/>
                    <xsl:with-param name="properties" select="$properties" tunnel="yes"/>
                    <xsl:with-param name="chart-type" select="$chart-type" tunnel="yes"/>
                    <xsl:with-param name="object-metadata" select="$object-metadata" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:value-of>
        </xsl:variable>
        
        <xsl:variable name="json-obj" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $json ])"/>
        <xsl:sequence select="ixsl:new('google.visualization.DataTable', [ $json-obj ])"/>
    </xsl:function>

    <!-- the data table of a result set, with the columns the caller chose: $var-names in that order, every projected
         variable when there are none -->
    <xsl:function name="ac:sparql-results-data-table">
        <xsl:param name="results" as="document-node()"/>
        <xsl:param name="var-names" as="xs:string*"/>
        <xsl:param name="chart-type" as="xs:anyURI"/>
        
        <xsl:variable name="json" as="xs:string">
            <xsl:value-of>
                <xsl:apply-templates select="$results" mode="ac:DataTable">
                    <xsl:with-param name="var-names" select="$var-names" tunnel="yes"/>
                    <xsl:with-param name="chart-type" select="$chart-type" tunnel="yes"/>
                </xsl:apply-templates>
            </xsl:value-of>
        </xsl:variable>

        <xsl:variable name="json-obj" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $json ])"/>
        <xsl:sequence select="ixsl:new('google.visualization.DataTable', [ $json-obj ])"/>
    </xsl:function>

    <!-- parses RDF/POST inputs into Traqula triple maps (they need to be wrapped into <array key="triples">) -->
    <!-- see https://atomgraph.github.io/RDF-POST/ for the specification -->
    <xsl:function name="ldh:parse-rdf-post" as="element()*">
        <xsl:param name="elements" as="element()*"/>

        <xsl:variable name="inputs" select="$elements[@name = ('rdf', 'sb', 'su', 'pu', 'ob', 'ou', 'ol', 'll', 'lt')]" as="element()*"/>
        <xsl:choose>
            <xsl:when test="$inputs[1]/@name = 'rdf'">
                <xsl:variable name="value-inputs" select="subsequence($inputs, 2)[ixsl:contains(., 'value')]" as="element()*"/> <!-- skip the initial <input name="rdf"/> -->
                <xsl:variable name="value-inputs" select="$value-inputs[@name = 'su' or not(ixsl:get(., 'value') = '')]" as="element()*"/> <!-- filter out empty literal values (empty 'su' values are valid: those are relative subject URIs) -->
                <xsl:variable name="value-inputs" select="$value-inputs[not(@type = 'checkbox') or ixsl:get(., 'checked')]" as="element()*"/> <!-- unchecked checkboxes are not successful controls, as in HTML form submission -->
                <xsl:iterate select="$value-inputs">
                    <xsl:param name="subj-input" select="if ($value-inputs[1]/@name = ('sb', 'su')) then $value-inputs[1] else ()" as="element()?"/>
                    <xsl:param name="pred-input" as="element()?"/>
                    <xsl:param name="skip-to-input" as="element()?"/>
                    <xsl:variable name="next-input" select="subsequence($value-inputs, position() + 1, 1)" as="element()?"/>
                    <xsl:variable name="subj-input" select="if (@name = ('sb', 'su')) then . else $subj-input" as="element()?"/>
                    <xsl:variable name="pred-input" select="if (@name = 'pu') then . else $pred-input" as="element()?"/>

                    <!-- output triple when object is reached and inputs are not being skipped -->
                    <xsl:if test="@name = ('ou', 'ob', 'ol') and (not($skip-to-input) or . is $skip-to-input)">
                        <json:map>
                            <json:string key="type">triple</json:string>
                            <!-- subject -->
                            <xsl:choose>
                                <!-- blank node -->
                                <xsl:when test="$subj-input/@name = 'sb'">
                                    <json:map key="subject"><xsl:copy-of select="ldh:typed-term-node('blankNode', string(ixsl:get($subj-input, 'value')), ())/node()"/></json:map>
                                </xsl:when>
                                <!-- URI -->
                                <xsl:when test="$subj-input/@name = 'su'">
                                    <json:map key="subject"><xsl:copy-of select="ldh:typed-term-node('namedNode', string(ixsl:get($subj-input, 'value')), ())/node()"/></json:map>
                                </xsl:when>
                            </xsl:choose>
                            <!-- predicate -->
                            <json:map key="predicate"><xsl:copy-of select="ldh:typed-term-node('namedNode', string(ixsl:get($pred-input, 'value')), ())/node()"/></json:map>
                            <!-- object -->
                            <xsl:choose>
                                <!-- blank node -->
                                <xsl:when test="@name = 'ob'">
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('blankNode', string(ixsl:get(., 'value')), ())/node()"/></json:map>
                                </xsl:when>
                                <!-- URI -->
                                <xsl:when test="@name = 'ou'">
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('namedNode', string(ixsl:get(., 'value')), ())/node()"/></json:map>
                                </xsl:when>
                                <!-- typed literal -->
                                <xsl:when test="@name = 'ol' and $next-input/@name = 'lt'">
                                    <!-- an rdf:XMLLiteral arrives rooted: ldh:canonical-content builds the div the stored literal keeps, so the namespace is declared on it once (the wrap here, inherited from the RDFPostCleanupInterceptor, declared it a second time on every child) -->
                                    <xsl:variable name="datatype" select="$next-input/ixsl:get(., 'value')" as="xs:anyURI"/>
                                    <xsl:variable name="value" select="ixsl:get(., 'value')" as="xs:string"/>
                                    <xsl:variable name="datatype-term" select="map { 'type': 'term', 'subType': 'namedNode', 'value': string($datatype) }" as="map(*)"/>
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', $value, $datatype-term)/node()"/></json:map>
                                </xsl:when>
                                <!-- typed literal -->
                                <xsl:when test="@name = 'lt' and $next-input/@name = 'ol'">
                                    <!-- an rdf:XMLLiteral arrives rooted, as above -->
                                    <xsl:variable name="datatype" select="ixsl:get(., 'value')" as="xs:anyURI"/>
                                    <xsl:variable name="value" select="$next-input/ixsl:get(., 'value')" as="xs:string"/>
                                    <xsl:variable name="datatype-term" select="map { 'type': 'term', 'subType': 'namedNode', 'value': string($datatype) }" as="map(*)"/>
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', $value, $datatype-term)/node()"/></json:map>
                                </xsl:when>
                                <!-- language-tagged literal -->
                                <xsl:when test="@name = 'ol' and $next-input/@name = 'll'">
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', string(ixsl:get(., 'value')), string(ixsl:get($next-input, 'value')))/node()"/></json:map>
                                </xsl:when>
                                <!-- language-tagged literal -->
                                <xsl:when test="@name = 'll' and $next-input/@name = 'ol'">
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', string(ixsl:get($next-input, 'value')), string(ixsl:get(., 'value')))/node()"/></json:map>
                                </xsl:when>
                                <!-- plain literal -->
                                <xsl:when test="@name = 'ol'">
                                    <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', string(ixsl:get(., 'value')), ())/node()"/></json:map>
                                </xsl:when>
                            </xsl:choose>
                        </json:map>
                    </xsl:if>

                    <xsl:next-iteration>
                        <xsl:with-param name="subj-input" select="$subj-input"/>
                        <xsl:with-param name="pred-input" select="$pred-input"/>
                        <xsl:with-param name="skip-to-input" as="element()?">
                          <xsl:choose>
                            <!-- pred is expected, but there is no pu= ahead -->
                            <xsl:when test="@name = ('su', 'sb') and not($next-input/@name = 'pu')">
                              <!-- skip to the next subj -->
                              <xsl:sequence select="(for $input in subsequence($value-inputs, position() + 1) return $input[@name = ('su', 'sb' )])[1]"/>
                            </xsl:when>
                            <!-- obj is expected, but there is no &ob=, &ou=, or &ol= ahead -->
                            <xsl:when test="@name = 'pu' and not($next-input/@name = ('ob', 'ou', 'ol'))">
                              <!-- skip to the next pred or subj, whichever comes first -->
                              <xsl:sequence select="(for $input in subsequence($value-inputs, position() + 1) return $input[@name = ('su', 'sb', 'pu')])[1]"/>
                            </xsl:when>
                            <!-- &lt= or &ll= is seen, but there is no &ol= ahead -->
                            <xsl:when test="(@name = 'ol' and not($next-input/@name = ('ll', 'lt'))) or (@name = ('ll', 'lt') and not($next-input/@name = 'ol'))">
                              <!-- skip to the next non-literal obj, pred or subj, whichever comes first -->
                              <xsl:sequence select="(for $input in subsequence($value-inputs, position() + 1) return $input[@name = ('su', 'sb', 'pu', 'ob', 'ou')])[1]"/>
                            </xsl:when>
                          </xsl:choose>
                        </xsl:with-param>
                    </xsl:next-iteration>
                </xsl:iterate>
            </xsl:when>
            <xsl:otherwise>
                <xsl:message>Invalid RDF/POST content: must start with &lt;input name="rdf"/&gt;</xsl:message>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>
    
    <!-- parses RDF/XML resources into Traqula triples -->
    <xsl:function name="ldh:descriptions-to-triples" as="element()*">
        <xsl:param name="descriptions" as="element()*"/> <!-- rdf:Description sequence -->
        
        <xsl:for-each select="$descriptions/*">
            <json:map>
                <json:string key="type">triple</json:string>
                <!-- subject -->
                <xsl:choose>
                    <!-- blank node -->
                    <xsl:when test="../@rdf:nodeID">
                        <json:map key="subject"><xsl:copy-of select="ldh:typed-term-node('blankNode', string(../@rdf:nodeID), ())/node()"/></json:map>
                    </xsl:when>
                    <!-- URI -->
                    <xsl:when test="../@rdf:about">
                        <json:map key="subject"><xsl:copy-of select="ldh:typed-term-node('namedNode', string(../@rdf:about), ())/node()"/></json:map>
                    </xsl:when>
                </xsl:choose>

                <!-- predicate -->
                <json:map key="predicate"><xsl:copy-of select="ldh:typed-term-node('namedNode', concat(namespace-uri(), local-name()), ())/node()"/></json:map>

                <!-- object -->
                <xsl:choose>
                    <!-- blank node -->
                    <xsl:when test="@rdf:nodeID">
                        <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('blankNode', string(@rdf:nodeID), ())/node()"/></json:map>
                    </xsl:when>
                    <!-- URI -->
                    <xsl:when test="@rdf:resource">
                        <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('namedNode', string(@rdf:resource), ())/node()"/></json:map>
                    </xsl:when>
                    <!-- typed literal -->
                    <xsl:when test="text() and @rdf:datatype">
                        <xsl:variable name="datatype-term" select="map { 'type': 'term', 'subType': 'namedNode', 'value': string(@rdf:datatype) }" as="map(*)"/>
                        <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', string(text()), $datatype-term)/node()"/></json:map>
                    </xsl:when>
                    <!-- language-tagged literal -->
                    <xsl:when test="text() and @xml:lang">
                        <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', string(text()), string(@xml:lang))/node()"/></json:map>
                    </xsl:when>
                    <!-- plain literal -->
                    <xsl:when test="text()">
                        <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('literal', string(text()), ())/node()"/></json:map>
                    </xsl:when>
                </xsl:choose>
            </json:map>
        </xsl:for-each>
    </xsl:function>
    
    <!-- builds an <$about> ?p ?o triple pattern for the given $about URI -->

    <xsl:function name="ldh:uri-po-pattern" as="element()*">
        <xsl:param name="about" as="xs:anyURI"/>

        <json:map>
            <json:string key="type">triple</json:string>
            <json:map key="subject"><xsl:copy-of select="ldh:typed-term-node('namedNode', string($about), ())/node()"/></json:map>
            <json:map key="predicate"><xsl:copy-of select="ldh:typed-term-node('variable', 'p', ())/node()"/></json:map>
            <json:map key="object"><xsl:copy-of select="ldh:typed-term-node('variable', 'o', ())/node()"/></json:map>
        </json:map>
    </xsl:function>
    
    <!-- wraps triple pattern into BGP pattern -->
    
    <xsl:function name="ldh:triples-to-bgp" as="element()">
        <xsl:param name="triples" as="element()*"/>

        <json:map>
            <json:string key="type">pattern</json:string>
            <json:string key="subType">bgp</json:string>
            <json:array key="triples">
                <xsl:sequence select="$triples"/>
            </json:array>
        </json:map>
    </xsl:function>
    
    <!-- a string as a quoted SPARQL literal, escaped per the grammar -->
    <xsl:function name="ldh:sparql-literal" as="xs:string">
        <xsl:param name="value" as="xs:string"/>

        <xsl:sequence select="'&quot;' || replace(replace(replace(replace($value, '\\', '\\\\'), '&quot;', '\\&quot;'), codepoints-to-string(10), '\\n'), codepoints-to-string(13), '\\r') || '&quot;'"/>
    </xsl:function>

    <!-- Build a Traqula SPARQL Update AST from the delete, insert and WHERE pattern groups. -->

    <xsl:function name="ldh:insertdelete-update" as="xs:string">
        <xsl:param name="delete-pattern" as="element()*"/>
        <xsl:param name="insert-pattern" as="element()*"/>
        <xsl:param name="where-pattern" as="element()*"/>

        <xsl:variable name="update-xml" as="element()">
            <json:map>
                <json:string key="type">update</json:string>
                <json:array key="updates">
                    <json:map>
                        <json:array key="context"/>
                        <json:map key="operation">
                            <json:string key="type">updateOperation</json:string>
                            <json:string key="subType">modify</json:string>
                            <json:array key="delete"><xsl:sequence select="$delete-pattern"/></json:array>
                            <json:array key="insert"><xsl:sequence select="$insert-pattern"/></json:array>
                            <json:map key="where">
                                <json:string key="type">pattern</json:string>
                                <json:string key="subType">group</json:string>
                                <json:array key="patterns"><xsl:sequence select="$where-pattern"/></json:array>
                            </json:map>
                            <json:map key="from">
                                <json:string key="type">datasetClauses</json:string>
                                <json:array key="clauses"/>
                            </json:map>
                        </json:map>
                    </json:map>
                </json:array>
            </json:map>
        </xsl:variable>
        <xsl:variable name="update-json-string" select="xml-to-json($update-xml)" as="xs:string"/>
        <xsl:variable name="update-json" select="ixsl:call(ixsl:get(ixsl:window(), 'JSON'), 'parse', [ $update-json-string ])"/>
        <xsl:sequence select="ixsl:call($ldh:sparql-generator, 'generate', [ $update-json ])"/>
    </xsl:function>
    
    <!-- generic HTTP client promises (SaxonJS 3) -->

    <xsl:function name="ldh:handle-response" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:sequence select="ldh:handle-response($context, 'response')"/>
    </xsl:function>

    <xsl:function name="ldh:handle-response" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="response-key" as="xs:string"/>

        <xsl:variable name="response" select="$context($response-key)" as="map(*)"/>
        <!-- 429 retries are counted per response key, so each request of a chain gets its own allowance -->
        <xsl:variable name="retries-key" select="$response-key || '-retries'" as="xs:string"/>
        <xsl:variable name="retries" select="($context($retries-key), 0)[1]" as="xs:integer"/>

        <xsl:choose>
            <!-- past the last retry the 429 is handed on like any other error status, for the chain's own error handling -->
            <xsl:when test="$response?status = 429 and $retries lt 8">
                <!-- fetch() lower-cases header names; only the delta-seconds form of Retry-After is honoured -->
                <xsl:variable name="retry-after" select="($response?headers?('retry-after'), $response?headers?('Retry-After'))[. castable as xs:integer][1] ! xs:integer(.)" as="xs:integer?"/>
                <!-- without Retry-After (nginx's limit_req sends none) back off exponentially with jitter: the requests of a
                     burst that are rejected together must not come back together, or they make the next burst. Mean delays
                     1, 2, 4 s, then 8 s for the remaining five, each drawn from 0.5-1.5 times that - about 47 s in all, which
                     lets a rich page finish under a 2 r/s SPARQL limit (five retries, 23 s, dropped requests there) -->
                <xsl:variable name="delay" select="
                  if (exists($retry-after))
                  then $retry-after * 1000
                  else xs:integer(round((1000, 2000, 4000, 8000, 8000, 8000, 8000, 8000)[$retries + 1] * (0.5 + ixsl:call(ixsl:get(ixsl:window(), 'Math'), 'random', []))))" as="xs:integer"/>

                <xsl:sequence select="
                  ixsl:sleep($delay)
                      => ixsl:then(ldh:retry-request(map:put($context, $retries-key, $retries + 1), ?, $response-key))
                "/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="$context"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <xsl:function name="ldh:retry-request" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="sleep-result" as="item()?"/>

        <xsl:sequence select="ldh:retry-request($context, $sleep-result, 'response')"/>
    </xsl:function>

    <xsl:function name="ldh:retry-request" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="sleep-result" as="item()?"/>
        <xsl:param name="response-key" as="xs:string"/>

        <!-- the request that got the 429 is threaded under the key paired with the response ('chart-results-request' for
             'chart-results-response'); 'request' is only the first request of the chain. Re-firing that one handed a chart
             the RDF/XML of its query's document in place of the query results. A step that threads no paired key
             (ldh:view-results-thunk reuses 'request') still falls back to 'request' -->
        <xsl:variable name="request-key" select="replace($response-key, '-response$', '-request')" as="xs:string"/>
        <xsl:variable name="request" select="if ($request-key ne $response-key and map:contains($context, $request-key)) then $context($request-key) else $context('request')"/>

        <xsl:sequence select="
          ixsl:http-request($request)
            => ixsl:then(ldh:rethread-response($context, ?, $response-key))
            => ixsl:then(ldh:handle-response(?, $response-key))
        "/>
    </xsl:function>

    <!-- GET an RDF/XML document through the SaxonJS document pool. A document already in the pool resolves without a
         request (ixsl:doc-fetched only looks at the pool; fn:doc-available would fall back to a synchronous fetch);
         otherwise it is fetched with 'pool': 'xml', so the next caller finds it there. The pool is keyed by the exact
         href, so callers must pass the same ldh:href() result every time.
         'pool' turns an unsuccessful status (a 429, a 404) or a non-XML body into a rejected promise instead of a
         response, which would bypass ldh:handle-response's 429 retry and fail an ixsl:all join; such a request is sent
         again unpooled, so the chain sees the real response as before. Only for documents that are not edited while the
         page is open (ontology documents): the pool keeps what it fetched until saxon:discard-document drops it -->
    <xsl:function name="ldh:http-request-pooled" as="item()*" ixsl:updating="yes">
        <xsl:param name="request" as="map(*)"/>

        <xsl:sequence select="
          if (ixsl:doc-fetched($request?href))
          then ixsl:resolve(ldh:pooled-response($request?href))
          else ixsl:http-request(map:put($request, 'pool', 'xml')) => ixsl:catch(ldh:http-request-unpooled($request, ?))
        "/>
    </xsl:function>

    <!-- the read-only half of ldh:http-request-pooled: answer from the pool when the document is there, otherwise
         request it as before without adding it - for chains that also load documents which are edited in place -->
    <xsl:function name="ldh:http-request-from-pool" as="item()*" ixsl:updating="yes">
        <xsl:param name="request" as="map(*)"/>

        <xsl:sequence select="
          if ($request?method = 'GET' and ixsl:doc-fetched($request?href))
          then ixsl:resolve(ldh:pooled-response($request?href))
          else ixsl:http-request($request)
        "/>
    </xsl:function>

    <!-- partial application, not an inline function: an inline function item built in a loop can capture the loop's
         last value in SaxonJS -->
    <xsl:function name="ldh:http-request-unpooled" as="item()*" ixsl:updating="yes">
        <xsl:param name="request" as="map(*)"/>
        <xsl:param name="error" as="item()*"/>

        <xsl:sequence select="ixsl:http-request($request)"/>
    </xsl:function>

    <!-- a pooled document as the response map a request would have resolved with. Only the body is pooled: the
         documents read this way are definitions (views, queries) whose response headers no caller reads -->
    <xsl:function name="ldh:pooled-response" as="map(*)">
        <xsl:param name="href" as="xs:string"/>

        <xsl:sequence select="map{ 'status': 200, 'message': 'OK', 'media-type': 'application/rdf+xml', 'headers': map{}, 'body': document($href) }"/>
    </xsl:function>

    <!-- what a metadata lookup with an empty VALUES block answers, without sending it -->
    <xsl:function name="ldh:empty-rdf-response" as="map(*)">
        <xsl:variable name="body" as="document-node()">
            <xsl:document>
                <rdf:RDF/>
            </xsl:document>
        </xsl:variable>

        <xsl:sequence select="map{ 'status': 200, 'message': 'OK', 'media-type': 'application/rdf+xml', 'headers': map{}, 'body': $body }"/>
    </xsl:function>

    <xsl:function name="ldh:rethread-response" as="map(*)" ixsl:updating="no">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="response" as="map(*)"/>

        <xsl:sequence select="ldh:rethread-response($context, $response, 'response')"/>
    </xsl:function>

    <xsl:function name="ldh:rethread-response" as="map(*)" ixsl:updating="no">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="response" as="map(*)"/>
        <xsl:param name="response-key" as="xs:string"/>

        <xsl:sequence select="map:merge(($context, map{ $response-key: $response }), map{ 'duplicates': 'use-last' })"/>
    </xsl:function>

    <xsl:function name="ldh:http-request-threaded" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:sequence select="ldh:http-request-threaded($context, 'request', 'response')"/>
    </xsl:function>

    <xsl:function name="ldh:http-request-threaded" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="request-key" as="xs:string"/>
        <xsl:param name="response-key" as="xs:string"/>

        <!-- a request its loader marked empty (a metadata lookup with no URIs to look up) is answered locally -->
        <xsl:sequence select="
          if ($context($request-key || '-empty') = true())
          then ixsl:resolve(ldh:rethread-response($context, ldh:empty-rdf-response(), $response-key))
          else
          ixsl:http-request($context($request-key))
            => ixsl:then(ldh:rethread-response($context, ?, $response-key))
        "/>
    </xsl:function>

    <!-- Async load/set pair for constructor instantiation — builds the constructor SELECT request from
    context('for-class'); the set fn instantiates the fetched constructor texts onto a single instance and
    stores the result at context('constructed-doc'). for-class is relaxed to xs:anyURI* so EDIT chains
    (which derive for-class from the resource's rdf:types and may legitimately have zero) can include this
    step unconditionally — an empty for-class sends an empty VALUES block, the SELECT returns no rows and
    the instantiated document is empty, which downstream merge/instantiate handle as a no-op. -->
    <xsl:function name="ldh:load-constructed-doc" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="for-class" select="$context('for-class')" as="xs:anyURI*"/>
        <xsl:variable name="results-uri" select="ac:build-uri(resolve-uri('ns', lds:base()), map{ 'query': ldh:constructor-query($for-class), 'accept': 'application/sparql-results+xml' })" as="xs:anyURI"/>
        <xsl:variable name="request-uri" select="ldh:href($results-uri, map{})" as="xs:anyURI"/>
        <xsl:variable name="request" select="map{ 'method': 'GET', 'href': $request-uri, 'headers': map{ 'Accept': 'application/sparql-results+xml' } }" as="map(*)"/>
        <xsl:sequence select="map:merge(($context, map{ 'constructed-doc-request': $request }))"/>
    </xsl:function>

    <xsl:function name="ldh:set-constructed-doc" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('constructed-doc-response')" as="map(*)"/>
        <xsl:for-each select="$response">
            <xsl:choose>
                <xsl:when test="?status = 200 and ?media-type = 'application/sparql-results+xml'">
                    <xsl:variable name="texts" select="distinct-values(?body//srx:binding[@name = 'text']/srx:literal)" as="xs:string*"/>
                    <xsl:sequence select="map:merge(($context, map{ 'constructed-doc': ldh:construct-instance($texts, $context('for-class')) }))"/>
                </xsl:when>
                <!-- every step after this one reads the constructed document, so the chain fails here rather than a step later on its absence -->
                <xsl:otherwise>
                    <xsl:sequence select="ldh:response-error(.)"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:for-each>
    </xsl:function>

    <!-- The SPARQL service a block or query names with ldh:service, described in the service's own document. Loaded
         asynchronously, through ldh:handle-response so a 429 is retried, where it used to be a synchronous document() call
         that blocked the page and failed outright on a 429. A description is loaded once per page, as document() loaded it
         once into the document pool: LinkedDataHub.services keeps it for the next block naming the same service.
         Resolves to the context with 'service' set to the service's description - empty when no service is named, or
         when its document does not describe it, which each caller reports or falls back on as it did. -->
    <xsl:function name="ldh:load-service" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="service-uri" as="xs:anyURI?"/>
        <xsl:variable name="services" select="ixsl:get(ixsl:window(), 'LinkedDataHub.services')"/>
        <xsl:variable name="key" select="'`' || $service-uri || '`'" as="xs:string"/>

        <xsl:choose>
            <xsl:when test="empty($service-uri)">
                <xsl:sequence select="ixsl:resolve(map:put($context, 'service', ()))"/>
            </xsl:when>
            <xsl:when test="ixsl:contains($services, $key)">
                <xsl:sequence select="ixsl:resolve(map:put($context, 'service', key('resources', $service-uri, ixsl:get($services, $key))))"/>
            </xsl:when>
            <xsl:otherwise>
                <!-- RDF/XML is asked for explicitly, otherwise the document comes back as HTML -->
                <xsl:variable name="request" select="map{ 'method': 'GET', 'href': ldh:href(ac:document-uri($service-uri), map{ 'accept': 'application/rdf+xml' }, ()), 'headers': map{ 'Accept': 'application/rdf+xml' } }" as="map(*)"/>
                <xsl:variable name="context" select="map:put($context, 'service-request', $request)" as="map(*)"/>
                <xsl:sequence select="
                  ixsl:http-request($request)
                    => ixsl:then(ldh:rethread-response($context, ?, 'service-response'))
                    => ixsl:then(ldh:handle-response(?, 'service-response'))
                    => ixsl:then(ldh:set-service(?, $service-uri))
                "/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- a description that could not be loaded is raised as the failure it is, for the chain's own on-failure, as the
         document() call raised it -->
    <xsl:function name="ldh:set-service" as="map(*)" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="service-uri" as="xs:anyURI"/>
        <xsl:variable name="response" select="$context('service-response')" as="map(*)"/>

        <xsl:choose>
            <xsl:when test="$response?status = 200 and $response?media-type = 'application/rdf+xml'">
                <ixsl:set-property name="{'`' || $service-uri || '`'}" select="$response?body" object="ixsl:get(ixsl:window(), 'LinkedDataHub.services')"/>
                <xsl:sequence select="map:put(map:remove($context, ('service-request', 'service-response', 'service-response-retries')), 'service', key('resources', $service-uri, $response?body))"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ldh:response-error($response)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- the service of the query a view or chart block loaded: its ldh:service, read off the query document in
         context('response'). A response that is not the query document passes through untouched, for the block's own
         response handler to report -->
    <xsl:function name="ldh:load-query-service" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:variable name="response" select="$context('response')" as="map(*)"/>

        <xsl:choose>
            <xsl:when test="$response?status = 200 and $response?media-type = 'application/rdf+xml'">
                <xsl:sequence select="ldh:load-service($context, key('resources', $context('query-uri'), $response?body)/ldh:service/@rdf:resource/xs:anyURI(.))"/>
            </xsl:when>
            <xsl:otherwise>
                <xsl:sequence select="ixsl:resolve($context)"/>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Parallel load/set pair runner. $pairs is a single array whose members are 4-element arrays [load-fn, request-key, response-key, set-fn]; load-fn is a pure context-transformer that populates context($request-key). The helper folds every load-fn over $context (collecting all request specs), fans out one http-request → rethread → handle → set per pair via ixsl:all, then merges all per-branch contexts back into one. ixsl:all is fail-fast — first rejected branch propagates through on-failure of the enclosing chain. -->
    <xsl:function name="ldh:fire-load-set-parallel" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>
        <xsl:param name="pairs" as="array(*)"/>

        <xsl:variable name="ctx-with-requests" as="map(*)" select="
          array:fold-left($pairs, $context, function($ctx as item()*, $pair as item()*) as item()* { $pair?1($ctx) })
        "/>

        <xsl:variable name="promises" as="array(*)" select="
          array {
            for $pair in $pairs?* return
              (: a request its loader marked empty (a metadata lookup with no URIs to look up) is answered locally :)
              if ($ctx-with-requests($pair?2 || '-empty') = true())
              then ixsl:resolve(ldh:rethread-response($ctx-with-requests, ldh:empty-rdf-response(), $pair?3))
                => ixsl:then($pair?4)
              else
              ixsl:http-request($ctx-with-requests($pair?2))
                => ixsl:then(ldh:rethread-response($ctx-with-requests, ?, $pair?3))
                => ixsl:then(ldh:handle-response(?, $pair?3))
                => ixsl:then($pair?4)
          }
        "/>

        <xsl:sequence select="
          ixsl:all($promises)
            => ixsl:then(function($results as item()*) as item()* {
                 array:fold-left($results, $ctx-with-requests, function($acc as item()*, $r as item()*) as item()* {
                   map:merge(($acc, $r), map{ 'duplicates': 'use-last' })
                 })
               })
        "/>
    </xsl:function>

    <!-- The write counterpart of contains-token(): @class with $token present iff $on. Its three uses cover
         everything DOMTokenList offered — add is $on = true(), remove is false(), and the two-argument
         classList.toggle(token, force) IS this function, which is what all but one of the platform's toggles
         were. Paired with ixsl:set-attribute it keeps the whole class-state story in XPath, the same vocabulary
         the match patterns already select on, rather than splitting it between contains-token() on the read
         side and a DOM object on the write side.

         distinct-values, not a concatenation: a token already present keeps its position and is not repeated,
         which is what classList.add promises and what a plain `@class || ' x'` quietly breaks on the second
         call. normalize-space absorbs the separator runs a hand-edited class attribute can carry. -->
    <xsl:function name="ldh:set-token" as="xs:string">
        <xsl:param name="class" as="xs:string?"/>
        <xsl:param name="token" as="xs:string"/>
        <xsl:param name="on" as="xs:boolean"/>
        <xsl:variable name="tokens" select="tokenize(normalize-space($class), ' ')[. ne '']" as="xs:string*"/>

        <xsl:sequence select="string-join(if ($on) then distinct-values(($tokens, $token)) else $tokens[. ne $token], ' ')"/>
    </xsl:function>

    <!-- Raises the busy cursor when an interaction starts async work. Its counterpart is not a matching call at
         every terminal branch but ixsl:finally(ldh:reset-cursor#0) on the chain the work runs in, which settles
         once whatever the outcome: the branch-by-branch resets this replaced were missing from error branches
         (a response that resolved with a 4xx/5xx left the cursor spinning) and duplicated across the success
         ones. Pair every ldh:busy-cursor() with a finally on the promise it precedes. -->
    <xsl:function name="ldh:busy-cursor" as="empty-sequence()" ixsl:updating="yes">
        <ixsl:set-style name="cursor" select="'progress'" object="ixsl:page()//body"/>
    </xsl:function>

    <!-- Promise-chain cleanup callback for ixsl:finally — resets the body cursor. ixsl:finally requires a 0-arg handler and ignores its return value (the original promise outcome flows through to on-failure / on-completion). -->
    <xsl:function name="ldh:reset-cursor" ixsl:updating="yes">
        <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>
    </xsl:function>

    <!-- Composes the seed shape shared by chains whose initial GET is against the edited resource: http-request → rethread → handle → load-edited-resource. After this resolves, context has types/property-uris/object-uris populated and a GET-style type-metadata-request pre-baked, so downstream parallel pairs should use an identity load-fn for type-metadata (otherwise ldh:load-type-metadata would overwrite the request with its POST variant). -->
    <xsl:function name="ldh:fetch-and-load-edited-resource" as="item()*" ixsl:updating="yes">
        <xsl:param name="context" as="map(*)"/>

        <xsl:sequence select="
          ixsl:http-request($context('request'))
            => ixsl:then(ldh:rethread-response($context, ?))
            => ixsl:then(ldh:handle-response#1)
            => ixsl:then(ldh:load-edited-resource#1)
        "/>
    </xsl:function>

    <!-- Reports a chain's failure in the element the chain was working for. A step that rendered its own failure
         raised ldh:HTTPError and needs nothing more; ldh:response-error carries the response, whose status explains
         the failure; anything else is the client failing, and its message is the only detail there is. -->
    <xsl:function name="ldh:promise-failure" ixsl:updating="yes">
        <xsl:param name="host" as="element()*"/> <!-- where the chain reports; ldh:RenderFailure decides how by what the host is -->
        <xsl:param name="title-key" as="xs:string"/> <!-- translations.rdf nodeID naming what the chain was doing -->
        <xsl:param name="error" as="map(*)"/>

        <ixsl:set-style name="cursor" select="'default'" object="ixsl:page()//body"/>

        <!-- the same statement as the cursor reset, made about the page's results regions: a chain that
             died between ldh:begin-view-refresh and the render (a metadata request rejecting, say) would
             otherwise leave results dimmed and inert for the rest of the session. Page-wide rather than
             per-view because the host names where the failure reports, not which region the chain dimmed -
             clearing one that is still legitimately loading only drops the dimming early, which the render
             then repairs -->
        <xsl:for-each select="ixsl:page()//div[contains-token(@class, 'container-results')][contains-token(@class, 'is-busy')]">
            <ixsl:set-attribute name="class" select="ldh:set-token(@class, 'is-busy', false())"/>
            <ixsl:remove-attribute name="aria-busy"/>
        </xsl:for-each>

        <!-- a superseded request is not a failure: aborted by the controller when a navigation started another, or
             cancelled by the browser when the page itself is being left (ixsl:onbeforeunload raises
             LinkedDataHub.unloading; the cancelled fetch rejects as SXJS0009, indistinguishable by code from a network
             failure) -->
        <xsl:if test="not($error?code = 'Q{&ldh;}HTTPError' or $error?code = 'SXJS0008' and starts-with($error?message, 'HTTP request aborted') or ixsl:get(ixsl:window(), 'LinkedDataHub.unloading'))">
            <!-- fn:error's third argument survives into the failure map as the JS error's errorObject -->
            <xsl:variable name="response" select="if ($error?code = 'Q{&ldh;}ResponseError') then ixsl:get($error?error, 'errorObject') else ()" as="map(*)?"/>
            <!-- SaxonJS raises SXJS0008 for a timed-out request and SXJS0009 for one that never got a response -->
            <xsl:variable name="explanation-key" select="if (exists($response)) then ldh:http-error-key($response) else if ($error?code = ('SXJS0008', 'SXJS0009')) then 'http-error-unknown' else 'client-error'" as="xs:string"/>

            <xsl:sequence select="ldh:render-failure($host, $title-key, $explanation-key, $error?message)"/>
        </xsl:if>
    </xsl:function>

    <!-- Reports a failure in its host; ldh:RenderFailure decides how by what the host is, down to whether it reports at
         all - navigation degrades instead (client/navigation.xsl). No host is a caller with nowhere to report, which
         says nothing. -->
    <xsl:function name="ldh:render-failure" as="item()*" ixsl:updating="yes">
        <xsl:param name="host" as="element()*"/>
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:param name="detail" as="xs:string?"/>

        <xsl:apply-templates select="$host" mode="ldh:RenderFailure">
            <xsl:with-param name="title-key" select="$title-key"/>
            <xsl:with-param name="explanation-key" select="$explanation-key"/>
            <xsl:with-param name="detail" select="$detail"/>
        </xsl:apply-templates>
    </xsl:function>

    <!-- Raises a failed response as the rejection of the chain it arrived in, from a step that has no element of its
         own to report into; the chain's ldh:promise-failure knows its host and reads the response back off the error -->
    <xsl:function name="ldh:response-error" as="item()*">
        <xsl:param name="response" as="map(*)"/>

        <xsl:sequence select="error(QName('&ldh;', 'ldh:ResponseError'), ldh:response-detail($response), $response)"/>
    </xsl:function>

    <!-- A failure prepended to its host, whatever the host holds: an action that failed leaves the content it acted on
         in place, and so does a load that failed. The failure it replaces is the host's previous one, so an action
         retried and failed again reports once. -->
    <xsl:template match="*" mode="ldh:RenderFailure">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:param name="detail" as="xs:string?"/>

        <xsl:variable name="failure" as="element()">
            <div class="ldh-failure">
                <xsl:sequence select="ldh:error-alert($title-key, $explanation-key, ())"/>
                <xsl:sequence select="ac:error-detail($detail)"/>
            </div>
        </xsl:variable>
        <xsl:variable name="first" select="*[not(contains-token(@class, 'ldh-failure'))][1]" as="element()?"/>

        <xsl:for-each select="*[contains-token(@class, 'ldh-failure')]">
            <xsl:sequence select="ixsl:call(., 'remove', [])[current-date() lt xs:date('2000-01-01')]"/>
        </xsl:for-each>

        <!-- SaxonJS has no prepend-content method: the failure goes before the host's first child, or into a host that has none -->
        <xsl:choose>
            <xsl:when test="exists($first)">
                <xsl:for-each select="$first">
                    <xsl:result-document href="?." method="ixsl:insert-before">
                        <xsl:sequence select="$failure"/>
                    </xsl:result-document>
                </xsl:for-each>
            </xsl:when>
            <xsl:otherwise>
                <xsl:result-document href="?." method="ixsl:append-content">
                    <xsl:sequence select="$failure"/>
                </xsl:result-document>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- alert() is the last resort, for a host that has left the page by the time its failure reports - a dialog closed
         while its request was in flight. It says what the inline alert would have said, not the upstream text. Ranked
         under navigation (priority 1), which degrades silently whether or not its host is still in the page. -->
    <xsl:template match="*[not(ancestor::body)]" mode="ldh:RenderFailure" priority="0.9">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:variable name="translations" select="ldh:translations()" as="document-node()"/>

        <xsl:sequence select="ixsl:call(ixsl:window(), 'alert', [ ac:label(key('resources', $title-key, $translations)) || '&#xA;' || ac:label(key('resources', $explanation-key, $translations)) ])[current-date() lt xs:date('2000-01-01')]"/>
    </xsl:template>

    <!-- an inline host - a slot in a header or a toolbar - reports as a Tag, the shape its line has room for -->
    <xsl:template match="span" mode="ldh:RenderFailure">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>

        <xsl:result-document href="?." method="ixsl:replace-content">
            <xsl:sequence select="ldh:failure-tag($title-key, $explanation-key)"/>
        </xsl:result-document>
    </xsl:template>

    <!-- a list reports in place of the rows it was waiting for -->
    <xsl:template match="ul" mode="ldh:RenderFailure">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>

        <xsl:sequence select="ldh:render-tree-error(., $title-key, $explanation-key)"/>
    </xsl:template>

    <!-- a form reports in its fieldset, where its submit failures do; one without a fieldset takes the failure the way any
         other host does -->
    <xsl:template match="form[.//fieldset]" mode="ldh:RenderFailure">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:param name="detail" as="xs:string?"/>

        <xsl:sequence select="ldh:render-form-error(., $title-key, $explanation-key, $detail)"/>
    </xsl:template>

    <!-- ERROR UI: the alert and detail builders are shared (imports/default.xsl); what follows composes
         them per client host (block body, modal form) -->

    <!-- The failure a host with one line of room shows: the headline as a negative Tag, the explanation as its title -->
    <xsl:function name="ldh:failure-tag" as="element()">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:variable name="translations" select="ldh:translations()" as="document-node()"/>

        <span class="ac-tag em-quiet co-negative sz-sm ldh-failure" title="{ac:label(key('resources', $explanation-key, $translations))}">
            <span class="msi outline" aria-hidden="true">error</span>
            <span class="ac-tag-lbl">
                <xsl:apply-templates select="key('resources', $title-key, $translations)" mode="ac:label"/>
            </span>
        </span>
    </xsl:function>

    <!-- The sentence that explains a failed response: one the server refused for its length (ldh:ResponseTooLarge) says
         so, where its 502 alone would read as an upstream that could not be reached; any other by its status -->
    <xsl:function name="ldh:http-error-key" as="xs:string">
        <xsl:param name="response" as="map(*)"/>

        <xsl:sequence select="if ($response?body instance of document-node() and $response?body/rdf:RDF/*/rdf:type/@rdf:resource = '&ldh;ResponseTooLarge') then 'http-error-response-too-large' else ac:http-error-key($response?status)"/>
    </xsl:function>

    <!-- The status line and message a failed response contributes to the technical detail. -->
    <xsl:function name="ldh:response-detail" as="xs:string">
        <xsl:param name="response" as="map(*)?"/>

        <xsl:sequence select="string-join(($response?status ! ('HTTP ' || .), $response?message), '&#xA;')"/>
    </xsl:function>

    <!-- The body a block shows when its content could not be loaded (design system: Components → Block states).
         The card and header around this stay as they are - app.css derives the failure ring from the presence
         of .ldh-block-error. Small hosts that are not a block body (facet popover, result count, parallax rows)
         call ldh:error-alert directly, so they cannot ring the card they happen to sit in. -->
    <xsl:function name="ldh:block-error" as="element()">
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:param name="uri" as="xs:anyURI?"/>
        <xsl:param name="response" as="map(*)?"/> <!-- the failed response; its status and message make the technical detail -->

        <div class="ldh-block-error">
            <xsl:sequence select="ldh:error-alert($title-key, $explanation-key, $uri)"/>
            <xsl:sequence select="ac:error-detail(ldh:response-detail($response))"/>
        </div>
    </xsl:function>

    <!-- Replaces a block's content with the failure body. Every block-body error path goes through here: the
         for-each over the container and the replace-content result-document were written out at each of them,
         and $container is a sequence because some callers narrow it (e.g. to the block's div.main) and may
         narrow it to nothing. -->
    <xsl:function name="ldh:render-block-error" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="container" as="element()*"/>
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:param name="uri" as="xs:anyURI?"/>
        <xsl:param name="response" as="map(*)?"/>

        <xsl:for-each select="$container">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <xsl:sequence select="ldh:block-error($title-key, $explanation-key, $uri, $response)"/>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:function>

    <!-- Replaces a list's rows with the alert: a content tree's lazy children, a lookup's suggestions (the drawer's lists
         remove their section instead, client/navigation.xsl). The <ul> stays, so the alert rides in an item indented to
         the rows it stands in for; bare, since a list is a small host rather than a block body. -->
    <xsl:function name="ldh:render-tree-error" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="container" as="element()"/> <!-- the <ul> the rows would have been rendered into -->
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>

        <xsl:for-each select="$container">
            <xsl:result-document href="?." method="ixsl:replace-content">
                <li class="tree-error" style="--depth: {count(ancestor::li)}">
                    <xsl:sequence select="ldh:error-alert($title-key, $explanation-key, ())"/>
                </li>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:function>

    <!-- Appends the same alert to a modal form's fieldset, which is where form-level failures report. No
         .ldh-block-error wrapper: a form is not a block body, and the wrapper is what app.css rings a card on. -->
    <xsl:function name="ldh:render-form-error" as="empty-sequence()" ixsl:updating="yes">
        <xsl:param name="form" as="element()?"/>
        <xsl:param name="title-key" as="xs:string"/>
        <xsl:param name="explanation-key" as="xs:string"/>
        <xsl:param name="detail" as="xs:string?"/>

        <!-- the first fieldset only: a form describing several resources has one per resource, and the failure is the form's -->
        <xsl:for-each select="($form//fieldset)[1]">
            <xsl:result-document href="?." method="ixsl:append-content">
                <xsl:sequence select="ldh:error-alert($title-key, $explanation-key, ())"/>
                <xsl:sequence select="ac:error-detail($detail)"/>
            </xsl:result-document>
        </xsl:for-each>
    </xsl:function>

</xsl:stylesheet>
