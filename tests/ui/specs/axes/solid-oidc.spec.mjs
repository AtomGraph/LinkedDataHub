// A page signs in with Solid-OIDC and sends its agent's token to other origins (js/oidc.js, js/fetch.js).
//
// An authenticated page signs in silently with this deployment's provider, in a hidden frame, and reads another
// dataspace with the token, not the browser's credentials. A page the server rendered for nobody, on a dataspace whose
// origin the browser has no credentials for, learns from the provider that the browser is logged in there, signs in
// silently, and shows what the token's agent may read, with its account menu: the agent moves to that dataspace without
// logging in again. The certificate stands in for the provider's login: a browser given it for the provider's origin
// only is logged in there and nowhere else, as one logged in with Google there would be.
import { test, expect } from '../../lib/console.mjs';
import { goto } from '../../lib/settle.mjs';
import { adminBase, endUserBase, ownerKeystore, ownerPassword } from '../../lib/stack.mjs';

const activePane = page => page.locator('#tab-content > div.ldh-pane.is-active');
const tokenSession = page => page.evaluate(() => JSON.parse(localStorage.getItem('ldh.oidc.session')));

test('an authenticated page reads another dataspace with its token', { tag: '@owner' }, async ({ page }) => {
    const sent = [];
    page.on('request', request => {
        if (request.url().startsWith(adminBase) && request.resourceType() !== 'document')
            sent.push({ url: request.url(), authorization: request.headers()['authorization'] || '' });
    });

    await goto(page, '/?uri=' + encodeURIComponent(adminBase));

    await expect(activePane(page)).toHaveAttribute('data-status', '200', { timeout: 30_000 });
    const session = await tokenSession(page);
    expect(session, 'the page holds no token session').not.toBeNull();
    expect(session.issuer).toBe(endUserBase);
    const tokened = sent.filter(request => request.authorization.startsWith('DPoP '));
    expect(tokened.length, `no request to the admin origin carried the token: ${JSON.stringify(sent)}`).toBeGreaterThan(0);
});

test('a dataspace the browser has no login for signs the agent in from the provider', { tag: '@owner' }, async ({ browser }) => {
    // the provider's origin only: the admin origin sees no certificate, so it renders the page for nobody
    const context = await browser.newContext({
        ignoreHTTPSErrors: true,
        clientCertificates: [ { origin: new URL(endUserBase).origin, pfxPath: ownerKeystore, passphrase: ownerPassword() } ]
    });
    try {
        const page = await context.newPage();
        const pageErrors = [];
        page.on('pageerror', error => pageErrors.push(error.message));

        // the admin root, which nobody but the owner may read
        await page.goto(adminBase);

        await expect(page.locator('#tab-content > div.ldh-pane.is-active')).toHaveAttribute('data-status', '200', { timeout: 30_000 });
        await expect(page.locator('div.ldh-header-actions .ldh-avatar')).toBeVisible();
        await expect(page.locator('div.ldh-header-actions .ldh-sign-up')).toHaveCount(0);
        const session = await tokenSession(page);
        expect(session && session.issuer).toBe(endUserBase);
        // the client may record the mode in the query; the document is the one asked for, on its origin
        const url = new URL(page.url());
        expect(url.origin + url.pathname, 'the page was left to sign in').toBe(adminBase);
        expect(pageErrors).toEqual([]);
    } finally {
        await context.close();
    }
});

test('a page without any login stays anonymous, and does not leave', async ({ browser }) => {
    // no certificate for any origin, whatever the project's: newContext takes the project's options otherwise
    const context = await browser.newContext({ ignoreHTTPSErrors: true, clientCertificates: [] });
    try {
        const page = await context.newPage();
        await page.goto(endUserBase);
        await expect(page.locator('#tab-content > div.ldh-pane.is-active')).toBeVisible({ timeout: 30_000 });
        expect(await tokenSession(page)).toBeNull();
        expect(new URL(page.url()).origin + new URL(page.url()).pathname).toBe(endUserBase);
        await expect(page.locator('iframe[aria-hidden="true"]')).toHaveCount(0);
    } finally {
        await context.close();
    }
});
