import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import { RDF_ACCEPT, accepts, direct, route, wrap } from '../fetch.js';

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

  test('an ID token session keeps the proxy for a trusted origin, whose cookie is not its own', () => {
    assert.deepEqual(route(proxied('https://other.localhost:4443/'), 'GET', { ...config, auth: 'id-token' }), { kind: 'pass' });
  });

  test('another origin is read without credentials, whoever reads it', () => {
    for (const auth of [ 'webid', 'id-token', null ])
      for (const method of [ 'GET', 'HEAD' ])
        assert.deepEqual(route(proxied('https://dbpedia.org/resource/Copenhagen'), method, { ...config, auth }),
          { kind: 'direct', target: 'https://dbpedia.org/resource/Copenhagen', credentials: 'omit', trusted: false });
  });

  test('an authenticated write to another origin keeps the proxy, which delegates the agent; an anonymous one goes direct', () => {
    for (const auth of [ 'webid', 'id-token' ])
      assert.deepEqual(route(proxied('https://remote.org/doc/'), 'PUT', { ...config, auth }), { kind: 'pass' });
    assert.equal(route(proxied('https://remote.org/sparql'), 'POST', { ...config, auth: null }).credentials, 'omit');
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

  test('passes a request with a body on with the body unread, as Saxon-JS sends a query', async () => {
    const { fetch, calls } = stub(async (input) => new Response(await input.text()));
    const wrapped = wrap(fetch, config);
    const request = new Request(`${PAGE}/sparql`, { method: 'POST', body: 'SELECT * {}', headers: { 'Content-Type': 'application/sparql-query' } });
    const response = await wrapped(request);
    assert.equal(await response.text(), 'SELECT * {}');
    assert.equal(calls[0].url, `${PAGE}/sparql`);
  });
});
