// Where the client's requests for documents on other origins go.
//
// The stylesheets address a document on another origin by ?uri= on the page's origin (ldh:href), the address of the
// page that browses it. The server does not serve that document: this wraps window.fetch, which Saxon-JS's
// ixsl:http-request and document() both call, and sends such a request to the document's own origin, reading what comes back into the RDF/XML the stylesheets read (js/rdf.min.js, convert/rdf-xml.xsl,
// GRDDL stylesheets). A request on a trusted origin, one of this deployment's dataspaces, goes with the browser's
// credentials (the client certificate, the origin's own cookie), which ixsl:http-request cannot ask for itself
// (SaxonJS feature #7073). A request on any other origin goes with none.
//
// A page that holds a Solid-OIDC token session (oidc.js) sends its token, and none of the browser's credentials, with
// every request for one of this deployment's dataspaces and with every write; another origin's read gets it only when
// the origin asks (401, 403). A SPARQL query reads, whatever its method, and goes to another origin as a GET where its
// URL is short enough: it needs no preflight, and an instance refuses no GET from another origin, as it may a POST.
// A page the server rendered for nobody, signed in by a token alone, sends it with its own origin's requests too.
//
// Without a token, an ID token session's request on a trusted origin goes with no credentials, as its cookie belongs
// to the page's origin alone, and another origin's write goes with none either: the agent is known there only by a
// token. Every request for another origin's document goes to that origin; none is left to the page's server. A mapped
// URI (a system ontology) is read from the server's copy under /static/ontologies/ (OntologyServlet), its URI without
// the scheme. route() is the decision, and the formal model of the client transcribes it
// (formal/client/LdhClient/Fetch.lean).

import { baseType, isReadable } from './types.js';
import * as oidc from './oidc.js';

const RDF_XML = 'application/rdf+xml';
const SPARQL_RESULTS = [ 'application/sparql-results+xml', 'application/sparql-results+json', 'text/csv', 'text/tab-separated-values' ];
// what a request for RDF/XML accepts from another origin, which may serve RDF in any syntax. At most 128 bytes, the
// longest Accept that is a CORS-safelisted header: a longer one makes every such read a preflight, which many Linked Data
// servers do not answer
export const RDF_ACCEPT = 'application/rdf+xml, text/turtle;q=0.9, application/ld+json;q=0.8, application/n-triples;q=0.8, text/html;q=0.1';
// the request headers sent to another origin: content negotiation, the body's type and the preconditions; any other
// would need the origin to allow it in a preflight
const FOREIGN_HEADERS = [ 'accept', 'accept-language', 'content-type', 'if-match', 'if-none-match', 'if-modified-since', 'if-unmodified-since' ];

/** Whether a method only reads. */
export function isRead(method) {
  return [ 'GET', 'HEAD' ].includes(String(method || 'GET').toUpperCase());
}

// the longest URL a SPARQL query is sent to another origin in: servers commonly accept 8 KB request lines
export const MAX_QUERY_URL = 8000;

/**
 * The query a SPARQL protocol request carries, as the parameters of a GET: a POST with the query as its body, or a form
 * with a query and no update. A query only reads, however it is sent; null for anything else.
 */
export async function queryParams(request) {
  if (request.method.toUpperCase() !== 'POST') return null;
  const type = baseType(request.headers.get('content-type'));
  if (type === 'application/sparql-query') return 'query=' + encodeURIComponent(await request.clone().text());
  if (type !== 'application/x-www-form-urlencoded') return null;
  const form = await request.clone().text();
  const params = new URLSearchParams(form);
  return params.has('query') && !params.has('update') ? form : null;
}

/** A URI without its fragment, as ac:document-uri gives it. */
export function documentUri(uri) {
  const hash = uri.indexOf('#');
  return hash === -1 ? uri : uri.substring(0, hash);
}

/** Where the server serves its copy of a mapped document: its URI without the scheme, under the ontologies path. */
export function mappedLocation(config, document) {
  return config.ontologies + document.replace(/^https?:\/\//, '');
}

/**
 * Where a request goes.
 *
 * @param {string} url the request URL
 * @param {string} method the request method
 * @param {{origin: string, trusted: string[], mapped: string[], ontologies: string, auth: ('webid'|'id-token'|null), token: boolean}} config
 *   the page's origin, this deployment's dataspace origins, the mapped document URIs and where the server serves them,
 *   how the server knows the page's agent, and whether the page holds a token session
 * @param {boolean} query whether the request is a SPARQL query, which reads whatever its method
 * @returns {{kind: 'pass', token?: true} | {kind: 'direct', target: string, credentials: ('include'|'omit'), trusted: boolean, token?: true, challenge?: true}}
 */
export function route(url, method, config, query = false) {
  const pass = { kind: 'pass' };
  // a page the server rendered for nobody knows its agent by the token alone, which its own origin's requests need too
  const own = config.token && !config.auth ? { kind: 'pass', token: true } : pass;

  const read = isRead(method) || query;
  let request;
  try { request = new URL(url, config.origin + '/'); } catch { return pass; }
  if (request.origin !== config.origin) return pass;
  if (!request.searchParams.has('uri')) return own;

  const target = request.searchParams.get('uri');
  let parsed;
  try { parsed = new URL(target); } catch { return own; } // a relative or malformed ?uri= is the server's to answer
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return own; // which it refuses with 400
  if (parsed.origin === config.origin) return own; // a document of the page's own origin
  if (config.mapped.includes(documentUri(target))) // the server's copy, on the page's origin
    return { kind: 'direct', target: mappedLocation(config, documentUri(target)), credentials: 'omit', trusted: true };

  // the agent's own WebID, by its token, and nothing the browser would add: to this deployment's dataspaces and with
  // every write; another origin's read is sent without it first, and with it only when the origin asks (401, 403), so
  // the agent is not announced to every origin the page reads
  if (config.token) {
    const trusted = config.trusted.includes(parsed.origin);
    if (trusted || !read) return { kind: 'direct', target, credentials: 'omit', trusted, token: true };
    return { kind: 'direct', target, credentials: 'omit', trusted: false, challenge: true };
  }

  // without a token, the browser's credentials go to this deployment's dataspaces, except from an ID token session,
  // whose cookie is the page's origin's alone; anything else goes with none
  const trusted = config.trusted.includes(parsed.origin);
  return { kind: 'direct', target, credentials: trusted && config.auth !== 'id-token' ? 'include' : 'omit', trusted };
}

/** The media type a ?uri= request asks for: its accept parameter, which the server reads as the Accept header, or the header. */
export function requestedAccept(url, headers) {
  const param = new URL(url, 'http://localhost/').searchParams.get('accept');
  return param || headers.get('accept') || '*/*';
}

/** Whether an Accept value accepts a media type. */
export function accepts(accept, mediaType) {
  const [ type, subtype ] = mediaType.split('/');
  return accept.split(',').some(range => {
    const [ value, ...params ] = range.trim().split(';');
    if (params.some(p => /^\s*q\s*=\s*0(\.0*)?\s*$/.test(p))) return false;
    const [ t, s ] = value.trim().toLowerCase().split('/');
    return (t === '*' || t === type) && (s === '*' || s === subtype);
  });
}

// what is loaded on first use: the RDF parsers, and the compiled stylesheets
const loaded = new Map();

function once(key, load) {
  if (!loaded.has(key)) loaded.set(key, load().catch(error => { loaded.delete(key); throw error; }));
  return loaded.get(key);
}

function script(src) {
  return new Promise((resolve, reject) => {
    const element = document.createElement('script');
    element.src = src;
    element.onload = resolve;
    element.onerror = () => reject(new Error(`Could not load ${src}`));
    document.head.appendChild(element);
  });
}

const rdf = config => once('rdf', () => window.LDH_RDF ? Promise.resolve(window.LDH_RDF) : script(config.rdfBundle).then(() => window.LDH_RDF));
// a compiled stylesheet, as the JavaScript object stylesheetInternal takes (SaxonJS.getResource's 'json' is an XPath map)
const stylesheet = (config, location) => once(location, () => fetch(location).then(response => {
  if (!response.ok) throw new Error(`Could not load ${location}: ${response.status}`);
  return response.json();
}));

// a stylesheet's result: a named template's as a value, the initial template's as serialized XML
async function transform(config, location, params, template) {
  const result = await SaxonJS.transform({
    stylesheetInternal: await stylesheet(config, location),
    ...(template ? { initialTemplate: template } : {}),
    stylesheetParams: params,
    destination: template ? 'raw' : 'serialized'
  }, 'async');
  return result.principalResult;
}

// a body read into triples and written as RDF/XML in the shape of the server's
async function toRdfXml(config, text, mediaType, base) {
  const triples = await (await rdf(config)).parse(text, mediaType, base);
  return transform(config, config.rdfXml, { triples: JSON.stringify(triples) });
}

// a response to the client, with the headers the origin let it read and the given body and type
function respond(status, statusText, headers, body, mediaType) {
  const out = new Headers(headers);
  out.delete('content-length');
  out.delete('content-encoding');
  if (mediaType) out.set('content-type', mediaType);
  return new Response(body, { status, statusText, headers: out });
}

const status = (code, text) => new Response(null, { status: code, statusText: text });

// the RDF/XML a GRDDL stylesheet gleans from the JSON a URI's API serves, if one of them knows the URI
async function grddl(config, fetch, target) {
  for (const location of config.grddl) {
    const jsonUri = await transform(config, location, { uri: target }, 'json-uri');
    if (!jsonUri) continue;

    const response = await fetch(jsonUri, { credentials: 'omit', headers: { Accept: 'application/json' } });
    if (!response.ok) return status(502, 'Bad Gateway');
    const gleaned = await transform(config, location, { json: await response.text(), 'request-uri': target });
    return respond(200, 'OK', {}, await toRdfXml(config, gleaned, RDF_XML, target), RDF_XML);
  }
  return null;
}

/**
 * The request sent to the document's own origin, and its response read into the RDF/XML the stylesheets read.
 *
 * @param authorize gives the headers that authenticate a request by the page's token, for a decision with a token
 */
export async function direct(config, fetch, request, decision, authorize) {
  const accept = requestedAccept(request.url, request.headers);
  const wantsRdfXml = accepts(accept, RDF_XML);

  if (!decision.trusted && !decision.query && request.method === 'GET' && wantsRdfXml) {
    try {
      const gleaned = await grddl(config, fetch, decision.target);
      if (gleaned) return gleaned;
    } catch (error) {
      console.warn(`GRDDL failed for ${decision.target}, fetching it as it is`, error); // the document may still be RDF
    }
  }

  const headers = new Headers();
  for (const [ name, value ] of request.headers)
    if (decision.trusted || FOREIGN_HEADERS.includes(name)) headers.set(name, value);
  headers.set('accept', decision.trusted || !wantsRdfXml ? accept : RDF_ACCEPT);
  const withToken = async () => {
    const tokened = new Headers(headers);
    const auth = authorize ? await authorize(request.method, decision.target) : null;
    if (auth) for (const [ name, value ] of Object.entries(auth)) tokened.set(name, value);
    return tokened;
  };
  const tokened = decision.token ? await withToken() : headers;

  const body = isRead(request.method) ? undefined : await request.arrayBuffer();
  const send = sent => fetch(decision.target, {
    method: request.method,
    headers: sent,
    body,
    credentials: decision.credentials,
    // no Referer: an origin answers the request, not the page it came from (a form
    // endpoint such as /clear redirects to its Referer, which would be across origins), and another origin learns
    // nothing of the page
    referrerPolicy: 'no-referrer',
    redirect: 'follow',
    signal: request.signal
  });

  let response;
  try {
    try {
      response = await send(tokened);
    } catch (error) {
      // an origin that does not let the token's headers through (its preflight does not allow Authorization and DPoP)
      // fails the request as it fails an unreachable one: it is read as before tokens, with nothing
      if ((request.signal && request.signal.aborted) || !tokened.has('authorization')) throw error;
      response = await send(headers);
    }
  } catch (error) {
    if (request.signal && request.signal.aborted) throw error;
    return status(502, 'Bad Gateway'); // the origin is unreachable, or does not let this one read it
  }

  // the origin asks who reads: the token answers, if the origin lets it through
  if (decision.challenge && (response.status === 401 || response.status === 403)) {
    const tokened = await withToken();
    if (tokened.has('authorization'))
      try {
        response = await send(tokened);
      } catch (error) {
        if (request.signal && request.signal.aborted) throw error;
      }
  }

  // an error is relayed as it is: its body is a diagnostic, not the document
  if (!response.ok || request.method === 'HEAD' || response.status === 204) return response;

  const type = baseType(response.headers.get('content-type'));
  // a document of this deployment is already the server's RDF/XML, and results are read as they are
  if ((decision.trusted && type === RDF_XML) || SPARQL_RESULTS.includes(type) || !wantsRdfXml) return response;

  if (isReadable(type)) {
    try {
      const body = await toRdfXml(config, await response.text(), type, response.url || decision.target);
      return respond(response.status, response.statusText, response.headers, body, RDF_XML);
    } catch {
      // an HTML page with no JSON-LD is a page for people, which the client opens itself; anything else is broken
      return type === 'text/html' || type === 'application/xhtml+xml' ? status(406, 'Not Acceptable') : status(502, 'Bad Gateway');
    }
  }

  return accepts(accept, type) ? response : status(406, 'Not Acceptable');
}

/**
 * Wraps a fetch: a request route() sends to the document's own origin goes there, every other one as it is. The decision
 * reads the URL and the method only: a Request made from another takes over its body, so the one passed on would have
 * none left to send.
 */
export function wrap(fetch, config, tokens) {
  const authorize = tokens ? (method, url) => tokens.authorization(method, url) : null;

  return async function (input, init) {
    const url = input instanceof Request ? input.url : String(input);
    const method = (init && init.method) || (input instanceof Request ? input.method : 'GET');
    let decision = route(url, method, config);
    // a request left alone goes as it was made, its body untouched: a Request made from another takes over its body,
    // which then goes as a stream
    if (decision.kind === 'pass' && !(decision.token && authorize)) return fetch(input, init);

    let request = new Request(input, init);
    // the body of a write sent to another origin is read to tell a SPARQL query, which only reads, from a write. Whether
    // a request reads decides nothing else: a request left to the page's origin is left alone either way
    const query = decision.kind === 'direct' && !isRead(method) ? await queryParams(request) : null;
    if (query !== null) decision = route(url, method, config, true);
    if (decision.kind === 'pass') {
      const auth = await authorize(request.method, request.url);
      if (!auth) return fetch(request);
      const headers = new Headers(request.headers);
      for (const [ name, value ] of Object.entries(auth)) headers.set(name, value);
      return fetch(new Request(request, { headers }));
    }

    // a query to another origin is a GET where its URL is short enough: it needs no preflight, an origin can cache it,
    // and an instance refuses no GET from another origin, as it may refuse a POST (OriginFilter)
    if (query !== null && decision.kind === 'direct' && !decision.trusted) {
      const target = decision.target + (decision.target.includes('?') ? '&' : '?') + query;
      const headers = new Headers(request.headers);
      headers.delete('content-type');
      decision = { ...decision, query: true };
      if (target.length <= MAX_QUERY_URL) {
        decision.target = target;
        request = new Request(request.url, { method: 'GET', headers, signal: request.signal });
      }
    }

    try {
      return await direct(config, fetch, request, decision, authorize);
    } catch (error) {
      if (request.signal && request.signal.aborted) throw error;
      // a failure of the wrapper's own is this request's: the origin could not be read
      console.error(`Could not read ${decision.target}`, error);
      return status(502, 'Bad Gateway');
    }
  };
}

/**
 * Where a synchronous read goes: Saxon-JS's document(), doc() and doc-available() fetch a document missing from its pool
 * with a synchronous XMLHttpRequest, which no fetch wrapper sees. Such a read of a ?uri= request goes where route()
 * sends it, read as it is: the reads that remain synchronous are of this deployment's or another instance's endpoints
 * and documents, which answer in RDF/XML themselves. A synchronous request cannot be signed with the page's token (the
 * key signs asynchronously), so it carries the browser's credentials where route() would send the token, which goes to
 * this deployment's dataspaces only. The ?uri= request's other parameters (accept) go with the document's URI.
 *
 * @returns {{url: string, withCredentials: boolean} | null} null for a request left as it was made
 */
export function syncTarget(url, method, config) {
  if (!isRead(method)) return null;
  const decision = route(url, method, config);
  if (decision.kind !== 'direct') return null;

  const target = new URL(decision.target);
  for (const [ name, value ] of new URL(url, config.origin + '/').searchParams)
    if (name !== 'uri' && !target.searchParams.has(name)) target.searchParams.append(name, value);
  return { url: target.href, withCredentials: decision.credentials === 'include' || (decision.trusted && !!decision.token) };
}

if (typeof window !== 'undefined') {
  const browserFetch = window.fetch.bind(window);

  // a synchronous read of a ?uri= request goes where syncTarget() says, once the page's configuration is known
  if (typeof XMLHttpRequest !== 'undefined') {
    const open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (method, url, async, ...rest) {
      const config = window.LDH_FETCH && window.LDH_FETCH.config;
      const target = async === false && config ? syncTarget(String(url), method, config) : null;
      if (!target) return open.apply(this, arguments);
      open.call(this, method, target.url, false, ...rest);
      if (target.withCredentials) this.withCredentials = true;
    };
  }
  const tokens = { authorization: (method, url) => oidc.authorization(browserFetch, method, url) };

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
      window.LDH_FETCH.ready = config.issuer ?
        oidc.start(browserFetch, { issuer: config.issuer, agent: config.agent || null }).
          then(session => { config.token = !!session; return session; }).
          catch(error => { console.warn('Could not settle the Solid-OIDC session', error); return null; }) :
        Promise.resolve(null);
      return window.LDH_FETCH.ready;
    },
    route
  };
  window.LDH_OIDC = {
    callback: () => oidc.callback(browserFetch),
    login: (issuer, options) => oidc.login(browserFetch, issuer, options),
    logout: oidc.logout,
    session: oidc.session
  };

  // logging out of the login ends the page's token session with it: the provider ends its grants too, but a page
  // signed in by a token on this origin would hold its access token until it expires
  if (typeof document !== 'undefined')
    document.addEventListener('submit', event => {
      const form = event.target;
      if (form instanceof HTMLFormElement && /\/oauth2\/logout$/.test(new URL(form.action, location.href).pathname)) oidc.logout();
    }, true);
}
