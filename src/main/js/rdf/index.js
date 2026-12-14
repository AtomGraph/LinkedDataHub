import { Parser as N3Parser } from 'n3';
import { JsonLdParser } from 'jsonld-streaming-parser';
import { RdfXmlParser } from 'rdfxml-streaming-parser';
import { HTML_TYPES, JSONLD_TYPES, N3_TYPES, RDFXML_TYPES, baseType, isReadable } from './types.js';

// Reads a document the client fetched from another origin into triples, for client/convert/rdf-xml.xsl to write as
// the RDF/XML the stylesheets read. The server did this in the Linked Data proxy (Jena's RIOT registry); the client
// does it now, so the bytes of another origin are parsed in the browser and never on the server.
//
// A triple is plain JSON, which the stylesheet reads with parse-json(): { s, p, o }, each term { t, v } with t one of
// 'iri', 'bnode', 'literal', and a literal's 'lang' or 'dt'. The graph a quad is in is dropped: the stylesheets read
// one graph, and a TriG or N-Quads document's named graphs are read into it as the default graph's are.

function term(node) {
  switch (node.termType) {
    case 'NamedNode': return { t: 'iri', v: node.value };
    case 'BlankNode': return { t: 'bnode', v: node.value };
    case 'Literal': {
      const literal = { t: 'literal', v: node.value };
      if (node.language) literal.lang = node.language;
      else if (node.datatype && node.datatype.value !== 'http://www.w3.org/2001/XMLSchema#string') literal.dt = node.datatype.value;
      return literal;
    }
    default: return null; // a variable or a quoted triple, which RDF/XML cannot write
  }
}

function triples(quads) {
  const out = [];
  for (const quad of quads) {
    const s = term(quad.subject), p = term(quad.predicate), o = term(quad.object);
    if (s && p && o && s.t !== 'literal' && p.t === 'iri') out.push({ s, p, o });
  }
  return out;
}

// a streaming parser fed the whole body, its quads collected
function stream(parser, text) {
  return new Promise((resolve, reject) => {
    const quads = [];
    parser.on('data', quad => quads.push(quad));
    parser.on('error', reject);
    parser.on('end', () => resolve(quads));
    parser.write(text);
    parser.end();
  });
}

// the JSON-LD an HTML page embeds, as HtmlJsonLDReader reads it on the server: every <script type="application/ld+json">
async function htmlJsonLd(text, baseIRI) {
  if (typeof DOMParser === 'undefined') throw new Error('Reading JSON-LD from HTML needs a DOMParser');
  const doc = new DOMParser().parseFromString(text, 'text/html');
  const base = doc.querySelector('base[href]');
  const pageBase = base ? new URL(base.getAttribute('href'), baseIRI).href : baseIRI;
  const scripts = [...doc.querySelectorAll('script[type="application/ld+json"]')];
  if (scripts.length === 0) throw new Error('The HTML page embeds no JSON-LD');

  const quads = [];
  for (const script of scripts) quads.push(...await stream(new JsonLdParser({ baseIRI: pageBase }), script.textContent));
  return quads;
}

/**
 * Reads a body into triples.
 *
 * @param {string} text the body
 * @param {string} mediaType its Content-Type
 * @param {string} baseIRI the URI it was fetched from, which relative IRIs resolve against
 * @returns {Promise<Array<{s: object, p: object, o: object}>>} the triples
 */
export async function parse(text, mediaType, baseIRI) {
  const type = baseType(mediaType);

  if (N3_TYPES.has(type)) return triples(new N3Parser({ baseIRI, format: N3_TYPES.get(type) }).parse(text));
  if (JSONLD_TYPES.has(type)) return triples(await stream(new JsonLdParser({ baseIRI }), text));
  if (RDFXML_TYPES.has(type)) return triples(await stream(new RdfXmlParser({ baseIRI }), text));
  if (HTML_TYPES.has(type)) return triples(await htmlJsonLd(text, baseIRI));

  throw new Error(`No RDF parser for media type '${mediaType}'`);
}

if (typeof window !== 'undefined') {
  window.LDH_RDF = { parse, isReadable, baseType };
}
