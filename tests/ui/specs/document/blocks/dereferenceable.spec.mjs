// Links to the resources of a service that describes what it names.
//
// A page links a resource to its document: the Linked Data default, right for the dataspace's own
// endpoint, another dataspace's and any remote Linked Data. A service that says ldh:dereferenceable false
// answers for resources that have no documents - a SPARQL endpoint over a database, say - so a link to
// one of them is a DESCRIBE of it on that service's endpoint, carrying the service along as the `service`
// display parameter. The page that opens reads the service's description again and links what it shows
// the same way, so a reader can follow one resource to the next.
//
// The fixture (lib/fixtures.mjs, `describingDocument`) describes the endpoint lib/service.mjs answers in
// the browser twice: once plainly (`service`, whose view is the control) and once as a service that
// describes what it names (`describingService`), with a view over a query naming it.
import { test, expect } from '../../../lib/console.mjs';
import { goto } from '../../../lib/settle.mjs';
import { fixtures, serviceEndpoint } from '../../../lib/fixtures.mjs';
import { mockService, things } from '../../../lib/service.mjs';
import { listRows, listTitles } from '../../../lib/view.mjs';

const block = (page, about) => page.locator(`div.block.ldh-block[about="${about}"]`);
const activeBody = page => page.locator('#tab-content div.ldh-pane.is-active div.document-body');

// What a link asks for: the address it proxies, the query in that address, and the service it carries.
function target(href, base) {
    const url = new URL(href, base);
    const proxied = url.searchParams.get('uri');
    return {
        proxied,
        endpoint: proxied?.split('?')[0],
        query: proxied ? new URL(proxied).searchParams.get('query') : null,
        service: url.searchParams.get('service'),
    };
}

const one = things.find(t => t.related);
const two = things.find(t => t.uri === one.related);

test.describe('a service whose resources have no documents', { tag: '@owner' }, () => {
    test('a view over a plain service links each row to its document', async ({ page, allowNoise }) => {
        // The plain service's page carries a query block too (as in service.spec.mjs), and its editor brings the noise.
        allowNoise.push({
            pattern: /prefix\.cc/,
            reason: 'YASQE 2 fetches http://prefix.cc for prefix completion, which the browser blocks as '
                + 'mixed content - a platform defect in the editor initialisation, not this spec\'s doing',
        });
        await mockService(page);
        await goto(page, fixtures.serviceDocument);

        const view = block(page, fixtures.serviceView);
        await expect(listTitles(view)).toHaveText(things.map(t => t.title).toSorted(), { timeout: 30_000 });
        for (const row of await listRows(view).all()) {
            const link = target(await row.getAttribute('href'), page.url());
            expect(things.map(t => t.uri)).toContain(link.proxied);
            expect(link.service).toBeNull();
        }
    });

    test('a view over it links each row to a DESCRIBE on the service', async ({ page }) => {
        await mockService(page);
        await goto(page, fixtures.describingDocument);

        const view = block(page, fixtures.describingView);
        await expect(listTitles(view)).toHaveText(things.map(t => t.title).toSorted(), { timeout: 30_000 });
        const described = [];
        for (const row of await listRows(view).all()) {
            const link = target(await row.getAttribute('href'), page.url());
            expect(link.endpoint).toBe(serviceEndpoint);
            expect(link.service).toBe(fixtures.describingService);
            described.push(link.query);
        }
        expect(described.toSorted()).toEqual(things.map(t => `DESCRIBE <${t.uri}>`).toSorted());
        await test.info().attach('the view over the service', { body: await page.screenshot(), contentType: 'image/png' });
    });

    test('a row opens the resource as the service describes it, and its links follow the service', async ({ page }) => {
        const remote = await mockService(page);
        await goto(page, fixtures.describingDocument);

        const view = block(page, fixtures.describingView);
        await listRows(view).filter({ hasText: one.title }).click();

        await expect(activeBody(page)).toContainText(one.title, { timeout: 30_000 });
        expect(remote).toContain(`DESCRIBE <${one.uri}>`);
        expect(new URL(page.url()).searchParams.get('service')).toBe(fixtures.describingService);
        // its tab is named by the resource the service describes, not by the DESCRIBE's address
        await expect(page.locator('#tab-bar-list li.is-active a.ldh-tab')).toHaveText(one.title);

        // the resource it names is linked the same way, so the reader can follow it
        const related = activeBody(page).locator(`a[title="${two.uri}"]`).first();
        const link = target(await related.getAttribute('href'), page.url());
        expect(link.endpoint).toBe(serviceEndpoint);
        expect(link.query).toBe(`DESCRIBE <${two.uri}>`);
        expect(link.service).toBe(fixtures.describingService);
        await test.info().attach('a row opened: the DESCRIBE page', { body: await page.screenshot(), contentType: 'image/png' });

        await related.click();
        await expect(activeBody(page)).toContainText(two.title, { timeout: 30_000 });
        expect(remote).toContain(`DESCRIBE <${two.uri}>`);
        await test.info().attach('its link followed: the next DESCRIBE page', { body: await page.screenshot(), contentType: 'image/png' });
    });

    test('the page opened from it links the same way when it is loaded afresh', async ({ page }) => {
        const remote = await mockService(page);
        await goto(page, fixtures.describingDocument);
        const view = block(page, fixtures.describingView);
        const href = await listRows(view).filter({ hasText: one.title }).getAttribute('href', { timeout: 30_000 });

        await goto(page, new URL(href, page.url()).href);

        await expect(activeBody(page)).toContainText(one.title, { timeout: 30_000 });
        expect(remote).toContain(`DESCRIBE <${one.uri}>`);
        const link = target(await activeBody(page).locator(`a[title="${two.uri}"]`).first().getAttribute('href'), page.url());
        expect(link.query).toBe(`DESCRIBE <${two.uri}>`);
        expect(link.service).toBe(fixtures.describingService);
    });
});
