// The views of an ontology show on the pages of the classes they apply to (ldh:appliesTo), in the order of their
// titles, and a view's Create writes what its query says.
//
// The page finds its views with one query against the dataspace's ontology (client/block.xsl,
// ldh:ontology-view-query), and loads the documents that define them side by side. The order is of the titles, not of
// the arrivals: the views here are defined in two documents, the package's own and the application's copy of it, and
// each is held back in turn.
//
// What Create writes is nowhere declared (client/query-transforms.xsl, ldh:view-create). A query that has the listed
// resource name the page's makes the link part of the new instance; one that has the page's resource name the listed
// makes it a change to the page's document; and one that gets from one to the other over a third has no single link to
// write, so its view only lists.
//
// The views are this spec's own fixture, written into the application's copy of the taxonomy package's ontology before
// the tests and removed after them, as the chart spec beside this one plants its chart there. They show when empty, so
// what they find does not decide whether they appear.
import { test, expect } from '../../../../lib/console.mjs';
import { goto, settled } from '../../../../lib/settle.mjs';
import { ldh } from '../../../../lib/fixtures.mjs';
import { adminBase } from '../../../../lib/stack.mjs';
import { concept, conceptPage, packageOntology, packageOntologyDocument, scheme } from '../../../../lib/taxonomy.mjs';
import { BROADER_VIEW, NARROWER_VIEW, SCHEME_VIEW, createButton, rows, viewBlock } from '../../../../lib/view.mjs';
import { constructorModal } from '../../../../lib/modal.mjs';

const SKOS = 'http://www.w3.org/2004/02/skos/core#';
const LDH = 'https://w3id.org/atomgraph/linkeddatahub#';
const AC = 'https://w3id.org/atomgraph/client#';
const SP = 'http://spinrdf.org/sp#';
const SPIN = 'http://spinrdf.org/spin#';
const DCT = 'http://purl.org/dc/terms/';

const fixture = name => `${packageOntologyDocument}#${name}Fixture`;
const query = view => view.replace(/Fixture$/, 'QueryFixture');

const SEVERAL = fixture('SchemesOrCollections');
const FORWARD = fixture('AssignedSchemes');
const INVERSE = fixture('KnownChildren');
const INDIRECT = fixture('Siblings');

const views = [
    { uri: SEVERAL, titles: '"Schemes or collections"', classes: 'skos:ConceptScheme , skos:Collection',
        text: `SELECT DISTINCT ?concept WHERE { GRAPH ?graph { ?concept <${SKOS}topConceptOf> $about } }` },
    { uri: FORWARD, titles: '"Assigned schemes"', classes: 'skos:Concept',
        text: `SELECT DISTINCT ?scheme WHERE { GRAPH ?graph { $about <${SKOS}inScheme> ?scheme } GRAPH ?schemeGraph { ?scheme a <${SKOS}ConceptScheme> } }` },
    { uri: INVERSE, titles: '"Known children"', classes: 'skos:Concept',
        text: `SELECT DISTINCT ?child WHERE { GRAPH ?graph { ?child a <${SKOS}Concept> ; <${SKOS}broader> $about } }` },
    // first in Danish, last in English, which is what the browser asks for
    { uri: INDIRECT, titles: '"Alle i samme skema"@da , "Siblings"@en', classes: 'skos:Concept',
        text: `SELECT DISTINCT ?sibling WHERE { GRAPH ?graph { $about <${SKOS}inScheme> ?scheme } GRAPH ?siblingGraph { ?sibling a <${SKOS}Concept> ; <${SKOS}inScheme> ?scheme } }` },
];

const clearOntologies = () => ldh(['admin', 'clear', 'ontology', adminBase], { allowFailure: true });

const attach = () => ldh(['patch', packageOntologyDocument], { stdin: [
    `PREFIX skos: <${SKOS}>`, `PREFIX ldh: <${LDH}>`, `PREFIX ac: <${AC}>`, `PREFIX sp: <${SP}>`, `PREFIX spin: <${SPIN}>`, `PREFIX dct: <${DCT}>`,
    `INSERT {`,
    ...views.flatMap(({ uri, titles, classes, text }) => [
        `  <${uri}> a ldh:View ; dct:title ${titles} ; spin:query <${query(uri)}> ; ac:mode ac:TableMode ; ldh:appliesTo ${classes} ; ldh:showWhenEmpty true .`,
        `  <${query(uri)}> a sp:Select ; dct:title "Select for a fixture view" ; sp:text "${text}" .`,
    ]),
    `} WHERE {}`,
].join('\n') });

const detach = () => ldh(['patch', packageOntologyDocument], { allowFailure: true, stdin: [
    `DELETE { ?fixture ?p ?o }`,
    `WHERE { VALUES ?fixture { ${views.flatMap(({ uri }) => [uri, query(uri)]).map(uri => `<${uri}>`).join(' ')} } ?fixture ?p ?o }`,
].join('\n') });

// the views on the page's resource, as they stand
const order = page => page.locator('div.block.ldh-block[data-view]').evaluateAll(blocks => blocks.map(block => block.dataset.view));

test.describe('a view attached to a class', { tag: '@owner' }, () => {
    // The declarations are the fixture's, and which views a type gets does not depend on who is reading; Create needs
    // write access, which is the owner's.
    const owner = testInfo => testInfo.project.name === 'owner';
    test.beforeEach(async ({}, testInfo) => {
        test.skip(!owner(testInfo), 'which views a type gets is the same for either agent, and Create is for the owner');
    });
    test.beforeAll(async ({}, testInfo) => {
        if (!owner(testInfo)) return;
        await attach();
        await clearOntologies();
    });
    test.afterAll(async ({}, testInfo) => {
        if (!owner(testInfo)) return;
        await detach();
        await clearOntologies();
    });

    test('shows on the pages of the classes it applies to, and on no other', async ({ page }) => {
        await goto(page, conceptPage(scheme));
        await settled(page);

        await expect(viewBlock(page, SEVERAL)).toHaveCount(1);
        await expect(viewBlock(page, FORWARD)).toHaveCount(0);

        await goto(page, conceptPage('coffee'));
        await settled(page);

        await expect(viewBlock(page, FORWARD)).toHaveCount(1);
        await expect(viewBlock(page, SEVERAL)).toHaveCount(0);
    });

    for (const [name, late] of [['the package', packageOntology.replace(/#$/, '')], ['the application', packageOntologyDocument]]) {
        test(`stands in the order of the titles when the document of ${name} loads last`, async ({ page }) => {
            let held = 0;
            await page.route(url => decodeURIComponent(decodeURIComponent(url.href)).includes(late), async route => {
                held++;
                await new Promise(resolve => setTimeout(resolve, 3000));
                await route.continue().catch(() => {});
            });

            await goto(page, conceptPage('coffee'));

            await expect.poll(() => order(page), { timeout: 60_000 }).toEqual([FORWARD, BROADER_VIEW, INVERSE, NARROWER_VIEW, SCHEME_VIEW, INDIRECT]);
            expect(held, `${late} was not requested, so nothing was held back`).toBeGreaterThan(0);
        });
    }

    test('creates what its query says, and nothing where that is no single link', async ({ page }) => {
        // a leaf: nothing names juice as its broader concept
        await goto(page, conceptPage('juice'));
        const modal = constructorModal(page);
        const dismiss = async () => {
            await modal.locator('span.ac-modal-x button').first().click();
            await expect(modal).toHaveCount(0);
        };

        // the page's resource is the subject: the link is written into its document
        await expect(createButton(viewBlock(page, FORWARD))).toBeVisible({ timeout: 60_000 });
        await createButton(viewBlock(page, FORWARD)).click();
        await expect(modal).toHaveAttribute('typeof', `${SKOS}ConceptScheme`);
        await expect(modal).toHaveAttribute('data-property', `${SKOS}inScheme`);
        await expect(modal).toHaveAttribute('data-about', concept('juice'));
        await expect(modal).not.toHaveAttribute('data-inverse');
        await dismiss();

        // the page's resource is the object: the link is the new instance's. The query gives the class, so it takes no rows
        await expect(createButton(viewBlock(page, INVERSE))).toBeVisible({ timeout: 60_000 });
        await expect(rows(viewBlock(page, INVERSE))).toHaveCount(0);
        await createButton(viewBlock(page, INVERSE)).click();
        await expect(modal).toHaveAttribute('typeof', `${SKOS}Concept`);
        await expect(modal).toHaveAttribute('data-property', `${SKOS}broader`);
        await expect(modal).toHaveAttribute('data-about', concept('juice'));
        await expect(modal).toHaveAttribute('data-inverse', 'true');
        await dismiss();

        // reached over the scheme: it has rows, all of one class, and no Create
        await expect(rows(viewBlock(page, INDIRECT)).first()).toBeVisible();
        await settled(page);
        await page.waitForLoadState('networkidle');
        await expect(viewBlock(page, INDIRECT)).not.toHaveAttribute('data-property');
        await expect(createButton(viewBlock(page, INDIRECT))).toHaveCount(0);
    });

    // The lookup was a GET with the query in its address, and for a document of another dataspace it goes through
    // the proxy, its address encoded once more inside the proxy's. That came to over 6,000 characters, which with a
    // browser's own headers is more than the 8 KB a server accepts for a request's line and headers by default: the
    // lookup was refused with 400 and every resource of the page got an error where its views go. The query is in
    // the body of a POST, where its length is no one's limit.
    test('the lookup of a page\'s views carries its query in the body', async ({ page }) => {
        const lookups = [];
        page.on('request', request => {
            const inAddress = decodeURIComponent(decodeURIComponent(request.url())).includes('ldh:appliesTo');
            const inBody = (request.postData() ?? '').includes('ldh:appliesTo');
            if (inAddress || inBody) lookups.push({ method: request.method(), url: request.url(), inAddress });
        });

        await goto(page, conceptPage('coffee'));
        await settled(page);

        expect(lookups.length, 'the page never looked its views up').toBeGreaterThan(0);
        for (const { method, url, inAddress } of lookups) {
            expect(method).toBe('POST');
            expect(inAddress, `the query is in the address: ${url.length} characters`).toBe(false);
        }
    });
});
