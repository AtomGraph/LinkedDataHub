import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, before, describe, test } from 'node:test';
import { compile, compileRdfXml, resources } from './harness.js';
import * as parsers from '../index.js';
import { direct, route } from '../fetch.js';

// The wrapper's own conversions, end to end on Saxon-JS: what it answers the client for a document from another origin.
// The SEFs are compiled as the build compiles them, and the wrapper loads them as it loads them in the browser, by fetch.

const require = createRequire(import.meta.url);
const here = dirname(fileURLToPath(import.meta.url));
const PAGE = 'https://localhost:4443';
const OEMBED = readFileSync(join(here, 'youtube-oembed.json'), 'utf8');
let config;
const realFetch = globalThis.fetch;

before(() => {
  globalThis.SaxonJS = require('saxonjs-he');
  globalThis.window = { LDH_RDF: parsers };
  const sefs = { rdfXml: compileRdfXml(), youtube: compile(join(resources, 'grddl/youtube.xsl')) };
  // the wrapper fetches a SEF by its location: here a file
  globalThis.fetch = async location => new Response(readFileSync(location), { headers: { 'content-type': 'application/json' } });
  config = { origin: PAGE, trusted: [ PAGE ], mapped: [], auth: null, rdfXml: sefs.rdfXml, grddl: [ sefs.youtube ] };
});
after(() => { globalThis.fetch = realFetch; delete globalThis.window; });

const proxied = target => `${PAGE}/?uri=${encodeURIComponent(target)}`;
const read = async (target, answer) => {
  const request = new Request(proxied(target), { headers: { Accept: 'application/rdf+xml' } });
  return direct(config, answer, request, route(request.url, 'GET', config));
};

describe('direct, converting', () => {
  test('a Turtle document from another origin comes back as the server\'s RDF/XML', async () => {
    const doc = 'https://remote.org/doc';
    const response = await read(doc, async () => new Response(`<${doc}> <http://purl.org/dc/terms/title> "Remote" .`,
      { headers: { 'content-type': 'text/turtle', link: '<https://remote.org/sparql>; rel="http://www.w3.org/ns/sparql-service-description#endpoint"' } }));
    const body = await response.text();

    assert.equal(response.headers.get('content-type'), 'application/rdf+xml');
    assert.match(body, /<rdf:Description rdf:about="https:\/\/remote.org\/doc"><ns0:title>Remote<\/ns0:title><\/rdf:Description>/);
    assert.match(response.headers.get('link'), /sparql-service-description#endpoint/); // the origin's links stay
  });

  test('a YouTube video is gleaned from its oEmbed JSON', async () => {
    const video = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
    const asked = [];
    const response = await read(video, async url => { asked.push(String(url)); return new Response(OEMBED, { headers: { 'content-type': 'application/json' } }); });
    const body = await response.text();

    assert.deepEqual(asked, [ 'https://www.youtube.com/oembed?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ&format=json' ]);
    assert.match(body, /<rdf:Description rdf:about="https:\/\/www.youtube.com\/watch\?v=dQw4w9WgXcQ">/);
    assert.match(body, /https:\/\/schema.org\/VideoObject/);
  });

  test('a GRDDL stylesheet that fails leaves the document to be fetched as it is', async () => {
    const doc = 'https://remote.org/other';
    const broken = { ...config, grddl: [ '/nonexistent.sef.json' ] };
    const request = new Request(proxied(doc), { headers: { Accept: 'application/rdf+xml' } });
    const response = await direct(broken, async () => new Response(`<${doc}> <http://purl.org/dc/terms/title> "Still read" .`,
      { headers: { 'content-type': 'text/turtle' } }), request, route(request.url, 'GET', broken));
    assert.match(await response.text(), /Still read/);
  });
});
