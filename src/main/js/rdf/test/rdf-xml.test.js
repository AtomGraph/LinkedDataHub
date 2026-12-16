import assert from 'node:assert/strict';
import { before, describe, test } from 'node:test';
import { canonical, compileRdfXml, parse, run } from './harness.js';

// convert/rdf-xml.xsl writes the triples js/rdf.min.js reads as Jena's plain RDF/XML. Each test reads a document,
// writes it, reads the RDF/XML back and compares the triples, and checks the shape the client's stylesheets read.

let sef;
before(() => { sef = compileRdfXml(); });

const BASE = 'https://example.org/doc';

async function roundTrip(text, mediaType) {
  const triples = await parse(text, mediaType, BASE);
  const rdfXml = await run(sef, { triples: JSON.stringify(triples) });
  const back = await parse(rdfXml, 'application/rdf+xml', BASE);
  return { triples, rdfXml, back };
}

describe('convert/rdf-xml.xsl', () => {
  test('a Turtle document round-trips, with languages, datatypes and blank nodes', async () => {
    const { triples, back } = await roundTrip(`
      @prefix ex: <http://example.org/ns#> .
      @prefix xsd: <http://www.w3.org/2001/XMLSchema#> .
      <a> a ex:Thing ; ex:label "x"@en, "y" ; ex:count 3 ; ex:when "2026-12-14"^^xsd:date ;
          ex:part [ ex:name "inner" ; ex:next [ ex:name "deeper" ] ] .
      <b> ex:link <a> .`, 'text/turtle');
    assert.equal(triples.length, 10);
    assert.deepEqual(canonical(back), canonical(triples));
  });

  test('every subject is one rdf:Description, by rdf:about or rdf:nodeID, with node IDs that are XML names', async () => {
    const { rdfXml } = await roundTrip('<a> <http://example.org/p> _:x . _:x <http://example.org/q> <c> . <a> <http://example.org/r> "1" .', 'text/turtle');
    assert.match(rdfXml, /^<\?xml[^>]*>\s*<rdf:RDF /);
    assert.equal((rdfXml.match(/<rdf:Description rdf:about="https:\/\/example.org\/a">/g) || []).length, 1);
    assert.match(rdfXml, /<rdf:Description rdf:nodeID="A0">/);
    assert.match(rdfXml, /<ns0:p rdf:nodeID="A0"\/>/);
    assert.doesNotMatch(rdfXml, /rdf:parseType="Resource"|<rdf:Description[^>]*>\s*<rdf:Description/); // no nesting
  });

  test('rdf:type is a property element, never a typed node', async () => {
    const { rdfXml } = await roundTrip('<a> a <http://schema.org/Thing> .', 'text/turtle');
    assert.match(rdfXml, /<rdf:type rdf:resource="http:\/\/schema.org\/Thing"\/>/);
  });

  test('abbreviated RDF/XML from another origin comes out plain', async () => {
    const { triples, back, rdfXml } = await roundTrip(`<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:s="https://schema.org/">
      <s:VideoObject rdf:about="v"><s:name>T</s:name><s:creator><s:Person><s:name>A</s:name></s:Person></s:creator></s:VideoObject>
    </rdf:RDF>`, 'application/rdf+xml');
    assert.deepEqual(canonical(back), canonical(triples));
    assert.doesNotMatch(rdfXml, /<s:VideoObject|<ns\d:VideoObject /);
  });

  test('JSON-LD round-trips', async () => {
    const { triples, back } = await roundTrip(JSON.stringify({
      '@context': { name: 'http://schema.org/name', knows: { '@id': 'http://schema.org/knows', '@type': '@id' } },
      '@id': 'me', name: [ 'Me', { '@value': 'Moi', '@language': 'fr' } ], knows: 'you'
    }), 'application/ld+json');
    assert.equal(triples.length, 3);
    assert.deepEqual(canonical(back), canonical(triples));
  });

  test('an XML literal is written as rdf:parseType="Literal", text that is not XML as text', async () => {
    const xml = 'http://www.w3.org/1999/02/22-rdf-syntax-ns#XMLLiteral';
    const { rdfXml } = await roundTrip(`<a> <http://example.org/x> "<b xmlns=\\"http://www.w3.org/1999/xhtml\\">bold</b>"^^<${xml}> .
      <a> <http://example.org/y> "<not xml"^^<${xml}> .`, 'text/turtle');
    assert.match(rdfXml, /<ns0:x rdf:parseType="Literal"><b xmlns="http:\/\/www.w3.org\/1999\/xhtml">bold<\/b><\/ns0:x>/);
    assert.match(rdfXml, /<ns0:y rdf:parseType="Literal">&lt;not xml<\/ns0:y>/);
  });

  test('an XML literal keeps its whitespace, which group-sort-triples.xsl\'s xsl:strip-space does not reach', async () => {
    const xml = 'http://www.w3.org/1999/02/22-rdf-syntax-ns#XMLLiteral';
    const { rdfXml } = await roundTrip(`<a> <http://example.org/x> "<p xmlns=\\"http://www.w3.org/1999/xhtml\\"><b>a</b> <i>b</i></p>"^^<${xml}> .`, 'text/turtle');
    assert.ok(rdfXml.includes('<b>a</b> <i>b</i>'), rdfXml);
  });

  test('a predicate with no XML name to end in is left out, the rest written', async () => {
    const { rdfXml, back } = await roundTrip('<a> <http://example.org/1> "no" . <a> <http://example.org/ok> "yes" .', 'text/turtle');
    assert.equal(back.length, 1);
    assert.equal(back[0].p.v, 'http://example.org/ok');
    assert.doesNotMatch(rdfXml, /no</);
  });

  test('the namespace is the IRI up to the longest XML name it ends in', async () => {
    const { rdfXml } = await roundTrip('<a> <http://example.org/v1/term-2.x> "t" .', 'text/turtle');
    assert.match(rdfXml, /xmlns:ns0="http:\/\/example.org\/v1\/"/);
    assert.match(rdfXml, /<ns0:term-2.x>t<\/ns0:term-2.x>/);
  });
});
