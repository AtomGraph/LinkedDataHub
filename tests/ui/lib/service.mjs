// A SPARQL endpoint the page reaches, answered in the browser.
//
// The service fixture (lib/fixtures.mjs, `service`) names serviceEndpoint, an address nothing serves.
// The client sends a query to an endpoint of another origin through the Linked Data proxy -
// ldh:href() rewrites it to `?uri=<endpoint>` on the page's own origin - so the request leaves the
// browser same-origin, and page.route() answers it before it reaches the platform. The suite stays
// off the network, and what the page shows can only have come from here: none of these values is in
// the dataspace.
//
// The answer is picked by the query's form, the way an endpoint would: a SELECT gets result-set XML,
// a DESCRIBE or CONSTRUCT gets RDF/XML. Every query is recorded, so a spec can say the block went to
// this service and not to the dataspace's own.
import { serviceEndpoint } from './fixtures.mjs';

const DCT = 'http://purl.org/dc/terms/';

export const things = [
    // the one thing that links to another: the link a page opened from a service follows (specs/document/blocks/dereferenceable.spec.mjs)
    { uri: 'https://remote.example/things/1', title: 'Remote thing one', kind: 'remote-alpha', related: 'https://remote.example/things/2' },
    { uri: 'https://remote.example/things/2', title: 'Remote thing two', kind: 'remote-alpha' },
    { uri: 'https://remote.example/things/3', title: 'Remote thing three', kind: 'remote-beta' },
];

// How many things there are of each kind, in the order the chart query sorts them.
export const kindCounts = [...new Set(things.map(t => t.kind))].sort()
    .map(kind => ({ kind, count: things.filter(t => t.kind === kind).length }));

const escape = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

const uri = value => `<uri>${escape(value)}</uri>`;
const literal = value => `<literal>${escape(value)}</literal>`;
const integer = value => `<literal datatype="http://www.w3.org/2001/XMLSchema#integer">${value}</literal>`;

function results(vars, rows) {
    return '<?xml version="1.0"?>\n<sparql xmlns="http://www.w3.org/2005/sparql-results#"><head>'
        + vars.map(name => `<variable name="${name}"/>`).join('')
        + '</head><results>'
        + rows.map(row => '<result>'
            + Object.entries(row).map(([name, value]) => `<binding name="${name}">${value}</binding>`).join('')
            + '</result>').join('')
        + '</results></sparql>';
}

// The things a DESCRIBE names: one resource's, or every thing for a DESCRIBE of a pattern (a view's).
function describe(subjects = things) {
    return '<?xml version="1.0"?>\n<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" '
        + `xmlns:dct="${DCT}">`
        + subjects.map(t => `<rdf:Description rdf:about="${escape(t.uri)}">`
            + `<dct:title>${escape(t.title)}</dct:title><dct:description>${escape(t.kind)}</dct:description>`
            + (t.related ? `<dct:relation rdf:resource="${escape(t.related)}"/>` : '')
            + '</rdf:Description>').join('')
        + '</rdf:RDF>';
}

// The query's form, after its prologue.
const form = query => query.replace(/^\s*(PREFIX\s+\S*\s*<[^>]*>|BASE\s*<[^>]*>|#[^\n]*)\s*/gi, '').match(/^\s*(\w+)/)?.[1].toUpperCase();

function answer(query) {
    switch (form(query)) {
        case 'SELECT':
            // The chart's: a count per kind.
            if (/GROUP\s+BY\s+\?kind/i.test(query)) {
                return { contentType: 'application/sparql-results+xml',
                    body: results(['kind', 'things'], kindCounts.map(({ kind, count }) => ({ kind: literal(kind), things: integer(count) }))) };
            }
            return { contentType: 'application/sparql-results+xml',
                body: results(['thing', 'title', 'kind'], things.map(t => ({ thing: uri(t.uri), title: literal(t.title), kind: literal(t.kind) }))) };
        case 'DESCRIBE': {
            // DESCRIBE <resource>, which a link to a resource of a service that describes what it names asks
            const named = query.match(/DESCRIBE\s*<([^>]+)>/i)?.[1];
            return { contentType: 'application/rdf+xml', body: named ? describe(things.filter(t => t.uri === named)) : describe() };
        }
        case 'CONSTRUCT':
            return { contentType: 'application/rdf+xml', body: describe() };
        default:
            return null;
    }
}

// The endpoint itself (a query POSTed to it), or the endpoint with its query in the URL (a GET of
// `?uri=<endpoint>?query=...`, which a link to a resource of a service that describes what it names is). Either by
// `?uri=` on this origin or at the endpoint itself, where js/fetch.js sends a request the client makes of another origin.
const proxied = url => new URL(url).searchParams.get('uri');
const addressed = url => proxied(url) ?? new URL(url).href;
const isServiceRequest = url => addressed(url).split('?')[0] === serviceEndpoint;
// what the endpoint answers another origin with, so that the client can read it
const CORS = { 'access-control-allow-origin': '*' };

// Answers the service's endpoint on this page, and returns the queries it was sent, in order. A query
// of a form it has no answer for is recorded and answered 501, so a spec sees it instead of a hang.
// Only the client's requests are answered: opening a `?uri=` address in the browser loads the
// platform's page first, which then asks for the RDF.
export async function mockService(page) {
    const queries = [];
    await page.route(isServiceRequest, route => {
        const request = route.request();
        if (!['fetch', 'xhr'].includes(request.resourceType())) return route.fallback();
        const query = request.method() === 'POST'
            ? (/x-www-form-urlencoded/.test(request.headers()['content-type'] ?? '')
                ? new URLSearchParams(request.postData() ?? '').get('query')
                : request.postData())
            : new URL(addressed(request.url())).searchParams.get('query');
        queries.push(query ?? '');
        const response = query ? answer(query) : null;
        return response
            ? route.fulfill({ status: 200, headers: CORS, ...response })
            : route.fulfill({ status: 501, headers: CORS, contentType: 'text/plain', body: `No mock answer for: ${query}` });
    });
    return queries;
}
