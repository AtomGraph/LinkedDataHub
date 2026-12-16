import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { before, describe, test } from 'node:test';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compile, compileRdfXml, parse, resources, run } from './harness.js';

// grddl/youtube.xsl as the client runs it: json-uri names the oEmbed endpoint of a YouTube URI, the initial template
// turns the endpoint's JSON into RDF/XML, which js/rdf.min.js reads and convert/rdf-xml.xsl writes plain.

const here = dirname(fileURLToPath(import.meta.url));
const OEMBED = readFileSync(join(here, 'youtube-oembed.json'), 'utf8');
const VIDEO = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

let youtube, rdfXml;
before(() => {
  youtube = compile(join(resources, 'grddl/youtube.xsl'));
  rdfXml = compileRdfXml();
});

const jsonUri = async uri => {
  const result = await run(youtube, { uri }, 'json-uri');
  return result ?? ''; // an empty sequence is null
};

describe('grddl/youtube.xsl', () => {
  test('json-uri names the oEmbed endpoint of a watch URL and a youtu.be one', async () => {
    assert.equal(await jsonUri(VIDEO), 'https://www.youtube.com/oembed?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ&format=json');
    assert.equal(await jsonUri('http://youtube.com/watch?feature=share&v=abc_-1'), 'https://www.youtube.com/oembed?url=http%3A%2F%2Fyoutube.com%2Fwatch%3Ffeature%3Dshare%26v%3Dabc_-1&format=json');
    assert.equal(await jsonUri('https://youtu.be/dQw4w9WgXcQ'), 'https://www.youtube.com/oembed?url=https%3A%2F%2Fyoutu.be%2FdQw4w9WgXcQ&format=json');
  });

  test('json-uri names nothing for any other URI', async () => {
    for (const uri of [ 'https://www.youtube.com/channel/x', 'https://example.org/watch?v=x', 'https://youtu.be/', 'https://notyoutube.com/watch?v=x' ])
      assert.equal(await jsonUri(uri), '', uri);
  });

  test('the oEmbed JSON becomes plain RDF/XML describing the video', async () => {
    const grddl = await run(youtube, { json: OEMBED, 'request-uri': VIDEO });
    const triples = await parse(grddl, 'application/rdf+xml', VIDEO);
    const plain = await run(rdfXml, { triples: JSON.stringify(triples) });
    const back = await parse(plain, 'application/rdf+xml', VIDEO);

    const objects = p => back.filter(t => t.s.v === VIDEO && t.p.v === p).map(t => t.o.v);
    assert.deepEqual(objects('http://www.w3.org/1999/02/22-rdf-syntax-ns#type'), [ 'https://schema.org/VideoObject' ]);
    assert.deepEqual(objects('https://schema.org/name'), [ 'Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)' ]);
    assert.deepEqual(objects('https://schema.org/embedUrl'), [ 'https://www.youtube.com/embed/dQw4w9WgXcQ?feature=oembed' ]);
    assert.equal(back.length, triples.length);
    assert.ok(plain.includes(`<rdf:Description rdf:about="${VIDEO}">`), plain);
  });
});
