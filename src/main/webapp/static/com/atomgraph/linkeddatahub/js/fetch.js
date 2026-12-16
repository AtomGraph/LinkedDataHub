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

  // oidc.js
  var CALLBACK_PATH = "/static/com/atomgraph/linkeddatahub/oidc/callback.html";
  var CLIENT_PATH = "/oidc/client";
  var SCOPE = "openid webid offline_access";
  var SESSION = "ldh.oidc.session";
  var ISSUER = "ldh.oidc.issuer";
  var PENDING = "ldh.oidc.pending.";
  var MESSAGE = "ldh-oidc-callback";
  var SILENT_TIMEOUT = 1e4;
  var TRIED = "ldh.oidc.tried";
  var DB = "ldh-oidc";
  var STORE = "keys";
  var KEY = "dpop";
  var EXPIRY_MARGIN = 3e4;
  var encoder = new TextEncoder();
  var RETRIES = 3;
  async function retrying(send) {
    for (let attempt = 0; ; attempt++) {
      const response = await send();
      if (response.status !== 429 || attempt >= RETRIES) return response;
      const after = Number(response.headers.get("retry-after"));
      await new Promise((resolve) => setTimeout(resolve, Math.min(Number.isFinite(after) && after > 0 ? after * 1e3 : 1e3, 5e3)));
    }
  }
  function base64url(bytes) {
    let binary = "";
    for (const byte of new Uint8Array(bytes)) binary += String.fromCharCode(byte);
    return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }
  function randomString(bytes = 32) {
    return base64url(crypto.getRandomValues(new Uint8Array(bytes)));
  }
  async function challenge(verifier) {
    return base64url(await crypto.subtle.digest("SHA-256", encoder.encode(verifier)));
  }
  function claims(jwt) {
    const payload = jwt.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(payload), (c) => c.charCodeAt(0))));
  }
  function htu(url) {
    const parsed = new URL(url);
    return parsed.origin + parsed.pathname;
  }
  function slashed(issuer) {
    return issuer.endsWith("/") ? issuer : issuer + "/";
  }
  function store() {
    return new Promise((resolve, reject) => {
      const open = indexedDB.open(DB, 1);
      open.onupgradeneeded = () => open.result.createObjectStore(STORE);
      open.onsuccess = () => resolve(open.result);
      open.onerror = () => reject(open.error);
    });
  }
  function stored(db, mode, action) {
    return new Promise((resolve, reject) => {
      const request2 = action(db.transaction(STORE, mode).objectStore(STORE));
      request2.onsuccess = () => resolve(request2.result);
      request2.onerror = () => reject(request2.error);
    });
  }
  var keyPair = null;
  async function keys() {
    if (!keyPair) keyPair = (async () => {
      const db = await store();
      const existing = await stored(db, "readonly", (s) => s.get(KEY));
      if (existing) return existing;
      const generated = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, false, ["sign", "verify"]);
      await stored(db, "readwrite", (s) => s.put(generated, KEY));
      return generated;
    })();
    return keyPair;
  }
  async function proof(method, url, accessToken2) {
    const pair = await keys();
    const { kty, crv, x, y } = await crypto.subtle.exportKey("jwk", pair.publicKey);
    const header = { typ: "dpop+jwt", alg: "ES256", jwk: { kty, crv, x, y } };
    const payload = { jti: crypto.randomUUID(), htm: method.toUpperCase(), htu: htu(url), iat: Math.floor(Date.now() / 1e3) };
    if (accessToken2) payload.ath = base64url(await crypto.subtle.digest("SHA-256", encoder.encode(accessToken2)));
    const input = base64url(encoder.encode(JSON.stringify(header))) + "." + base64url(encoder.encode(JSON.stringify(payload)));
    const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, pair.privateKey, encoder.encode(input));
    return input + "." + base64url(signature);
  }
  function session() {
    try {
      return JSON.parse(localStorage.getItem(SESSION));
    } catch {
      return null;
    }
  }
  function save(issuer, clientId, tokenEndpoint, response, webid) {
    const s = {
      issuer,
      clientId,
      tokenEndpoint,
      webid,
      accessToken: response.access_token,
      expiresAt: Date.now() + (response.expires_in || 300) * 1e3,
      refreshToken: response.refresh_token || null
    };
    localStorage.setItem(SESSION, JSON.stringify(s));
    localStorage.setItem(ISSUER, issuer);
    return s;
  }
  function logout() {
    localStorage.removeItem(SESSION);
    localStorage.removeItem(ISSUER);
  }
  async function configuration(fetch2, issuer) {
    const response = await retrying(() => fetch2(slashed(issuer) + ".well-known/openid-configuration", { credentials: "omit" }));
    if (!response.ok) throw new Error(`The configuration of ${issuer} cannot be read`);
    const config = await response.json();
    if (slashed(config.issuer) !== slashed(issuer)) throw new Error(`The configuration of ${issuer} names another issuer`);
    return config;
  }
  function client(origin) {
    return { clientId: origin + CLIENT_PATH, redirectUri: origin + CALLBACK_PATH };
  }
  async function request(fetch2, issuer, prompt, returnTo) {
    const config = await configuration(fetch2, issuer);
    const { clientId, redirectUri } = client(location.origin);
    const pending = { issuer: config.issuer, tokenEndpoint: config.token_endpoint, verifier: randomString(), state: randomString(16), nonce: randomString(16), returnTo: returnTo || location.href };
    sessionStorage.setItem(PENDING + pending.state, JSON.stringify(pending));
    const url = new URL(config.authorization_endpoint);
    url.search = new URLSearchParams({
      response_type: "code",
      client_id: clientId,
      redirect_uri: redirectUri,
      scope: SCOPE,
      state: pending.state,
      nonce: pending.nonce,
      code_challenge: await challenge(pending.verifier),
      code_challenge_method: "S256",
      ...prompt ? { prompt } : {}
    });
    return { url: url.toString(), pending };
  }
  async function login(fetch2, issuer, { prompt, returnTo } = {}) {
    const { url } = await request(fetch2, issuer, prompt, returnTo);
    location.assign(url);
    return new Promise(() => {
    });
  }
  async function silent(fetch2, issuer) {
    const { url, pending } = await request(fetch2, issuer, "none");
    return new Promise((resolve) => {
      const frame = document.createElement("iframe");
      frame.hidden = true;
      frame.setAttribute("aria-hidden", "true");
      let timer = null;
      const done = (result) => {
        window.removeEventListener("message", listen);
        clearTimeout(timer);
        frame.remove();
        sessionStorage.removeItem(PENDING + pending.state);
        resolve(result);
      };
      const listen = (event) => {
        if (event.origin !== location.origin || event.source !== frame.contentWindow || !event.data || event.data.type !== MESSAGE || event.data.state !== pending.state) return;
        done(event.data.ok ? session() : null);
      };
      window.addEventListener("message", listen);
      frame.addEventListener("load", () => {
        try {
          void frame.contentWindow.location.href;
        } catch {
          done(null);
        }
      });
      timer = setTimeout(() => done(null), SILENT_TIMEOUT);
      frame.src = url;
      (document.body || document.documentElement).appendChild(frame);
    });
  }
  async function callback(fetch2) {
    const params = new URLSearchParams(location.search);
    const state = params.get("state");
    let pending = null;
    try {
      pending = state ? JSON.parse(sessionStorage.getItem(PENDING + state)) : null;
    } catch {
    }
    sessionStorage.removeItem(PENDING + state);
    const framed = window.parent !== window;
    const back = pending && new URL(pending.returnTo, location.origin).origin === location.origin ? pending.returnTo : "/";
    const finish = (ok) => {
      if (framed) window.parent.postMessage({ type: MESSAGE, state, ok }, location.origin);
      else location.replace(back);
    };
    if (!pending || params.get("iss") && slashed(params.get("iss")) !== slashed(pending.issuer)) return finish(false);
    if (params.get("error")) {
      if (params.get("error") !== "login_required" && params.get("error") !== "consent_required")
        console.warn(`Signing in with ${pending.issuer} failed: ${params.get("error")} ${params.get("error_description") || ""}`);
      return finish(false);
    }
    try {
      const { clientId, redirectUri } = client(location.origin);
      const response = await retrying(async () => fetch2(pending.tokenEndpoint, {
        method: "POST",
        credentials: "omit",
        headers: { "Content-Type": "application/x-www-form-urlencoded", DPoP: await proof("POST", pending.tokenEndpoint) },
        body: new URLSearchParams({ grant_type: "authorization_code", code: params.get("code"), redirect_uri: redirectUri, client_id: clientId, code_verifier: pending.verifier })
      }));
      const tokens = await response.json();
      if (!response.ok) throw new Error(tokens.error_description || tokens.error);
      const id = claims(tokens.id_token);
      const audience = [].concat(id.aud);
      if (slashed(id.iss) !== slashed(pending.issuer) || !audience.includes(clientId) || id.nonce !== pending.nonce)
        throw new Error("The ID token is not for this sign-in");
      save(pending.issuer, clientId, pending.tokenEndpoint, tokens, id.webid || id.sub);
      finish(true);
    } catch (error) {
      console.warn(`Signing in with ${pending.issuer} failed`, error);
      finish(false);
    }
  }
  var refreshing = null;
  async function accessToken(fetch2, force = false) {
    const s = session();
    if (!s) return null;
    if (!force && s.expiresAt - EXPIRY_MARGIN > Date.now()) return s.accessToken;
    if (!s.refreshToken) {
      logout();
      return null;
    }
    if (!refreshing) refreshing = (async () => {
      try {
        const response = await retrying(async () => fetch2(s.tokenEndpoint, {
          method: "POST",
          credentials: "omit",
          headers: { "Content-Type": "application/x-www-form-urlencoded", DPoP: await proof("POST", s.tokenEndpoint) },
          body: new URLSearchParams({ grant_type: "refresh_token", refresh_token: s.refreshToken, client_id: s.clientId })
        }));
        if (!response.ok) {
          logout();
          return null;
        }
        return save(s.issuer, s.clientId, s.tokenEndpoint, await response.json(), s.webid).accessToken;
      } catch {
        return null;
      } finally {
        refreshing = null;
      }
    })();
    return refreshing;
  }
  async function authorization(fetch2, method, url) {
    const token = await accessToken(fetch2);
    if (!token) return null;
    return { authorization: "DPoP " + token, dpop: await proof(method, url, token) };
  }
  function tried(issuer) {
    try {
      return JSON.parse(sessionStorage.getItem(TRIED)) || [];
    } catch {
      return [];
    }
  }
  function markTried(issuer) {
    sessionStorage.setItem(TRIED, JSON.stringify([...tried(), slashed(issuer)]));
  }
  function untried(issuer) {
    return issuer && !tried().includes(slashed(issuer));
  }
  async function loggedInAt(fetch2, issuer) {
    try {
      const response = await retrying(() => fetch2(slashed(issuer) + "oidc/session", { credentials: "include", cache: "no-store" }));
      return response.ok ? (await response.json()).webid || null : null;
    } catch {
      return null;
    }
  }
  async function start(fetch2, config) {
    if (!window.crypto || !crypto.subtle || !window.indexedDB) return null;
    const s = session();
    if (config.agent) {
      if (s && s.webid !== config.agent) logout();
      if (s && s.webid === config.agent && await accessToken(fetch2)) return s;
      if (untried(config.issuer)) {
        markTried(config.issuer);
        const signed = await silent(fetch2, config.issuer);
        if (signed && signed.webid === config.agent) return signed;
        if (signed) logout();
      }
      return null;
    }
    if (s && await accessToken(fetch2)) return session();
    if (untried(config.issuer)) {
      markTried(config.issuer);
      if (await loggedInAt(fetch2, config.issuer)) return silent(fetch2, config.issuer);
    }
    const remembered = localStorage.getItem(ISSUER);
    if (remembered && untried(remembered)) {
      markTried(remembered);
      return silent(fetch2, remembered);
    }
    return null;
  }

  // fetch.js
  var RDF_XML = "application/rdf+xml";
  var SPARQL_RESULTS = ["application/sparql-results+xml", "application/sparql-results+json", "text/csv", "text/tab-separated-values"];
  var RDF_ACCEPT = "application/rdf+xml, text/turtle;q=0.9, application/ld+json;q=0.8, application/n-triples;q=0.8, text/html;q=0.1";
  var FOREIGN_HEADERS = ["accept", "accept-language", "content-type", "if-match", "if-none-match", "if-modified-since", "if-unmodified-since"];
  function isRead(method) {
    return ["GET", "HEAD"].includes(String(method || "GET").toUpperCase());
  }
  var MAX_QUERY_URL = 8e3;
  async function queryParams(request2) {
    if (request2.method.toUpperCase() !== "POST") return null;
    const type = baseType(request2.headers.get("content-type"));
    if (type === "application/sparql-query") return "query=" + encodeURIComponent(await request2.clone().text());
    if (type !== "application/x-www-form-urlencoded") return null;
    const form = await request2.clone().text();
    const params = new URLSearchParams(form);
    return params.has("query") && !params.has("update") ? form : null;
  }
  function documentUri(uri) {
    const hash = uri.indexOf("#");
    return hash === -1 ? uri : uri.substring(0, hash);
  }
  function mappedLocation(config, document2) {
    return config.ontologies + document2.replace(/^https?:\/\//, "");
  }
  function route(url, method, config, query = false) {
    const pass = { kind: "pass" };
    const own = config.token && !config.auth ? { kind: "pass", token: true } : pass;
    const read = isRead(method) || query;
    let request2;
    try {
      request2 = new URL(url, config.origin + "/");
    } catch {
      return pass;
    }
    if (request2.origin !== config.origin) return pass;
    if (!request2.searchParams.has("uri")) return own;
    const target = request2.searchParams.get("uri");
    let parsed;
    try {
      parsed = new URL(target);
    } catch {
      return own;
    }
    if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return own;
    if (parsed.origin === config.origin) return own;
    if (config.mapped.includes(documentUri(target)))
      return { kind: "direct", target: mappedLocation(config, documentUri(target)), credentials: "omit", trusted: true };
    if (config.token) {
      const trusted2 = config.trusted.includes(parsed.origin);
      if (trusted2 || !read) return { kind: "direct", target, credentials: "omit", trusted: trusted2, token: true };
      return { kind: "direct", target, credentials: "omit", trusted: false, challenge: true };
    }
    const trusted = config.trusted.includes(parsed.origin);
    return { kind: "direct", target, credentials: trusted && config.auth !== "id-token" ? "include" : "omit", trusted };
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
  var stylesheet = (config, location2) => once(location2, () => fetch(location2).then((response) => {
    if (!response.ok) throw new Error(`Could not load ${location2}: ${response.status}`);
    return response.json();
  }));
  async function transform(config, location2, params, template) {
    const result = await SaxonJS.transform({
      stylesheetInternal: await stylesheet(config, location2),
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
    for (const location2 of config.grddl) {
      const jsonUri = await transform(config, location2, { uri: target }, "json-uri");
      if (!jsonUri) continue;
      const response = await fetch2(jsonUri, { credentials: "omit", headers: { Accept: "application/json" } });
      if (!response.ok) return status(502, "Bad Gateway");
      const gleaned = await transform(config, location2, { json: await response.text(), "request-uri": target });
      return respond(200, "OK", {}, await toRdfXml(config, gleaned, RDF_XML, target), RDF_XML);
    }
    return null;
  }
  async function direct(config, fetch2, request2, decision, authorize) {
    const accept = requestedAccept(request2.url, request2.headers);
    const wantsRdfXml = accepts(accept, RDF_XML);
    if (!decision.trusted && !decision.query && request2.method === "GET" && wantsRdfXml) {
      try {
        const gleaned = await grddl(config, fetch2, decision.target);
        if (gleaned) return gleaned;
      } catch (error) {
        console.warn(`GRDDL failed for ${decision.target}, fetching it as it is`, error);
      }
    }
    const headers = new Headers();
    for (const [name, value] of request2.headers)
      if (decision.trusted || FOREIGN_HEADERS.includes(name)) headers.set(name, value);
    headers.set("accept", decision.trusted || !wantsRdfXml ? accept : RDF_ACCEPT);
    const withToken = async () => {
      const tokened2 = new Headers(headers);
      const auth = authorize ? await authorize(request2.method, decision.target) : null;
      if (auth) for (const [name, value] of Object.entries(auth)) tokened2.set(name, value);
      return tokened2;
    };
    const tokened = decision.token ? await withToken() : headers;
    const body = isRead(request2.method) ? void 0 : await request2.arrayBuffer();
    const send = (sent) => fetch2(decision.target, {
      method: request2.method,
      headers: sent,
      body,
      credentials: decision.credentials,
      // no Referer: an origin answers the request, not the page it came from (a form
      // endpoint such as /clear redirects to its Referer, which would be across origins), and another origin learns
      // nothing of the page
      referrerPolicy: "no-referrer",
      redirect: "follow",
      signal: request2.signal
    });
    let response;
    try {
      try {
        response = await send(tokened);
      } catch (error) {
        if (request2.signal && request2.signal.aborted || !tokened.has("authorization")) throw error;
        response = await send(headers);
      }
    } catch (error) {
      if (request2.signal && request2.signal.aborted) throw error;
      return status(502, "Bad Gateway");
    }
    if (decision.challenge && (response.status === 401 || response.status === 403)) {
      const tokened2 = await withToken();
      if (tokened2.has("authorization"))
        try {
          response = await send(tokened2);
        } catch (error) {
          if (request2.signal && request2.signal.aborted) throw error;
        }
    }
    if (!response.ok || request2.method === "HEAD" || response.status === 204) return response;
    const type = baseType(response.headers.get("content-type"));
    if (decision.trusted && type === RDF_XML || SPARQL_RESULTS.includes(type) || !wantsRdfXml) return response;
    if (isReadable(type)) {
      try {
        const body2 = await toRdfXml(config, await response.text(), type, response.url || decision.target);
        return respond(response.status, response.statusText, response.headers, body2, RDF_XML);
      } catch {
        return type === "text/html" || type === "application/xhtml+xml" ? status(406, "Not Acceptable") : status(502, "Bad Gateway");
      }
    }
    return accepts(accept, type) ? response : status(406, "Not Acceptable");
  }
  function wrap(fetch2, config, tokens) {
    const authorize = tokens ? (method, url) => tokens.authorization(method, url) : null;
    return async function(input, init) {
      const url = input instanceof Request ? input.url : String(input);
      const method = init && init.method || (input instanceof Request ? input.method : "GET");
      let decision = route(url, method, config);
      if (decision.kind === "pass" && !(decision.token && authorize)) return fetch2(input, init);
      let request2 = new Request(input, init);
      const query = decision.kind === "direct" && !isRead(method) ? await queryParams(request2) : null;
      if (query !== null) decision = route(url, method, config, true);
      if (decision.kind === "pass") {
        const auth = await authorize(request2.method, request2.url);
        if (!auth) return fetch2(request2);
        const headers = new Headers(request2.headers);
        for (const [name, value] of Object.entries(auth)) headers.set(name, value);
        return fetch2(new Request(request2, { headers }));
      }
      if (query !== null && decision.kind === "direct" && !decision.trusted) {
        const target = decision.target + (decision.target.includes("?") ? "&" : "?") + query;
        const headers = new Headers(request2.headers);
        headers.delete("content-type");
        decision = { ...decision, query: true };
        if (target.length <= MAX_QUERY_URL) {
          decision.target = target;
          request2 = new Request(request2.url, { method: "GET", headers, signal: request2.signal });
        }
      }
      try {
        return await direct(config, fetch2, request2, decision, authorize);
      } catch (error) {
        if (request2.signal && request2.signal.aborted) throw error;
        console.error(`Could not read ${decision.target}`, error);
        return status(502, "Bad Gateway");
      }
    };
  }
  function syncTarget(url, method, config) {
    if (!isRead(method)) return null;
    const decision = route(url, method, config);
    if (decision.kind !== "direct") return null;
    const target = new URL(decision.target);
    for (const [name, value] of new URL(url, config.origin + "/").searchParams)
      if (name !== "uri" && !target.searchParams.has(name)) target.searchParams.append(name, value);
    return { url: target.href, withCredentials: decision.credentials === "include" || decision.trusted && !!decision.token };
  }
  if (typeof window !== "undefined") {
    const browserFetch = window.fetch.bind(window);
    if (typeof XMLHttpRequest !== "undefined") {
      const open = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url, async, ...rest) {
        const config = window.LDH_FETCH && window.LDH_FETCH.config;
        const target = async === false && config ? syncTarget(String(url), method, config) : null;
        if (!target) return open.apply(this, arguments);
        open.call(this, method, target.url, false, ...rest);
        if (target.withCredentials) this.withCredentials = true;
      };
    }
    const tokens = { authorization: (method, url) => authorization(browserFetch, method, url) };
    window.LDH_FETCH = {
      /**
       * Installs the wrapper, once, with the page's configuration, and settles the page's token session: the returned
       * promise gives the token session's agent, or null, once the client may render.
       */
      configure(config) {
        if (window.LDH_FETCH.config) return window.LDH_FETCH.ready;
        window.LDH_FETCH.config = config;
        config.token = false;
        window.fetch = wrap(browserFetch, config, tokens);
        window.LDH_FETCH.ready = config.issuer ? start(browserFetch, { issuer: config.issuer, agent: config.agent || null }).then((session2) => {
          config.token = !!session2;
          return session2;
        }).catch((error) => {
          console.warn("Could not settle the Solid-OIDC session", error);
          return null;
        }) : Promise.resolve(null);
        return window.LDH_FETCH.ready;
      },
      route
    };
    window.LDH_OIDC = {
      callback: () => callback(browserFetch),
      login: (issuer, options) => login(browserFetch, issuer, options),
      logout,
      session
    };
    if (typeof document !== "undefined")
      document.addEventListener("submit", (event) => {
        const form = event.target;
        if (form instanceof HTMLFormElement && /\/oauth2\/logout$/.test(new URL(form.action, location.href).pathname)) logout();
      }, true);
  }
})();
