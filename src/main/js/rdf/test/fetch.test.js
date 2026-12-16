import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import { MAX_QUERY_URL, RDF_ACCEPT, accepts, direct, queryParams, route, syncTarget, wrap } from '../fetch.js';

// The fetch wrapper's decision (route) and what it does with a direct request (direct), on a stub fetch that records
// what it was sent. The conversions themselves are rdf-xml.test.js's and grddl.test.js's.

const PAGE = 'https://localhost:4443';
const config = {
  origin: PAGE,
  trusted: [ PAGE, 'https://admin.localhost:4443', 'https://other.localhost:4443' ],
  mapped: [ 'http://www.w3.org/2000/01/rdf-schema' ],
  ontologies: `${PAGE}/static/ontologies/`,
  auth: 'webid',
  grddl: []
};
const proxied = (target, params = '') => `${PAGE}/some/doc/?uri=${encodeURIComponent(target)}${params}`;

describe('route', () => {
  test('a request that is not a ?uri= request on the page\'s origin is left alone', () => {
    assert.deepEqual(route(`${PAGE}/some/doc/`, 'GET', config), { kind: 'pass' });
    assert.deepEqual(route('https://elsewhere.org/?uri=https://x.org/', 'GET', config), { kind: 'pass' });
  });

  test('a ?uri= the server answers itself is left alone: on the page\'s origin, not http(s), malformed', () => {
    for (const target of [ `${PAGE}/local/`, 'javascript:alert(1)', 'relative/path', 'http://[bad' ])
      assert.deepEqual(route(proxied(target), 'GET', config), { kind: 'pass' }, target);
  });

  test('a mapped document is read from the server\'s copy on the page\'s origin, by its URI without the scheme', () => {
    for (const auth of [ 'webid', 'id-token', null ])
      assert.deepEqual(route(proxied('http://www.w3.org/2000/01/rdf-schema#'), 'GET', { ...config, auth }),
        { kind: 'direct', target: `${PAGE}/static/ontologies/www.w3.org/2000/01/rdf-schema`, credentials: 'omit', trusted: true });
  });

  test('a trusted origin is fetched with credentials, for a read and a write', () => {
    for (const method of [ 'GET', 'PUT', 'PATCH', 'POST', 'DELETE' ])
      assert.deepEqual(route(proxied('https://admin.localhost:4443/acl/'), method, config),
        { kind: 'direct', target: 'https://admin.localhost:4443/acl/', credentials: 'include', trusted: true });
  });

  test('an ID token session reads a trusted origin without credentials, as its cookie is not that origin\'s', () => {
    assert.deepEqual(route(proxied('https://other.localhost:4443/'), 'GET', { ...config, auth: 'id-token' }),
      { kind: 'direct', target: 'https://other.localhost:4443/', credentials: 'omit', trusted: true });
  });

  test('another origin is read without credentials, whoever reads it', () => {
    for (const auth of [ 'webid', 'id-token', null ])
      for (const method of [ 'GET', 'HEAD' ])
        assert.deepEqual(route(proxied('https://dbpedia.org/resource/Copenhagen'), method, { ...config, auth }),
          { kind: 'direct', target: 'https://dbpedia.org/resource/Copenhagen', credentials: 'omit', trusted: false });
  });

  test('a write to another origin without a token goes there with no credentials, whoever writes', () => {
    for (const auth of [ 'webid', 'id-token', null ])
      assert.deepEqual(route(proxied('https://remote.org/doc/'), 'PUT', { ...config, auth }),
        { kind: 'direct', target: 'https://remote.org/doc/', credentials: 'omit', trusted: false });
  });

  test('no document of another origin is left to the page\'s server', () => {
    for (const auth of [ 'webid', 'id-token', null ])
      for (const token of [ false, true ])
        for (const method of [ 'GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE' ])
          for (const target of [ 'https://admin.localhost:4443/x', 'https://remote.org/x' ])
            assert.equal(route(proxied(target), method, { ...config, auth, token }).kind, 'direct', `${auth} ${token} ${method} ${target}`);
  });

  test('credentials go only to a trusted origin', () => {
    const targets = [ 'https://admin.localhost:4443/', 'https://other.localhost:4443/x', 'https://evil.org/', 'http://localhost:4443/', 'https://localhost:4444/' ];
    for (const auth of [ 'webid', 'id-token', null ])
      for (const method of [ 'GET', 'POST', 'PUT' ])
        for (const target of targets) {
          const decision = route(proxied(target), method, { ...config, auth });
          if (decision.credentials === 'include') assert.ok(config.trusted.includes(new URL(target).origin), `${auth} ${method} ${target}`);
        }
  });
});

test('the Accept sent to another origin is CORS-safelisted, so a read needs no preflight', () => {
  assert.ok(RDF_ACCEPT.length <= 128, RDF_ACCEPT.length);
});

describe('accepts', () => {
  test('reads media ranges and refuses q=0', () => {
    assert.ok(accepts('application/rdf+xml', 'application/rdf+xml'));
    assert.ok(accepts('text/*;q=0.5, application/rdf+xml', 'text/turtle'));
    assert.ok(accepts('*/*', 'image/png'));
    assert.ok(!accepts('application/rdf+xml', 'text/turtle'));
    assert.ok(!accepts('text/turtle;q=0', 'text/turtle'));
  });
});

// a fetch that answers with the given response and records the requests it was sent
function stub(answer) {
  const calls = [];
  const fetch = async (url, init) => { calls.push({ url: url instanceof Request ? url.url : String(url), init }); return typeof answer === 'function' ? answer(url, init) : answer; };
  return { fetch, calls };
}

describe('direct', () => {
  test('a trusted origin\'s RDF/XML is relayed as it is, with the client\'s headers and credentials', async () => {
    const body = '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"/>';
    const { fetch, calls } = stub(new Response(body, { headers: { 'content-type': 'application/rdf+xml;charset=UTF-8', etag: '"x"' } }));
    const request = new Request(proxied('https://admin.localhost:4443/doc/', '&accept=application%2Frdf%2Bxml'), { headers: { 'If-None-Match': '"y"', 'X-Custom': 'kept' } });
    const response = await direct(config, fetch, request, route(request.url, 'GET', config));

    assert.equal(await response.text(), body);
    assert.equal(response.headers.get('etag'), '"x"');
    assert.equal(calls[0].url, 'https://admin.localhost:4443/doc/');
    assert.equal(calls[0].init.credentials, 'include');
    assert.equal(calls[0].init.referrerPolicy, 'no-referrer');
    assert.equal(calls[0].init.headers.get('accept'), 'application/rdf+xml');
    assert.equal(calls[0].init.headers.get('x-custom'), 'kept');
  });

  test('another origin is asked for RDF in any syntax, with the conditional headers and no others', async () => {
    const { fetch, calls } = stub(new Response(null, { status: 404 }));
    const request = new Request(proxied('https://remote.org/doc'), { headers: { Accept: 'application/rdf+xml', 'If-None-Match': '"y"', 'X-Custom': 'dropped' } });
    const response = await direct(config, fetch, request, route(request.url, 'GET', config));

    assert.equal(response.status, 404); // an error is relayed as it is
    assert.match(calls[0].init.headers.get('accept'), /^application\/rdf\+xml, text\/turtle/);
    assert.equal(calls[0].init.headers.get('if-none-match'), '"y"');
    assert.equal(calls[0].init.headers.get('x-custom'), null);
    assert.equal(calls[0].init.credentials, 'omit');
  });

  test('an origin that cannot be reached, or does not let this one read it, is a 502', async () => {
    const request = new Request(proxied('https://nocors.org/doc'), { headers: { Accept: 'application/rdf+xml' } });
    const response = await direct(config, async () => { throw new TypeError('Failed to fetch'); }, request, route(request.url, 'GET', config));
    assert.equal(response.status, 502);
  });

  test('SPARQL results and bodies the client did not ask as RDF/XML for are relayed as they are', async () => {
    const results = '<sparql xmlns="http://www.w3.org/2005/sparql-results#"/>';
    const { fetch } = stub(new Response(results, { headers: { 'content-type': 'application/sparql-results+xml' } }));
    const request = new Request(proxied('https://remote.org/sparql'), { method: 'POST', body: 'SELECT * {}', headers: { Accept: 'application/sparql-results+xml', 'Content-Type': 'application/sparql-query' } });
    const response = await direct({ ...config, auth: null }, fetch, request, route(request.url, 'POST', { ...config, auth: null }));
    assert.equal(await response.text(), results);
  });

  test('a non-RDF body the client does not accept is a 406, as the proxy answered', async () => {
    const { fetch } = stub(new Response('png', { headers: { 'content-type': 'image/png' } }));
    const request = new Request(proxied('https://remote.org/image'), { headers: { Accept: 'application/rdf+xml' } });
    const response = await direct(config, fetch, request, route(request.url, 'GET', config));
    assert.equal(response.status, 406);
  });
});

describe('wrap', () => {
  test('passes every request route() leaves alone to the fetch it wraps, as it was given', async () => {
    const { fetch, calls } = stub(new Response('ok'));
    const wrapped = wrap(fetch, config);
    await wrapped(`${PAGE}/doc/`, { method: 'GET' });
    await wrapped(proxied('javascript:alert(1)'));
    assert.deepEqual(calls.map(c => c.url), [ `${PAGE}/doc/`, proxied('javascript:alert(1)') ]);
  });

  test('passes a request it leaves alone on as the very object it was given, whose body a browser then sends as it is', async () => {
    const request = new Request(`${PAGE}/sparql`, { method: 'POST', body: 'SELECT * {}', headers: { 'Content-Type': 'application/sparql-query' } });
    let given;
    await wrap(async input => { given = input; return new Response('ok'); }, config)(request);
    assert.equal(given, request, 'the request was rebuilt');
    assert.equal(given.bodyUsed, false, 'its body was read');
  });

  test('passes a request with a body on with the body unread, as Saxon-JS sends a query', async () => {
    const { fetch, calls } = stub(async (input) => new Response(await input.text()));
    const wrapped = wrap(fetch, config);
    const request = new Request(`${PAGE}/sparql`, { method: 'POST', body: 'SELECT * {}', headers: { 'Content-Type': 'application/sparql-query' } });
    const response = await wrapped(request);
    assert.equal(await response.text(), 'SELECT * {}');
    assert.equal(calls[0].url, `${PAGE}/sparql`);
  });
});

describe('a token session', () => {
  const tokenConfig = { ...config, token: true };
  const tokens = { authorization: async (method, url) => ({ authorization: 'DPoP token', dpop: `proof ${method} ${url}` }) };

  test('sends every other origin\'s request with the token and none of the browser\'s credentials, trusted or not', () => {
    for (const auth of [ 'webid', 'id-token', null ])
      for (const method of [ 'GET', 'PATCH' ]) {
        assert.deepEqual(route(proxied('https://admin.localhost:4443/acl/'), method, { ...tokenConfig, auth }),
          { kind: 'direct', target: 'https://admin.localhost:4443/acl/', credentials: 'omit', trusted: true, token: true });
        assert.deepEqual(route(proxied('https://remote.org/doc/'), method, { ...tokenConfig, auth }),
          method === 'GET' ?
            { kind: 'direct', target: 'https://remote.org/doc/', credentials: 'omit', trusted: false, challenge: true } :
            { kind: 'direct', target: 'https://remote.org/doc/', credentials: 'omit', trusted: false, token: true });
      }
  });

  test('another origin\'s read carries the token only when the origin asks for it', async () => {
    const calls = [];
    const fetch = async (url, init) => {
      calls.push(init.headers.get('authorization'));
      return init.headers.get('authorization') ? new Response('<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"/>', { headers: { 'content-type': 'application/rdf+xml' } }) : new Response(null, { status: 401 });
    };
    const response = await wrap(fetch, tokenConfig, tokens)(proxied('https://remote.org/private/'), { headers: { Accept: 'application/sparql-results+xml' } });
    assert.equal(response.status, 200);
    assert.deepEqual(calls, [ null, 'DPoP token' ]);

    calls.length = 0;
    await wrap(async (url, init) => { calls.push(init.headers.get('authorization')); return new Response('', { headers: { 'content-type': 'text/plain' } }); }, tokenConfig, tokens)(proxied('https://remote.org/public/'), { headers: { Accept: 'text/plain' } });
    assert.deepEqual(calls, [ null ], 'a public read announced the agent');
  });

  test('reads a mapped document from the server\'s copy without the token', () => {
    assert.equal(route(proxied('http://www.w3.org/2000/01/rdf-schema#'), 'GET', tokenConfig).token, undefined);
  });

  test('a page rendered for nobody sends its own origin\'s requests with the token; an authenticated page does not', () => {
    assert.deepEqual(route(`${PAGE}/some/doc/`, 'GET', { ...tokenConfig, auth: null }), { kind: 'pass', token: true });
    assert.deepEqual(route(proxied(`${PAGE}/other/`), 'GET', { ...tokenConfig, auth: null }), { kind: 'pass', token: true });
    assert.deepEqual(route(`${PAGE}/some/doc/`, 'GET', tokenConfig), { kind: 'pass' });
    assert.deepEqual(route('https://elsewhere.org/doc/', 'GET', { ...tokenConfig, auth: null }), { kind: 'pass' });
  });

  test('the direct request carries the token and a proof for the document, and no credentials', async () => {
    const { fetch, calls } = stub(new Response(null, { status: 204 }));
    const wrapped = wrap(fetch, tokenConfig, tokens);
    await wrapped(proxied('https://admin.localhost:4443/acl/'), { method: 'DELETE' });
    assert.equal(calls[0].url, 'https://admin.localhost:4443/acl/');
    assert.equal(calls[0].init.credentials, 'omit');
    assert.equal(calls[0].init.headers.get('authorization'), 'DPoP token');
    assert.equal(calls[0].init.headers.get('dpop'), 'proof DELETE https://admin.localhost:4443/acl/');
  });

  test('the page\'s own request carries the token on a page rendered for nobody', async () => {
    const { fetch, calls } = stub(async (input) => new Response(await input.text()));
    const wrapped = wrap(fetch, { ...tokenConfig, auth: null }, tokens);
    const response = await wrapped(`${PAGE}/sparql`, { method: 'POST', body: 'SELECT * {}' });
    assert.equal(await response.text(), 'SELECT * {}');
    assert.equal(calls.length, 1);
  });

  test('a write another origin refuses is answered with its refusal, and sent nowhere else', async () => {
    const { fetch, calls } = stub(new Response(null, { status: 403 }));
    for (const auth of [ 'webid', null ]) {
      const response = await wrap(fetch, { ...tokenConfig, auth }, tokens)(proxied('https://remote.org/doc/'), { method: 'PATCH', body: 'INSERT DATA {}', headers: { 'Content-Type': 'application/sparql-update' } });
      assert.equal(response.status, 403);
    }
    assert.deepEqual(calls.map(c => c.url), [ 'https://remote.org/doc/', 'https://remote.org/doc/' ]);
  });
});

describe('a token another origin does not let through', () => {
  test('the request is sent again without it, as before tokens', async () => {
    const tokens = { authorization: async () => ({ authorization: 'DPoP token', dpop: 'proof' }) };
    const calls = [];
    const fetch = async (url, init) => {
      calls.push(init.headers.get('authorization'));
      if (init.headers.get('authorization')) throw new TypeError('Failed to fetch'); // the preflight refused DPoP
      return new Response('<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"/>', { headers: { 'content-type': 'application/rdf+xml' } });
    };
    const response = await wrap(fetch, { ...config, token: true, trusted: [ ...config.trusted, 'https://remote.org' ] }, tokens)(proxied('https://remote.org/catalog/'), { headers: { Accept: 'application/sparql-results+xml' } });
    assert.equal(response.status, 200);
    assert.deepEqual(calls, [ 'DPoP token', null ]);
  });
});

describe('a SPARQL query', () => {
  const results = () => new Response('<sparql xmlns="http://www.w3.org/2005/sparql-results#"/>', { headers: { 'content-type': 'application/sparql-results+xml' } });
  const ask = (body, type = 'application/sparql-query') => ({ method: 'POST', body, headers: { 'Content-Type': type, Accept: 'application/sparql-results+xml' } });

  test('is told from a write by its body: a query, or a form with a query and no update', async () => {
    const request = (body, type) => new Request('https://x.org/sparql', { method: 'POST', body, headers: { 'Content-Type': type } });
    assert.equal(await queryParams(request('SELECT * {}', 'application/sparql-query')), 'query=SELECT%20*%20%7B%7D');
    assert.equal(await queryParams(request('query=ASK%7B%7D&default-graph-uri=g', 'application/x-www-form-urlencoded')), 'query=ASK%7B%7D&default-graph-uri=g');
    assert.equal(await queryParams(request('update=CLEAR%20ALL', 'application/x-www-form-urlencoded')), null);
    assert.equal(await queryParams(request('uri=https%3A%2F%2Fx.org%2F', 'application/x-www-form-urlencoded')), null);
    assert.equal(await queryParams(request('INSERT DATA {}', 'application/sparql-update')), null);
  });

  test('reads, whatever its method: another origin gets no token unless it asks, and an authenticated page no proxy', () => {
    assert.deepEqual(route(proxied('https://remote.org/sparql'), 'POST', { ...config, token: true }, true),
      { kind: 'direct', target: 'https://remote.org/sparql', credentials: 'omit', trusted: false, challenge: true });
    for (const auth of [ 'webid', 'id-token', null ])
      assert.deepEqual(route(proxied('https://remote.org/sparql'), 'POST', { ...config, auth }, true),
        { kind: 'direct', target: 'https://remote.org/sparql', credentials: 'omit', trusted: false });
  });

  test('goes to another origin as a GET, with no token, body or content type', async () => {
    const { fetch, calls } = stub(results());
    const tokens = { authorization: async () => ({ authorization: 'DPoP token', dpop: 'proof' }) };
    const response = await wrap(fetch, { ...config, token: true }, tokens)(proxied('https://remote.org/sparql'), ask('SELECT * {}'));
    assert.equal(response.status, 200);
    assert.equal(calls.length, 1);
    assert.equal(calls[0].url, 'https://remote.org/sparql?query=SELECT%20*%20%7B%7D');
    assert.equal(calls[0].init.method, 'GET');
    assert.equal(calls[0].init.body, undefined);
    assert.equal(calls[0].init.headers.get('authorization'), null);
    assert.equal(calls[0].init.headers.get('content-type'), null);
    assert.equal(calls[0].init.headers.get('accept'), 'application/sparql-results+xml');
  });

  test('keeps its form\'s parameters, after the endpoint\'s own', async () => {
    const { fetch, calls } = stub(results());
    await wrap(fetch, config)(proxied('https://remote.org/sparql?x=1'), ask('query=ASK%7B%7D&default-graph-uri=g', 'application/x-www-form-urlencoded'));
    assert.equal(calls[0].url, 'https://remote.org/sparql?x=1&query=ASK%7B%7D&default-graph-uri=g');
  });

  test('stays a POST to a trusted origin, with the browser\'s credentials', async () => {
    const { fetch, calls } = stub(results());
    await wrap(fetch, config)(proxied('https://admin.localhost:4443/sparql'), ask('SELECT * {}'));
    assert.equal(calls[0].url, 'https://admin.localhost:4443/sparql');
    assert.equal(calls[0].init.method, 'POST');
    assert.equal(calls[0].init.credentials, 'include');
  });

  test('too long for a GET, it is a POST with its body', async () => {
    const long = 'SELECT * { ' + '?s ?p ?o . '.repeat(MAX_QUERY_URL / 10) + '}';
    const { fetch, calls } = stub(results());
    const response = await wrap(fetch, config)(proxied('https://remote.org/sparql'), ask(long));
    assert.equal(response.status, 200);
    assert.deepEqual(calls.map(c => c.url), [ 'https://remote.org/sparql' ]);
    assert.equal(calls[0].init.method, 'POST');
    assert.equal(new TextDecoder().decode(calls[0].init.body), long);
  });

  test('a refused GET query is not sent through the proxy', async () => {
    const { fetch, calls } = stub(new Response(null, { status: 403 }));
    const response = await wrap(fetch, config)(proxied('https://remote.org/sparql'), ask('SELECT * {}'));
    assert.equal(response.status, 403);
    assert.equal(calls.length, 1);
  });

  test('an update stays a write', async () => {
    assert.deepEqual(route(proxied('https://remote.org/sparql'), 'POST', { ...config, token: true }, false),
      { kind: 'direct', target: 'https://remote.org/sparql', credentials: 'omit', trusted: false, token: true });
  });
});

describe('a synchronous read', () => {
  test('of another dataspace goes there with the browser\'s credentials, its parameters with it', () => {
    const ns = 'https://admin.localhost:4443/ns?query=DESCRIBE%20%3Chttps%3A%2F%2Fx%3E&accept=application%2Frdf%2Bxml';
    assert.deepEqual(syncTarget(proxied(ns), 'GET', config), { url: ns, withCredentials: true });
    // a token session's request there carries the credentials too: a synchronous request cannot be signed
    assert.deepEqual(syncTarget(proxied(ns), 'GET', { ...config, token: true }), { url: ns, withCredentials: true });
  });

  test('of another origin goes there anonymously, the ?uri= request\'s accept with it', () => {
    assert.deepEqual(syncTarget(proxied('https://remote.org/doc/', '&accept=application%2Frdf%2Bxml'), 'GET', config),
      { url: 'https://remote.org/doc/?accept=application%2Frdf%2Bxml', withCredentials: false });
    assert.equal(syncTarget(proxied('https://remote.org/doc/'), 'GET', { ...config, token: true }).withCredentials, false);
  });

  test('of a mapped document reads the server\'s copy', () => {
    assert.equal(syncTarget(proxied('http://www.w3.org/2000/01/rdf-schema#'), 'GET', config).url.startsWith(`${PAGE}/static/ontologies/www.w3.org/2000/01/rdf-schema`), true);
  });

  test('of anything else, or a write, is left as it was made', () => {
    assert.equal(syncTarget(`${PAGE}/some/doc/`, 'GET', config), null);
    assert.equal(syncTarget(proxied('javascript:alert(1)'), 'GET', config), null);
    assert.equal(syncTarget(proxied('https://remote.org/doc/'), 'PUT', config), null);
  });
});
