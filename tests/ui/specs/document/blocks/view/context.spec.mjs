// A view over the public dataspace context.
//
// /context answers SPARQL as /ns does, so a view whose query names it as its service (lib/fixtures.mjs,
// `contextDocument`) lists the deployment's dataspaces - read from the real endpoint, not a mock. The view wraps its
// query in a DESCRIBE and POSTs it, which the public authorization of /context allows (acl:Append) while every POST
// there only answers a query.
//
// The test asks the context directly for the end-user dataspaces' titles, then expects the view to list exactly those,
// with their count, and the view's POSTs to /context to have been answered.
import { test, expect } from '../../../../lib/console.mjs';
import { goto } from '../../../../lib/settle.mjs';
import { fixtures } from '../../../../lib/fixtures.mjs';
import { endUserBase } from '../../../../lib/stack.mjs';
import { listTitles, resultCount, counting } from '../../../../lib/view.mjs';

const block = (page, about) => page.locator(`div.block.ldh-block[about="${about}"]`);

const titlesQuery = `PREFIX lds: <https://w3id.org/atomgraph/linkeddatahub/dataspaces#>
PREFIX dct: <http://purl.org/dc/terms/>
SELECT ?title WHERE { ?dataspace a lds:EndUserDataspace ; dct:title ?title }`;

test.describe('a view over the dataspace context', { tag: '@owner' }, () => {
    test('lists the deployment\'s dataspaces, as /context describes them', async ({ page }) => {
        const answer = await page.request.get(`${endUserBase}context`, {
            params: { query: titlesQuery },
            headers: { Accept: 'application/sparql-results+json' },
        });
        expect(answer.ok(), 'the context answers a query').toBe(true);
        const titles = (await answer.json()).results.bindings.map(row => row.title.value).toSorted();
        expect(titles.length).toBeGreaterThan(0);

        const posted = [];
        page.on('response', response => {
            if (response.url().split('?')[0] === `${endUserBase}context` && response.request().method() === 'POST') posted.push(response.status());
        });
        await goto(page, fixtures.contextDocument);

        const view = block(page, fixtures.contextView);
        await expect(listTitles(view)).toHaveText(titles, { timeout: 30_000 });
        await expect(resultCount(view)).toHaveText(counting(titles.length));
        expect(posted.length, 'the view POSTs its query to /context').toBeGreaterThan(0);
        expect(posted.every(status => status === 200), `answered: ${posted}`).toBe(true);
    });
});
