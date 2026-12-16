// The media types the client reads into triples, which both the parsers (index.js) and the fetch wrapper (fetch.js) ask
// about: the wrapper loads the parsers only once a body is in one of them.

// the media types each parser reads, without parameters
export const N3_TYPES = new Map([
  [ 'text/turtle', 'text/turtle' ],
  [ 'application/x-turtle', 'text/turtle' ],
  [ 'application/n-triples', 'application/n-triples' ],
  [ 'text/plain', 'application/n-triples' ], // the N-Triples type before it had its own
  [ 'application/n-quads', 'application/n-quads' ],
  [ 'text/x-nquads', 'application/n-quads' ],
  [ 'application/trig', 'application/trig' ],
  [ 'application/x-trig', 'application/trig' ],
  [ 'text/n3', 'text/n3' ]
]);
export const JSONLD_TYPES = new Set([ 'application/ld+json', 'application/json' ]);
export const RDFXML_TYPES = new Set([ 'application/rdf+xml', 'text/rdf+xml' ]);
export const HTML_TYPES = new Set([ 'text/html', 'application/xhtml+xml' ]);

/** The media type without its parameters, lower-cased. */
export function baseType(mediaType) {
  return (mediaType || '').split(';')[0].trim().toLowerCase();
}

/** Whether a body of this media type can be read into triples. */
export function isReadable(mediaType) {
  const type = baseType(mediaType);
  return N3_TYPES.has(type) || JSONLD_TYPES.has(type) || RDFXML_TYPES.has(type) || HTML_TYPES.has(type);
}
