// The drawer's class list: the type axis, cutting across containment.
//
// The document tree above it walks the hierarchy a document was filed into; this walks what
// documents ARE, which in a knowledge graph is the more useful question and the one a folder tree
// cannot answer. Its entries are not markup - they are loaded from the dataspace by query, so an
// entry appearing at all is a statement about what is in the graph, and each one opens the
// instances of that class in a dialog.
//
// The list is populated after the drawer is built, so every assertion is auto-retrying against
// the finished list rather than a count taken when the drawer opened.
import { test, expect } from '../../../lib/console.mjs';
import { goto, settled } from '../../../lib/settle.mjs';
import { itemUri } from '../../../lib/fixtures.mjs';
import { openDrawer } from '../../../lib/drawer.mjs';

const classes = page => page.locator('.ldh-sidebar ul.sb-classes');
const entries = page => classes(page).locator('.tree-link.btn-class');

test('lists the classes the dataspace actually holds', async ({ page }) => {
    await goto(page, itemUri(1));
    await settled(page);
    await openDrawer(page);

    // At least one, because the fixtures put typed documents in the dataspace - an empty list
    // here would mean the query, not the graph, came back empty.
    await expect(entries(page).first()).toBeVisible();
    await expect(entries(page).first().locator('.tree-label')).not.toBeEmpty();
});

test('opens the instances of a class in a dialog', async ({ page }) => {
    await goto(page, itemUri(1));
    await settled(page);
    await openDrawer(page);

    await expect(entries(page).first()).toBeVisible();
    await entries(page).first().click();

    // The results are a view rendered into a dialog, which is how the type axis stays a lookup
    // rather than a navigation - the document being read is still there underneath.
    await expect(page.locator('div.ac-backdrop.modal').first()).toBeVisible();
});

test('ranks the classes by the dataset\'s VoID description, without counting them', async ({ page }) => {
    // the list's query goes to the description the document's response linked (rel=void:inDataset), which the platform
    // keeps counted as documents are written - not to the endpoint, where ranking means reading every typed resource
    const described = [];
    const counted = [];
    page.on('request', request => {
        const url = new URL(request.url());
        if (url.pathname === '/.well-known/void') described.push(request.url());
        if (url.pathname === '/sparql' && /COUNT/i.test(url.searchParams.get('query') ?? '')) counted.push(request.url());
    });

    await goto(page, itemUri(1));
    await settled(page);
    await openDrawer(page);
    await expect(entries(page).first()).toBeVisible();

    expect(described.length).toBeGreaterThan(0);
    expect(counted).toEqual([]);

    // the counts shown are the description's ten largest, largest first
    const query = 'PREFIX void: <http://rdfs.org/ns/void#> SELECT ?count WHERE { ?d void:classPartition ?p . ?p void:class ?type ; void:entities ?count } ORDER BY DESC(?count) ?type LIMIT 10';
    const response = await page.context().request.get(new URL('/.well-known/void?query=' + encodeURIComponent(query), page.url()).toString(),
        { headers: { Accept: 'application/sparql-results+json' } });
    expect(response.ok()).toBe(true);
    const expected = (await response.json()).results.bindings.map(binding => Number(binding.count.value));

    const shown = (await entries(page).locator('.ac-tag').allTextContents()).map(Number);
    expect(shown).toEqual(expected);
});
