// The request access dialog, and the owner's Allow that answers it. An agent refused a container asks
// for it there, and the dialog is the only place the agent can say what they want: the container's own
// document, or the container and every document below it. acl:accessTo grants a container's own
// document and nothing below it; what is below is reached by acl:default alone. A request that could
// only say acl:accessTo left the agent able to open the container and none of its documents, however
// many times it was allowed.
//
// Two agents, so two browser contexts: the owner the project runs as, who allows, and an agent signed
// up for this spec, who is in none of the dataspace's groups and is refused everything the suite seeds.
import { request as apiRequest } from '@playwright/test';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test, expect } from '../../../lib/console.mjs';
import { goto, hydrated } from '../../../lib/settle.mjs';
import { ldh } from '../../../lib/fixtures.mjs';
import { adminBase, endUserBase } from '../../../lib/stack.mjs';

const ACL = 'http://www.w3.org/ns/auth/acl#';

// Documents of their own: the spec grants access to them, which no shared fixture may be given.
const container = `${endUserBase}ui-fixtures-request-access/`;
const child = `${container}child/`;
const childTitle = 'Request access fixture child';

const agentPassword = 'changeit';
const agentSlug = randomUUID();
const agentDocument = `${adminBase}acl/agents/${agentSlug}/`;

const requestDialog = page => page.locator('div.modal#request-access');

// What the spec makes besides the two documents, removed afterwards: the request and the authorization
// the owner allows it as.
const made = [];

// Signs an agent up the way the sign-up form does (tests/http/signup.sh), and keeps the keystore the
// server hands back, which is the agent's certificate.
async function signUp() {
    const form = [
        ['rdf', ''],
        ['sb', 'agent'],
        ['pu', 'http://www.w3.org/1999/02/22-rdf-syntax-ns#type'], ['ou', 'http://xmlns.com/foaf/0.1/Person'],
        ['pu', 'http://xmlns.com/foaf/0.1/primaryTopic'], ['ob', 'agent'],
        ['pu', 'http://xmlns.com/foaf/0.1/based_near'], ['ou', 'http://www.wikidata.org/entity/Q35'],
        ['pu', 'http://xmlns.com/foaf/0.1/mbox'], ['ol', `${agentSlug}@example.com`],
        ['pu', 'http://xmlns.com/foaf/0.1/familyName'], ['ol', 'Agent'], ['lt', 'http://www.w3.org/2001/XMLSchema#string'],
        ['pu', 'http://xmlns.com/foaf/0.1/givenName'], ['ol', 'Fixture'], ['lt', 'http://www.w3.org/2001/XMLSchema#string'],
        ['pu', 'http://www.w3.org/ns/auth/cert#key'], ['ob', 'key'],
        ['sb', 'key'],
        ['pu', 'https://w3id.org/atomgraph/linkeddatahub/admin/acl#password'], ['ol', agentPassword],
        ['pu', 'https://w3id.org/atomgraph/linkeddatahub/admin/acl#password'], ['ol', agentPassword],
        ['sb', 'agent'],
        ['sb', 'doc'],
        ['pu', 'http://www.w3.org/1999/02/22-rdf-syntax-ns#type'], ['ou', 'https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item'],
        ['pu', 'http://rdfs.org/sioc/ns#has_container'], ['ou', `${adminBase}acl/agents/`],
        ['pu', 'http://purl.org/dc/terms/title'], ['ol', 'Request access fixture agent'], ['lt', 'http://www.w3.org/2001/XMLSchema#string'],
        ['pu', 'https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#slug'], ['ol', agentSlug],
        ['pu', 'http://xmlns.com/foaf/0.1/primaryTopic'], ['ob', 'agent'],
    ];
    const api = await apiRequest.newContext({ ignoreHTTPSErrors: true });
    try {
        const response = await api.post(`${adminBase}sign%20up?download=true`, {
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            data: new URLSearchParams(form).toString(),
        });
        expect(response.ok(), `sign-up answered ${response.status()}`).toBe(true);
        const keystore = join(mkdtempSync(join(tmpdir(), 'ui-request-access-')), 'keystore.p12');
        writeFileSync(keystore, await response.body());
        return keystore;
    } finally {
        await api.dispose();
    }
}

// The agent's own browser, holding its certificate for both origins, as the owner's does.
async function agentContext(browser, keystore) {
    const cert = { pfxPath: keystore, passphrase: agentPassword };
    const context = await browser.newContext({
        ignoreHTTPSErrors: true,
        viewport: { width: 1440, height: 1000 },
        clientCertificates: [
            { origin: new URL(endUserBase).origin, ...cert },
            { origin: new URL(adminBase).origin, ...cert },
        ],
    });
    // the welcome dialog would cover the page, as lib/console.mjs explains
    await context.addCookies([endUserBase, adminBase].map(url => ({ name: 'LinkedDataHub.first-time-message', value: 'true', url })));
    return context;
}

const withoutQuery = url => { const u = new URL(url); u.search = ''; return u.toString(); };

test.beforeEach(({}, testInfo) => {
    test.skip(testInfo.project.name !== 'owner', 'allowing a request takes the owner');
});

test.beforeAll(async () => {
    await ldh(['delete', child], { allowFailure: true });
    await ldh(['delete', container], { allowFailure: true });
    await ldh(['create', 'container', '--parent', endUserBase, '--title', 'Request access fixture', '--slug', 'ui-fixtures-request-access']);
    await ldh(['create', 'item', '--container', container, '--title', childTitle, '--slug', 'child']);
});

test.afterAll(async () => {
    for (const doc of made) await ldh(['delete', doc], { allowFailure: true });
    await ldh(['delete', child], { allowFailure: true });
    await ldh(['delete', container], { allowFailure: true });
    await ldh(['delete', agentDocument], { allowFailure: true });
});

test('an agent refused a container asks for every document below it, and once allowed reads them', { tag: '@owner' }, async ({ page, browser }) => {
    const keystore = await signUp();
    const context = await agentContext(browser, keystore);
    const errors = [];
    try {
        const agentPage = await context.newPage();
        agentPage.on('pageerror', error => errors.push(`pageerror: ${error.message}`));
        agentPage.on('dialog', async dialog => { errors.push(`dialog: ${dialog.message()}`); await dialog.dismiss(); });

        // Refused the container, and the document below it.
        expect((await goto(agentPage, child)).status()).toBe(403);
        expect((await goto(agentPage, container)).status()).toBe(403);
        await hydrated(agentPage);

        await agentPage.locator('.ac-alert button.btn-access-form').click();
        const dialog = requestDialog(agentPage);
        await expect(dialog).toBeVisible({ timeout: 30_000 });

        // The container's own row, and the row that asks for what is below it as well.
        const rows = dialog.locator('tbody tr').filter({ has: agentPage.locator(`a[href="${container}"]`) });
        await expect(rows).toHaveCount(2);
        const belowRow = rows.filter({ hasText: 'and every document below it' });
        await expect(belowRow).toHaveCount(1);
        await belowRow.locator(`input[type="checkbox"][value="${ACL}Read"]`).check();

        // Sending asks nothing of the access endpoint: the send button is not the button that opens the dialog,
        // whose handler would fetch the access again and draw the dialog anew.
        const accessReads = [];
        agentPage.on('request', request => { if (new URL(request.url()).pathname.endsWith('/access')) accessReads.push(request.url()); });
        const [sent] = await Promise.all([
            agentPage.waitForResponse(response => response.request().method() === 'POST' && new URL(response.url()).pathname.endsWith('/access/request')),
            dialog.locator('button[type="submit"]').click(),
        ]);
        expect(sent.status()).toBe(201);
        const location = sent.headers()['location'];
        expect(location).toBeTruthy();
        made.push(location);
        await expect(requestDialog(agentPage)).toHaveCount(0, { timeout: 15_000 });
        await agentPage.waitForTimeout(1_000);
        await expect(requestDialog(agentPage)).toHaveCount(0);
        expect(accessReads).toEqual([]);

        // The owner opens the request and finds the documents below the container asked for, ticked.
        await goto(page, location);
        const allow = page.locator('form').filter({ has: page.locator(`input[name="pu"][value="${ACL}default"]`) });
        await expect(allow).toHaveCount(1, { timeout: 30_000 });
        const below = allow.locator(`input[type="checkbox"][name="ou"][value="${container}"]`);
        await expect(below).toBeChecked();
        await expect(allow).toContainText('Including every document below');

        const [allowed] = await Promise.all([
            page.waitForResponse(response => ['POST', 'PUT'].includes(response.request().method())
                && new URL(response.url()).pathname.includes('/acl/authorizations/')),
            allow.locator('button[type="submit"]').click(),
        ]);
        expect(allowed.status()).toBeLessThan(400);
        const authorization = withoutQuery(allowed.url());
        made.push(authorization);

        // The authorization grants the container and, with acl:default, what it holds.
        const { stdout: triples } = await ldh(['get', '--accept', 'application/n-triples', authorization]);
        expect(triples).toContain(`<${ACL}default> <${container}>`);
        expect(triples).toContain(`<${ACL}accessTo> <${container}>`);

        // Now the agent reads the container and the document below it.
        expect((await goto(agentPage, container)).status()).toBe(200);
        expect((await goto(agentPage, child)).status()).toBe(200);
        await expect(agentPage.locator('body')).toContainText(childTitle, { timeout: 30_000 });

        expect(errors).toEqual([]);
    } finally {
        await context.close();
    }
});
