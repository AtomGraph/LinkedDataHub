(() => {
  // types.js
  var N3_TYPES = /* @__PURE__ */ new Map([
    ["text/turtle", "text/turtle"],
    ["application/x-turtle", "text/turtle"],
    ["application/n-triples", "application/n-triples"],
    ["text/plain", "application/n-triples"],
    // the N-Triples type before it had its own
    ["application/n-quads", "application/n-quads"],
    ["text/x-nquads", "application/n-quads"],
    ["application/trig", "application/trig"],
    ["application/x-trig", "application/trig"],
    ["text/n3", "text/n3"]
  ]);
  var JSONLD_TYPES = /* @__PURE__ */ new Set(["application/ld+json", "application/json"]);
  var RDFXML_TYPES = /* @__PURE__ */ new Set(["application/rdf+xml", "text/rdf+xml"]);
  var HTML_TYPES = /* @__PURE__ */ new Set(["text/html", "application/xhtml+xml"]);
  function baseType(mediaType) {
    return (mediaType || "").split(";")[0].trim().toLowerCase();
  }
  function isReadable(mediaType) {
    const type = baseType(mediaType);
    return N3_TYPES.has(type) || JSONLD_TYPES.has(type) || RDFXML_TYPES.has(type) || HTML_TYPES.has(type);
  }

  // fetch.js
  var RDF_XML = "application/rdf+xml";
  var SPARQL_RESULTS = ["application/sparql-results+xml", "application/sparql-results+json", "text/csv", "text/tab-separated-values"];
  var RDF_ACCEPT = "application/rdf+xml, text/turtle;q=0.9, application/ld+json;q=0.8, application/n-triples;q=0.8, text/html;q=0.1";
  var FOREIGN_HEADERS = ["accept", "accept-language", "content-type", "if-match", "if-none-match", "if-modified-since", "if-unmodified-since"];
  function isRead(method) {
    return ["GET", "HEAD"].includes(String(method || "GET").toUpperCase());
  }
  function documentUri(uri) {
    const hash = uri.indexOf("#");
    return hash === -1 ? uri : uri.substring(0, hash);
  }
  function mappedLocation(config, document2) {
    return config.ontologies + document2.replace(/^https?:\/\//, "");
  }
  function route(url, method, config) {
    const pass = { kind: "pass" };
    let request;
    try {
      request = new URL(url, config.origin + "/");
    } catch {
      return pass;
    }
    if (request.origin !== config.origin || !request.searchParams.has("uri")) return pass;
    const target = request.searchParams.get("uri");
    let parsed;
    try {
      parsed = new URL(target);
    } catch {
      return pass;
    }
    if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return pass;
    if (parsed.origin === config.origin) return pass;
    if (config.mapped.includes(documentUri(target)))
      return { kind: "direct", target: mappedLocation(config, documentUri(target)), credentials: "omit", trusted: true };
    if (config.trusted.includes(parsed.origin)) {
      if (config.auth === "id-token") return pass;
      return { kind: "direct", target, credentials: "include", trusted: true };
    }
    if (!isRead(method) && config.auth) return pass;
    return { kind: "direct", target, credentials: "omit", trusted: false };
  }
  function requestedAccept(url, headers) {
    const param = new URL(url, "http://localhost/").searchParams.get("accept");
    return param || headers.get("accept") || "*/*";
  }
  function accepts(accept, mediaType) {
    const [type, subtype] = mediaType.split("/");
    return accept.split(",").some((range) => {
      const [value, ...params] = range.trim().split(";");
      if (params.some((p) => /^\s*q\s*=\s*0(\.0*)?\s*$/.test(p))) return false;
      const [t, s] = value.trim().toLowerCase().split("/");
      return (t === "*" || t === type) && (s === "*" || s === subtype);
    });
  }
  var loaded = /* @__PURE__ */ new Map();
  function once(key, load) {
    if (!loaded.has(key)) loaded.set(key, load().catch((error) => {
      loaded.delete(key);
      throw error;
    }));
    return loaded.get(key);
  }
  function script(src) {
    return new Promise((resolve, reject) => {
      const element = document.createElement("script");
      element.src = src;
      element.onload = resolve;
      element.onerror = () => reject(new Error(`Could not load ${src}`));
      document.head.appendChild(element);
    });
  }
  var rdf = (config) => once("rdf", () => window.LDH_RDF ? Promise.resolve(window.LDH_RDF) : script(config.rdfBundle).then(() => window.LDH_RDF));
  var stylesheet = (config, location) => once(location, () => fetch(location).then((response) => {
    if (!response.ok) throw new Error(`Could not load ${location}: ${response.status}`);
    return response.json();
  }));
  async function transform(config, location, params, template) {
    const result = await SaxonJS.transform({
      stylesheetInternal: await stylesheet(config, location),
      ...template ? { initialTemplate: template } : {},
      stylesheetParams: params,
      destination: template ? "raw" : "serialized"
    }, "async");
    return result.principalResult;
  }
  async function toRdfXml(config, text, mediaType, base) {
    const triples = await (await rdf(config)).parse(text, mediaType, base);
    return transform(config, config.rdfXml, { triples: JSON.stringify(triples) });
  }
  function respond(status2, statusText, headers, body, mediaType) {
    const out = new Headers(headers);
    out.delete("content-length");
    out.delete("content-encoding");
    if (mediaType) out.set("content-type", mediaType);
    return new Response(body, { status: status2, statusText, headers: out });
  }
  var status = (code, text) => new Response(null, { status: code, statusText: text });
  async function grddl(config, fetch2, target) {
    for (const location of config.grddl) {
      const jsonUri = await transform(config, location, { uri: target }, "json-uri");
      if (!jsonUri) continue;
      const response = await fetch2(jsonUri, { credentials: "omit", headers: { Accept: "application/json" } });
      if (!response.ok) return status(502, "Bad Gateway");
      const gleaned = await transform(config, location, { json: await response.text(), "request-uri": target });
      return respond(200, "OK", {}, await toRdfXml(config, gleaned, RDF_XML, target), RDF_XML);
    }
    return null;
  }
  async function direct(config, fetch2, request, decision) {
    const accept = requestedAccept(request.url, request.headers);
    const wantsRdfXml = accepts(accept, RDF_XML);
    if (!decision.trusted && request.method === "GET" && wantsRdfXml) {
      try {
        const gleaned = await grddl(config, fetch2, decision.target);
        if (gleaned) return gleaned;
      } catch (error) {
        console.warn(`GRDDL failed for ${decision.target}, fetching it as it is`, error);
      }
    }
    const headers = new Headers();
    for (const [name, value] of request.headers)
      if (decision.trusted || FOREIGN_HEADERS.includes(name)) headers.set(name, value);
    headers.set("accept", decision.trusted || !wantsRdfXml ? accept : RDF_ACCEPT);
    let response;
    try {
      response = await fetch2(decision.target, {
        method: request.method,
        headers,
        body: isRead(request.method) ? void 0 : await request.arrayBuffer(),
        credentials: decision.credentials,
        // no Referer, as the proxy forwarded none: an origin answers the request, not the page it came from (a form
        // endpoint such as /clear redirects to its Referer, which would be across origins), and another origin learns
        // nothing of the page
        referrerPolicy: "no-referrer",
        redirect: "follow",
        signal: request.signal
      });
    } catch (error) {
      if (request.signal && request.signal.aborted) throw error;
      return status(502, "Bad Gateway");
    }
    if (!response.ok || request.method === "HEAD" || response.status === 204) return response;
    const type = baseType(response.headers.get("content-type"));
    if (decision.trusted && type === RDF_XML || SPARQL_RESULTS.includes(type) || !wantsRdfXml) return response;
    if (isReadable(type)) {
      try {
        const body = await toRdfXml(config, await response.text(), type, response.url || decision.target);
        return respond(response.status, response.statusText, response.headers, body, RDF_XML);
      } catch {
        return type === "text/html" || type === "application/xhtml+xml" ? status(406, "Not Acceptable") : status(502, "Bad Gateway");
      }
    }
    return accepts(accept, type) ? response : status(406, "Not Acceptable");
  }
  function wrap(fetch2, config) {
    return async function(input, init) {
      const url = input instanceof Request ? input.url : String(input);
      const method = init && init.method || (input instanceof Request ? input.method : "GET");
      const decision = route(url, method, config);
      if (decision.kind === "pass") return fetch2(input, init);
      const request = new Request(input, init);
      try {
        return await direct(config, fetch2, request, decision);
      } catch (error) {
        if (request.signal && request.signal.aborted) throw error;
        console.error(`Could not read ${decision.target}`, error);
        return status(502, "Bad Gateway");
      }
    };
  }
  if (typeof window !== "undefined") {
    window.LDH_FETCH = {
      /** Installs the wrapper, once, with the page's configuration. */
      configure(config) {
        if (window.LDH_FETCH.config) return;
        window.LDH_FETCH.config = config;
        window.fetch = wrap(window.fetch.bind(window), config);
      },
      route
    };
  }
})();
