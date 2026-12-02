// The documents the specs drive, built with the same ldh CLI that tests/http uses for its
// fixtures. Seeding through the API rather than loading a TriG means the suite behaves
// identically against a virgin CI instance and a lived-in dev one, and that a broken
// create path fails here instead of halfway through a spec.
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { adminBase, endUserBase, ownerKeystore, ownerPassword, remoteAdminBase, remoteEndUserBase } from './stack.mjs';

const slug = 'ui-fixtures';
// Named once, because a pivot onto the container answers with this title and a spec asserts it.
export const containerTitle = 'UI test fixtures';

// What an anonymous reader is granted, as two authorizations rather than one, so each scope is
// legible on its own and either can be dropped without the other. Slugged because the suite
// deletes what it creates - it shares a dev stack and does not snapshot the dataset the way
// tests/http does.
const authSlugs = { documents: `${slug}-public-docs`, endpoint: `${slug}-public-sparql` };

export const publicAuthorizations =
    Object.values(authSlugs).map(name => `${adminBase}acl/authorizations/${name}/`);

// The code sample inside the prose block, which is what the copy control is asserted against.
// Two lines on purpose: the control's claim is that it takes the sample verbatim, and a
// single-line sample would not tell a faithful copy from a trimmed one.
export const proseSample = 'ldh create container --slug fixtures\nldh --help';
export const proseSection = 'fixture-section';

export const fixtures = {
    container: `${endUserBase}${slug}/`,
    // The control. No authorization the suite creates ever targets it, so its anonymous 403
    // is what proves the instance grants nothing by default - and what an anonymous denial
    // assertion is written against. Every grant the suite makes must stay document-scoped
    // (`--to`), never class-scoped (`--to-all-in dh:Item`), or this document is caught by it.
    //
    // A sibling of the container, NOT a child of it: document-tree counts the container's
    // children against itemCount, and a 26th child fails it. Nothing counts the root's.
    private: `${endUserBase}${slug}-private/`,
    // Fragment URIs of the resources inside the container document. Passing --uri keeps
    // them addressable, so a spec can name the block it is asserting about instead of
    // fishing for the nth card on the page.
    query: `${endUserBase}${slug}/#items-query`,
    view: `${endUserBase}${slug}/#items-view`,
    // The view as CONTENT, for the same reason as chartBlock below: an ldh:View is data until an
    // Object block names it. Without this wrapper the fixture view existed in the graph and rendered
    // nowhere - the only view blocks on the page were the built-in children view's, whose query knows
    // nothing of ?kind, so the facet the kinds below exist for was never on the page to be driven.
    viewBlock: `${endUserBase}${slug}/#view-block`,
    // Counted by kind, because a bar chart's value axis must be numeric - see chartQuery below.
    chartQuery: `${endUserBase}${slug}/#kinds-query`,
    chart: `${endUserBase}${slug}/#items-chart`,
    // The chart as CONTENT. A ldh:ResultSetChart is data until something puts it in the
    // document's rdf:_N list, and only ldh:Object and ldh:XHTML may be values there - so a chart
    // reaches the page wrapped in an Object, exactly as the built-in children view is. Without
    // this the chart existed in the graph and rendered nowhere, which is how a spec asserting on
    // .chart-controls came to wait 30s for an element that could never appear.
    chartBlock: `${endUserBase}${slug}/#chart-block`,
    prose: `${endUserBase}${slug}/#prose-block`,
    object: `${endUserBase}${slug}/#object-block`,
    // The query block, in a document of its own. Seeding it into the container failed every spec on
    // that page: YASQE fetches http://prefix.cc/popular/all.file.json for prefix completion, plain
    // HTTP from an HTTPS page, and the mixed-content error it logs is exactly what lib/console.mjs
    // fails a page on. A sibling of the container, like `private`, so the container's child count
    // holds; the query it wraps is the container's, dereferenced across documents like any other.
    queryDocument: `${endUserBase}${slug}-query/`,
    queryBlock: `${endUserBase}${slug}-query/#query-block`,
    // The host of a resource embedded from ANOTHER dataspace. Every other object block on these
    // pages names a resource of this origin, which the browser fetches directly; this one names
    // remoteDocument(), which it can only reach through the Linked Data proxy - the path on which
    // the platform's own identity, not the reader's, once decided whether the block could be
    // edited. A document of its own, like queryDocument, so the container's block and child counts
    // hold; a sibling of the container, so the document tree's item count does too.
    remoteHost: `${endUserBase}${slug}-remote/`,
    remoteBlock: `${endUserBase}${slug}-remote/#remote-block`,
    // A chart of several series, in a document of its own so the container's block count holds.
    // ldh:seriesVarName is multi-valued and RDF keeps no order among the values, so the chart has to
    // take its column order from the query's projection; see seriesQuery below.
    seriesDocument: `${endUserBase}${slug}-series/`,
    seriesQuery: `${endUserBase}${slug}-series/#measures-query`,
    seriesChart: `${endUserBase}${slug}-series/#measures-chart`,
    seriesBlock: `${endUserBase}${slug}-series/#measures-block`,
    // Queries that name a SPARQL service of their own (ldh:service) instead of the dataspace's, and
    // the query, view and chart blocks over them. The service's endpoint is serviceEndpoint below,
    // which nothing serves: lib/service.mjs answers it in the browser. A document of its own, like
    // queryDocument, so the container's block and child counts hold.
    serviceDocument: `${endUserBase}${slug}-service/`,
    service: `${endUserBase}${slug}-service/#service`,
    serviceQuery: `${endUserBase}${slug}-service/#things-query`,
    serviceQueryBlock: `${endUserBase}${slug}-service/#query-block`,
    serviceView: `${endUserBase}${slug}-service/#things-view`,
    serviceViewBlock: `${endUserBase}${slug}-service/#view-block`,
    serviceChartQuery: `${endUserBase}${slug}-service/#kinds-query`,
    serviceChart: `${endUserBase}${slug}-service/#kinds-chart`,
    serviceChartBlock: `${endUserBase}${slug}-service/#chart-block`,
    // The same endpoint described by a service that says the resources its results name have no documents
    // (ldh:dereferenceable false), and a view over a query naming it: its links are DESCRIBEs on the service.
    describingDocument: `${endUserBase}${slug}-describing/`,
    describingService: `${endUserBase}${slug}-describing/#service`,
    describingQuery: `${endUserBase}${slug}-describing/#things-query`,
    describingView: `${endUserBase}${slug}-describing/#things-view`,
    describingViewBlock: `${endUserBase}${slug}-describing/#view-block`,
    // A view over the deployment's dataspaces: its query names the public dataspace context as its service, which
    // answers SPARQL - the real endpoint, `${endUserBase}context`, not a mock.
    contextDocument: `${endUserBase}${slug}-context/`,
    contextService: `${endUserBase}${slug}-context/#service`,
    contextQuery: `${endUserBase}${slug}-context/#dataspaces-query`,
    contextView: `${endUserBase}${slug}-context/#dataspaces-view`,
    contextViewBlock: `${endUserBase}${slug}-context/#view-block`,
};

// The endpoint the service fixture names. `.example` is reserved and never resolves, so a request
// the browser-side mock does not answer fails instead of reaching a real endpoint.
export const serviceEndpoint = 'https://sparql.example/sparql';

// The embedded resource itself, in the second end-user dataspace the preflight resolved. Functions
// rather than entries above because that dataspace is known only once globalSetup has run.
export const remoteDocument = () => `${remoteEndUserBase()}${slug}-remote/`;
export const remoteDocumentTitle = 'Fixture remote document';
// What lets an anonymous reader see it: a grant in the remote dataspace's OWN admin, since access to
// a document is decided by the dataspace it lives in, not by the one embedding it.
const remoteAuthSlug = `${slug}-remote-public`;
export const remoteAuthorization = () => `${remoteAdminBase()}acl/authorizations/${remoteAuthSlug}/`;

// Enough children that the default 20-row page is not the last one, so the pager has a
// second page to go to. Lowerable for a slow runner.
export const itemCount = Number(process.env.UI_TESTS_ITEMS ?? 25);

// Three repeating values so a facet over ?kind has something to filter by. A facet whose
// values are all distinct is as dead a control as one whose values are all the same.
// Assigned by index modulo three, so the count per kind is a function of itemCount - a spec
// that filters to one kind can say how many rows it expects rather than "fewer".
export const kinds = ['alpha', 'beta', 'gamma'];
export const kindCount = kind => itemNumbers().filter(n => itemKind(n) === kind).length;

// Every fixture URI is a pure function of the slug and the index. globalSetup runs in the
// main process and the specs run in workers, so nothing recorded during seeding survives
// to be read by a test - a URI a spec needs has to be derivable, not remembered.
export const itemSlug = n => `item-${String(n).padStart(2, '0')}`;
export const itemUri = n => `${fixtures.container}${itemSlug(n)}/`;

// The one item an anonymous reader may read, paired with fixtures.private, which nobody may.
// Assigned here rather than in the literal above because it is derived from itemUri, and named
// so a spec says what it means instead of rediscovering that item 1 happens to be the granted
// one. An item and not the container: the container renders a paged view, and a view is only
// as readable as the endpoint behind it.
fixtures.readable = itemUri(1);
export const itemTitle = n => `Fixture item ${String(n).padStart(2, '0')}`;
export const itemKind = n => kinds[n % kinds.length];
export const itemNumbers = () => Array.from({ length: itemCount }, (_, i) => i + 1);

function ldhEnv() {
    return {
        ...process.env,
        LDH_CERT_FILE: ownerKeystore,
        LDH_CERT_PASSWORD: ownerPassword(),
        LDH_BASE: endUserBase,
    };
}

// stdin, because `ldh patch` takes its SPARQL update that way and nothing else does.
export function ldh(args, { allowFailure = false, stdin } = {}) {
    return new Promise((resolve, reject) => {
        const child = spawn('ldh', args, {
            env: ldhEnv(),
            stdio: [stdin === undefined ? 'ignore' : 'pipe', 'pipe', 'pipe'],
        });
        if (stdin !== undefined) child.stdin.end(stdin);
        let out = '', err = '';
        child.stdout.on('data', chunk => out += chunk);
        child.stderr.on('data', chunk => err += chunk);
        child.on('error', reject);
        child.on('close', code => {
            if (code === 0 || allowFailure) resolve({ code, stdout: out.trim(), stderr: err.trim() });
            else reject(new Error(`ldh ${args.join(' ')}\n  exit ${code}\n  ${err.trim()}`));
        });
    });
}

// ldh starts a JVM per invocation, so 25 items serially is 25 cold starts. The cap keeps
// the instance from being hit by 25 concurrent PUTs at once.
async function inBatches(inputs, limit, worker) {
    const results = [];
    for (let i = 0; i < inputs.length; i += limit) {
        results.push(...await Promise.all(inputs.slice(i, i + limit).map(worker)));
    }
    return results;
}

// `sioc:has_container`, not `sioc:has_parent`. An item created in a container states the former;
// the latter is the document hierarchy's predicate and no item carries it, so this query matched
// nothing for as long as it existed - and nothing noticed, because the only thing rendering it was
// a chart nobody asserted had drawn. Measured 2026-09-25 against the endpoint: 0 rows before, 25
// after.
const query = `PREFIX  sioc: <http://rdfs.org/sioc/ns#>
PREFIX  dct:  <http://purl.org/dc/terms/>

SELECT DISTINCT  ?item ?title ?kind
WHERE
  { GRAPH ?g
      { ?item  sioc:has_container  <${fixtures.container}> ;
               dct:title        ?title ;
               dct:description  ?kind
      }
  }
ORDER BY ?title`;

// The chart's own query, and the reason it is not the view's. A bar chart's value axis has to be
// numeric - Google Charts refuses a string column outright ("Data column(s) for axis #0 cannot be
// of type string") - so plotting ?title against ?kind draws nothing however many rows come back.
// What these items can be charted BY is how many of each kind there are, which is an aggregate,
// and an aggregate is the wrong shape for the view that lists them. So: two queries, one each.
//
// Two numeric columns, not one. The series control is a choice between value columns, and with a
// single one it can only be left as it is - so the title lengths are summed as a second measure.
// Every title is the same length, which makes ?chars a fixed multiple of ?items: a different scale
// on the value axis, and a different axis title, is what a series change has to show.
const chartQuery = `PREFIX  sioc: <http://rdfs.org/sioc/ns#>
PREFIX  dct:  <http://purl.org/dc/terms/>

SELECT  ?kind (COUNT(?item) AS ?items) (SUM(STRLEN(?title)) AS ?chars)
WHERE
  { GRAPH ?g
      { ?item  sioc:has_container  <${fixtures.container}> ;
               dct:title           ?title ;
               dct:description     ?kind
      }
  }
GROUP BY ?kind
ORDER BY ?kind`;

// Four series, so that a chart ordering them by anything but the projection matches it by chance
// one time in 24 rather than one in two. Projected in this order, declared in the reverse.
export const seriesProjection = ['items', 'chars', 'shortest', 'longest'];

const seriesQuery = `PREFIX  sioc: <http://rdfs.org/sioc/ns#>
PREFIX  dct:  <http://purl.org/dc/terms/>

SELECT  ?kind (COUNT(?item) AS ?items) (SUM(STRLEN(?title)) AS ?chars) (MIN(STRLEN(?title)) AS ?shortest) (MAX(STRLEN(?title)) AS ?longest)
WHERE
  { GRAPH ?g
      { ?item  sioc:has_container  <${fixtures.container}> ;
               dct:title           ?title ;
               dct:description     ?kind
      }
  }
GROUP BY ?kind
ORDER BY ?kind`;

// The service fixture's queries. Whatever they match is decided by lib/service.mjs, which answers
// them; they are written as queries a real store of such things would answer, so the page has the
// variables to render: resources for the view, a category and a number for the chart.
// The deployment's end-user dataspaces, as the public context describes them
export const contextQuery = `PREFIX lds: <https://w3id.org/atomgraph/linkeddatahub/dataspaces#>

SELECT DISTINCT ?dataspace
WHERE { ?dataspace a lds:EndUserDataspace }`;

const serviceQuery = `PREFIX  dct:  <http://purl.org/dc/terms/>

SELECT  ?thing ?title ?kind
WHERE
  { GRAPH ?g
      { ?thing  dct:title        ?title ;
                dct:description  ?kind
      }
  }
ORDER BY ?title`;

const serviceChartQuery = `PREFIX  dct:  <http://purl.org/dc/terms/>

SELECT  ?kind (COUNT(?thing) AS ?things)
WHERE
  { GRAPH ?g
      { ?thing  dct:description  ?kind }
  }
GROUP BY ?kind
ORDER BY ?kind`;

export async function seed() {
    const container = await ldh(['create', 'container',
        '--parent', endUserBase, '--title', containerTitle, '--slug', slug]);
    if (container.stdout !== fixtures.container) {
        throw new Error(`Expected the container at ${fixtures.container}, got ${container.stdout}`);
    }

    await inBatches(itemNumbers(), 6, n => ldh(['create', 'item',
        '--container', fixtures.container,
        '--title', itemTitle(n),
        '--description', itemKind(n),
        '--slug', itemSlug(n)]));

    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Never granted',
        '--slug', `${slug}-private`]);

    const queryFile = join(mkdtempSync(join(tmpdir(), 'ui-tests-')), 'items.rq');
    writeFileSync(queryFile, query);

    await ldh(['add', 'select', '--title', 'Fixture items',
        '--uri', fixtures.query, '--query-file', queryFile, fixtures.container]);
    await ldh(['add', 'view', '--title', 'Fixture items view',
        '--uri', fixtures.view, '--query', fixtures.query, fixtures.container]);
    const chartQueryFile = join(mkdtempSync(join(tmpdir(), 'ui-tests-')), 'kinds.rq');
    writeFileSync(chartQueryFile, chartQuery);
    await ldh(['add', 'select', '--title', 'Fixture item kinds',
        '--uri', fixtures.chartQuery, '--query-file', chartQueryFile, fixtures.container]);

    await ldh(['add', 'result-set-chart', '--title', 'Fixture items chart',
        '--uri', fixtures.chart, '--query', fixtures.chartQuery,
        '--chart-type', 'https://w3id.org/atomgraph/client#BarChart',
        '--category-var-name', 'kind', '--series-var-name', 'items', fixtures.container]);
    await ldh(['add', 'xhtml-block', '--title', 'Fixture prose', '--uri', fixtures.prose,
        '--value', `<div xmlns="http://www.w3.org/1999/xhtml"><h2 id="${proseSection}">Fixture section</h2><p>Prose block fixture.</p><pre>${proseSample}</pre></div>`,
        fixtures.container]);
    await ldh(['add', 'object-block', '--title', 'Fixture object', '--uri', fixtures.object,
        '--value', itemUri(1), fixtures.container]);
    await ldh(['add', 'object-block', '--title', 'Fixture chart block', '--uri', fixtures.chartBlock,
        '--value', fixtures.chart, fixtures.container]);
    await ldh(['add', 'object-block', '--title', 'Fixture view block', '--uri', fixtures.viewBlock,
        '--value', fixtures.view, fixtures.container]);

    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Fixture query',
        '--slug', `${slug}-query`]);
    await ldh(['add', 'object-block', '--title', 'Fixture query block', '--uri', fixtures.queryBlock,
        '--value', fixtures.query, fixtures.queryDocument]);

    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Fixture series',
        '--slug', `${slug}-series`]);
    const seriesQueryFile = join(mkdtempSync(join(tmpdir(), 'ui-tests-')), 'measures.rq');
    writeFileSync(seriesQueryFile, seriesQuery);
    await ldh(['add', 'select', '--title', 'Fixture item measures',
        '--uri', fixtures.seriesQuery, '--query-file', seriesQueryFile, fixtures.seriesDocument]);
    // A bar chart, not a Table: a Table shows the whole projection in its own order whatever the
    // series are, so only a chart that plots its series can show what order they are taken in.
    await ldh(['add', 'result-set-chart', '--title', 'Fixture measures chart',
        '--uri', fixtures.seriesChart, '--query', fixtures.seriesQuery,
        '--chart-type', 'https://w3id.org/atomgraph/client#BarChart',
        '--category-var-name', 'kind',
        ...seriesProjection.toReversed().flatMap(name => ['--series-var-name', name]),
        fixtures.seriesDocument]);
    await ldh(['add', 'object-block', '--title', 'Fixture measures block', '--uri', fixtures.seriesBlock,
        '--value', fixtures.seriesChart, fixtures.seriesDocument]);

    // The service, the two queries that name it, and a block for each thing that runs one: the
    // query itself, a view over the first query and a chart over the second. A Table, because its
    // cells are text a spec can read, where a bar chart draws the same values as SVG geometry.
    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Fixture service',
        '--slug', `${slug}-service`]);
    await ldh(['add', 'generic-service', '--title', 'Fixture SPARQL service',
        '--uri', fixtures.service, '--endpoint', serviceEndpoint, fixtures.serviceDocument]);
    const serviceQueryFile = join(mkdtempSync(join(tmpdir(), 'ui-tests-')), 'things.rq');
    writeFileSync(serviceQueryFile, serviceQuery);
    await ldh(['add', 'select', '--title', 'Fixture remote things',
        '--uri', fixtures.serviceQuery, '--query-file', serviceQueryFile,
        '--service', fixtures.service, fixtures.serviceDocument]);
    const serviceChartQueryFile = join(mkdtempSync(join(tmpdir(), 'ui-tests-')), 'remote-kinds.rq');
    writeFileSync(serviceChartQueryFile, serviceChartQuery);
    await ldh(['add', 'select', '--title', 'Fixture remote kinds',
        '--uri', fixtures.serviceChartQuery, '--query-file', serviceChartQueryFile,
        '--service', fixtures.service, fixtures.serviceDocument]);
    await ldh(['add', 'view', '--title', 'Fixture remote things view',
        '--uri', fixtures.serviceView, '--query', fixtures.serviceQuery, fixtures.serviceDocument]);
    await ldh(['add', 'result-set-chart', '--title', 'Fixture remote kinds chart',
        '--uri', fixtures.serviceChart, '--query', fixtures.serviceChartQuery,
        '--chart-type', 'https://w3id.org/atomgraph/client#Table',
        '--category-var-name', 'kind', '--series-var-name', 'things', fixtures.serviceDocument]);
    await ldh(['add', 'object-block', '--title', 'Fixture remote query block', '--uri', fixtures.serviceQueryBlock,
        '--value', fixtures.serviceQuery, fixtures.serviceDocument]);
    await ldh(['add', 'object-block', '--title', 'Fixture remote view block', '--uri', fixtures.serviceViewBlock,
        '--value', fixtures.serviceView, fixtures.serviceDocument]);
    await ldh(['add', 'object-block', '--title', 'Fixture remote chart block', '--uri', fixtures.serviceChartBlock,
        '--value', fixtures.serviceChart, fixtures.serviceDocument]);

    // The service that describes what its results name, a query naming it, and a view over the query
    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Fixture describing service',
        '--slug', `${slug}-describing`]);
    await ldh(['add', 'generic-service', '--title', 'Fixture describing SPARQL service', '--not-dereferenceable',
        '--uri', fixtures.describingService, '--endpoint', serviceEndpoint, fixtures.describingDocument]);
    await ldh(['add', 'select', '--title', 'Fixture described things',
        '--uri', fixtures.describingQuery, '--query-file', serviceQueryFile,
        '--service', fixtures.describingService, fixtures.describingDocument]);
    await ldh(['add', 'view', '--title', 'Fixture described things view',
        '--uri', fixtures.describingView, '--query', fixtures.describingQuery, fixtures.describingDocument]);
    await ldh(['add', 'object-block', '--title', 'Fixture described things view block', '--uri', fixtures.describingViewBlock,
        '--value', fixtures.describingView, fixtures.describingDocument]);

    // The dataspaces view: the context as a service, a SELECT of its end-user dataspaces, and a view over it
    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Fixture dataspaces',
        '--slug', `${slug}-context`]);
    await ldh(['add', 'generic-service', '--title', 'Fixture dataspace context',
        '--uri', fixtures.contextService, '--endpoint', `${endUserBase}context`, fixtures.contextDocument]);
    const contextQueryFile = join(mkdtempSync(join(tmpdir(), 'ui-tests-')), 'dataspaces.rq');
    writeFileSync(contextQueryFile, contextQuery);
    await ldh(['add', 'select', '--title', 'Fixture dataspaces',
        '--uri', fixtures.contextQuery, '--query-file', contextQueryFile,
        '--service', fixtures.contextService, fixtures.contextDocument]);
    await ldh(['add', 'view', '--title', 'Fixture dataspaces view',
        '--uri', fixtures.contextView, '--query', fixtures.contextQuery, fixtures.contextDocument]);
    await ldh(['add', 'object-block', '--title', 'Fixture dataspaces view block', '--uri', fixtures.contextViewBlock,
        '--value', fixtures.contextView, fixtures.contextDocument]);

    // The cross-origin pair: a document in the other dataspace, created by the same owner (the root
    // owner owns every dataspace of the stack, the entrypoint sees to that), and the host here that
    // embeds it. The remote grant is what makes the embedded rendering an anonymous reader's to
    // see; the platform's own secretary is a writer of every end-user dataspace already.
    await ldh(['create', 'item',
        '--container', remoteEndUserBase(),
        '--title', remoteDocumentTitle,
        '--slug', `${slug}-remote`]);
    await ldh(['admin', 'create', 'authorization',
        '--label', 'UI test public remote document', '--slug', remoteAuthSlug,
        '--agent-class', FOAF_AGENT,
        '--to', remoteDocument(),
        '--read',
        remoteAdminBase()]);
    await ldh(['create', 'item',
        '--container', endUserBase,
        '--title', 'Fixture remote host',
        '--slug', `${slug}-remote`]);
    await ldh(['add', 'object-block', '--title', 'Fixture remote block', '--uri', fixtures.remoteBlock,
        '--value', remoteDocument(), fixtures.remoteHost]);

    // Everything an anonymous reader needs to render fixtures.readable, measured rather than
    // guessed: the document itself, the ancestors the document tree walks on its way down, and
    // the SPARQL endpoint. Without the endpoint the page raises a Saxon-JS alert
    // ("Required cardinality of first argument of ac:document-uri()...") plus three 403s, so a
    // document-scoped grant alone does not produce a working anonymous page.
    await ldh(['admin', 'create', 'authorization',
        '--label', 'UI test public documents', '--slug', authSlugs.documents,
        '--agent-class', FOAF_AGENT,
        '--to', endUserBase,
        '--to', fixtures.container,
        '--to', fixtures.readable,
        '--to', fixtures.remoteHost,
        '--to', fixtures.seriesDocument,
        '--read',
        adminBase]);

    // Separate, because its scope is the one that cannot be narrowed. The endpoint enforces no
    // per-graph ACL: with this in place an anonymous SELECT reads EVERY graph in the dataspace,
    // including documents whose HTTP representation is 403 - fixtures.private among them. That
    // is the platform's behaviour, not this suite's (ldh admin make-public grants the same
    // thing), and it is why fixtures.private proves only that no blanket DOCUMENT grant is in
    // force. Append as well as read: the client sends some queries over POST.
    await ldh(['admin', 'create', 'authorization',
        '--label', 'UI test public SPARQL', '--slug', authSlugs.endpoint,
        '--agent-class', FOAF_AGENT,
        '--to', `${endUserBase}sparql`,
        '--read', '--append',
        adminBase]);

    return fixtures;
}

const FOAF_AGENT = 'http://xmlns.com/foaf/0.1/Agent';

// Items are documents of their own, so the container does not take them with it.
export async function teardown() {
    await inBatches(itemNumbers(), 6, n =>
        ldh(['delete', itemUri(n)], { allowFailure: true }));
    for (const authorization of publicAuthorizations) {
        await ldh(['delete', authorization], { allowFailure: true });
    }
    await ldh(['delete', fixtures.private], { allowFailure: true });
    await ldh(['delete', fixtures.queryDocument], { allowFailure: true });
    await ldh(['delete', fixtures.seriesDocument], { allowFailure: true });
    await ldh(['delete', fixtures.serviceDocument], { allowFailure: true });
    await ldh(['delete', fixtures.describingDocument], { allowFailure: true });
    await ldh(['delete', fixtures.remoteHost], { allowFailure: true });
    // Only once the preflight has resolved the remote dataspace: a teardown that runs before it
    // (UI_TESTS_SKIP_SEED, or a run that failed earlier in the preflight) has nothing to remove there.
    if (process.env.REMOTE_END_USER_BASE_URL) {
        await ldh(['delete', remoteAuthorization()], { allowFailure: true });
        await ldh(['delete', remoteDocument()], { allowFailure: true });
    }
    await ldh(['delete', fixtures.container], { allowFailure: true });
}
