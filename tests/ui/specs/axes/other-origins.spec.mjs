// A document on another origin is read from that origin, not through the server's Linked Data proxy.
//
// The stylesheets address it by ?uri= on the page's origin, and js/fetch.js sends the request to the document's own
// origin: another dataspace of this deployment with the browser's credentials, which CORSFilter allows it by name. So the
// page's own origin sees the ?uri= navigation, which serves the application shell, and never the RDF request
// (formal/client, LdhClient/Fetch.lean). The admin app's root is readable only with the owner's certificate, so reading
// it from the end-user page shows that the credentials went along: the owner gets it, and nobody else does.
import { test, expect } from '../../lib/console.mjs';
import { goto } from '../../lib/settle.mjs';
import { adminBase, endUserBase } from '../../lib/stack.mjs';
import { remoteDocument, remoteDocumentTitle } from '../../lib/fixtures.mjs';

const activePane = page => page.locator('#tab-content > div.ldh-pane.is-active');

// the RDF requests for a document: on the page's origin by ?uri=, or at the document itself
function requestsFor(page, uri) {
    const seen = { proxied: [], direct: [] };
    page.on('request', request => {
        if (request.resourceType() === 'document') return; // the navigation, which serves the shell
        const url = new URL(request.url());
        if (url.origin === new URL(endUserBase).origin && url.searchParams.get('uri') === uri) seen.proxied.push(request.url());
        if (request.url() === uri) seen.direct.push(`${request.method()} ${request.url()}`);
    });
    return seen;
}

test('another dataspace\'s document is read from its own origin', async ({ page, allowNoise }, testInfo) => {
    const remote = remoteDocument();
    // the pane's base moves to the remote dataspace, whose root, endpoint and VoID are not public there: refused to an
    // anonymous reader from its origin as they were through the proxy, which sent such a reader on anonymous too
    if (testInfo.project.name === 'anonymous') {
        const origin = new URL(remote).origin.replace(/[.]/g, '\\.');
        allowNoise.push(
            { pattern: new RegExp(`^HTTP 403: ${origin}/`), reason: 'the remote dataspace refuses an anonymous reader its own resources' },
            { pattern: /^console\.error: Failed to load resource: .* 403 /, reason: 'the browser\'s own line for the same refusal' });
    }
    const seen = requestsFor(page, remote);

    await goto(page, '/?uri=' + encodeURIComponent(remote));

    await expect(activePane(page).locator('div.document-body')).toHaveAttribute('about', remote, { timeout: 30_000 });
    await expect(activePane(page)).toContainText(remoteDocumentTitle);
    expect(seen.direct.length, 'the document was not requested from its origin').toBeGreaterThan(0);
    expect(seen.proxied, 'the document was requested through the proxy').toEqual([]);
});

test('the admin app\'s root is read with the owner\'s certificate, from its own origin', { tag: '@owner' }, async ({ page }) => {
    const seen = requestsFor(page, adminBase);

    await goto(page, '/?uri=' + encodeURIComponent(adminBase));

    await expect(activePane(page)).toHaveAttribute('data-status', '200', { timeout: 30_000 });
    await expect(activePane(page).locator('div.document-body')).toHaveAttribute('about', adminBase);
    expect(seen.direct.length).toBeGreaterThan(0);
    expect(seen.proxied).toEqual([]);
});

test('the admin app\'s root is refused to an anonymous reader', async ({ page, allowNoise }, testInfo) => {
    test.skip(testInfo.project.name !== 'anonymous', 'the owner may read it');
    allowNoise.push(
        { pattern: /^console\.error: Failed to load resource: .* 403 /, reason: 'the admin app refuses an anonymous read on purpose' },
        { pattern: /^HTTP 403: /, reason: 'the same refusal, as the client reports it' });

    await goto(page, '/?uri=' + encodeURIComponent(adminBase));

    await expect(activePane(page)).toHaveAttribute('data-status', '403', { timeout: 30_000 });
});
