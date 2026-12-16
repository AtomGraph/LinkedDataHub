// The object block: a block whose value is another resource, rendered in place.
//
// It is how a document composes: only `ldh:Object` and `ldh:XHTML` may be values in a document's
// content list, so anything else that is to appear as content - a chart, a view, another document's
// resource - gets there by being named by an object block. The fixture's chart is exactly that,
// and this is the mechanism that makes it visible at all.
//
// The subtlety worth pinning is whose block it is. The embedded rendering is wrapped in
// `.ldh-obj-value` precisely so that block-level tools address the HOST block rather than the
// resource it happens to be showing - one card, one header, one set of controls, however deep the
// thing inside it goes.
import { createHash, randomUUID } from 'node:crypto';
import { writeFile } from 'node:fs/promises';
import { test, expect } from '../../../lib/console.mjs';
import { goto, settled } from '../../../lib/settle.mjs';
import { fixtures, itemUri, ldh, remoteDocumentTitle } from '../../../lib/fixtures.mjs';
import { endUserBase } from '../../../lib/stack.mjs';
import { CONTENT_MODE, inMode } from '../../../lib/mode.mjs';

const objectValue = page => page.locator('.ldh-obj-value').first();

test('renders the resource its value names', async ({ page }) => {
    await goto(page, fixtures.container);
    await settled(page);

    await expect(objectValue(page)).toBeVisible();
    // Not empty: an object block that resolved nothing would leave the wrapper standing with
    // nothing in it, which is indistinguishable from a block with no value at all.
    await expect(objectValue(page)).not.toBeEmpty();
});

test('stays one block, however much is rendered inside it', async ({ page }) => {
    await goto(page, fixtures.container);
    await settled(page);

    // The host card owns the chrome. The embedded resource brings its own rendering, not its own
    // card - so the block holding an object value has exactly one header, like any other block.
    const host = page.locator('.block.ldh-block:has(.ldh-obj-value)').first();
    await expect(host).toBeVisible();
    await expect(host.locator('.ldh-block-head')).toHaveCount(1);
});

// The embedded card marks itself with a hairline down its left edge (an inset shadow), and that
// edge runs into the carrier's corners. The carrier is rounded and does not clip, so the card has to
// take the carrier's INNER curve itself - the block radius less the carrier's border - or the
// hairline's square end stands proud of the rounded corner. It used to ask for that curve with
// `border-radius: inherit`, which reads the DOM parent; the carrier is several levels up and the
// parent has no radius, so the card came out square in every skin. Each skin restates the rule, so
// each is driven: the stylesheet ships m3 (layout.xsl), the others are switched here.
// Where a slot bar sits above the card (the carrier's authoring chrome, so the owner's), the card
// meets the bar's bottom border rather than a corner, and its top stays square.
test.describe('the embedded card', () => {
    for (const skin of ['m3', 'glass', 'glasspro', 'aurora', null]) {
        test(`draws its hairline inside the carrier's corners ${skin ? `in the ${skin} skin` : 'with no skin'}`, async ({ page }) => {
            await goto(page, fixtures.container);
            await settled(page);
            await page.evaluate(retro => retro ? document.documentElement.setAttribute('data-retro', retro) : document.documentElement.removeAttribute('data-retro'), skin);

            const card = page.locator(`.block.ldh-block[about="${fixtures.object}"] .ldh-block.is-embedded`).first();
            await expect(card).toBeVisible();
            const corners = await card.evaluate(card => {
                const carrier = card.parentElement.closest('.ldh-block'), c = getComputedStyle(carrier), e = getComputedStyle(card);
                return {
                    inner: Math.max(0, parseFloat(c.borderBottomLeftRadius) - parseFloat(c.borderLeftWidth)),
                    slotBar: carrier.querySelector(':scope > .ldh-slot-bar') !== null,
                    top: parseFloat(e.borderTopLeftRadius),
                    bottom: parseFloat(e.borderBottomLeftRadius),
                };
            });

            // a square carrier would pass the comparisons below with a square card, and prove nothing
            expect(corners.inner).toBeGreaterThan(0);
            expect(corners.bottom).toBeCloseTo(corners.inner, 2);
            expect(corners.top).toBeCloseTo(corners.slotBar ? 0 : corners.inner, 2);
        });
    }
});

// A resource embedded from ANOTHER dataspace is fetched through the Linked Data proxy, and the
// edit affordance on its header is decided by the acl:mode the proxied response carries - the
// embedded document's own modes, read off the Link header (ldh:block-object-value-response). That
// is the right source: the reader's access to the embedded document is the remote dataspace's to
// decide, not the host page's. What it must never carry is somebody else's access. The proxy used
// to make its upstream request with the platform's own certificate whether or not the reader held
// one, so an anonymous reader was answered as the secretary - a writer of every dataspace - and
// drew a pencil on a block it could not, and must not, edit.
//
// Presence, not visibility, as in axes/anonymous-affordances: what authorization decides is whether
// the button is emitted at all.
test.describe('a resource embedded from another dataspace', () => {
    const embedded = page => page.locator(`.block.ldh-block[about="${fixtures.remoteBlock}"] .ldh-obj-value`);
    const pencil = page => embedded(page).locator('.ldh-block-head button.btn-edit');

    test('offers the owner, who may edit it there, the edit control', async ({ page }, testInfo) => {
        test.skip(testInfo.project.name !== 'owner', 'the claim is about holding the certificate');
        await goto(page, fixtures.remoteHost);

        await expect(embedded(page)).toContainText(remoteDocumentTitle);
        await expect(pencil(page)).toHaveCount(1);
    });

    test('offers an anonymous reader, who may only read it there, none', async ({ page }, testInfo) => {
        test.skip(testInfo.project.name !== 'anonymous', 'the claim is about holding no certificate');
        await goto(page, fixtures.remoteHost);

        // The embedded document did render for this reader - it is granted to everyone in its own
        // dataspace - so an absent button below is authorization's doing, not a block that failed.
        await expect(embedded(page)).toContainText(remoteDocumentTitle);
        await expect(pencil(page)).toHaveCount(0);
    });
});

// An object block whose layout mode is a canvas mode draws its object on that canvas: a chart, a map
// or a 3D graph of the resource it names, started by the same template every canvas is
// (ldh:InitCanvas). Asserted is the library's own surface inside the canvas.
test.describe('an object block in a canvas mode', { tag: '@owner' }, () => {
    const AC = 'https://w3id.org/atomgraph/client#';
    const scratch = {};

    test.beforeEach(async () => {
        scratch.container = (await ldh(['create', 'container', '--parent', endUserBase, '--title', 'Object canvas modes',
            '--slug', `object-canvas-${randomUUID().slice(0, 8)}`])).stdout;
    });

    test.afterEach(async () => {
        if (scratch.container) await ldh(['delete', scratch.container], { allowFailure: true });
    });

    for (const [mode, canvas, surface] of [['ChartMode', 'chart-canvas', 'svg, table'], ['MapMode', 'map-canvas', '.ol-viewport'], ['GraphMode', 'graph-3d-canvas', 'canvas']]) {
        test(`draws its object in ${mode}`, async ({ page }) => {
            const fragment = `${mode.toLowerCase()}-block`;
            await ldh(['add', 'object-block', '--title', `${mode} block`, '--uri', `#${fragment}`,
                '--value', itemUri(1), '--mode', AC + mode, scratch.container]);
            await goto(page, inMode(scratch.container, CONTENT_MODE));

            await expect(page.locator(`div.block[about="${scratch.container}#${fragment}"] .${canvas}`).locator(surface).first())
                .toBeVisible({ timeout: 30_000 });
        });
    }
});

// An object block whose value is not RDF - an image - is answered 406 to the block's RDF request,
// asks for the value's type with a HEAD instead, and embeds an image as an <img>
// (ldh:block-object-embed-response). Not as an <object>: that is a nested browsing context, which an
// image host's frame-ancestors refuses in Firefox. Asserted is the image decoded, not just referenced.
test.describe('an object block naming an image', { tag: '@owner' }, () => {
    const PNG = Buffer.from(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
        'base64');
    const scratch = {};

    test.beforeEach(async () => {
        scratch.container = (await ldh(['create', 'container', '--parent', endUserBase, '--title', 'Object image',
            '--slug', `object-image-${randomUUID().slice(0, 8)}`])).stdout;
    });

    test.afterEach(async () => {
        if (scratch.container) await ldh(['delete', scratch.container], { allowFailure: true });
    });

    // the image directly in the block's body, or, for one the page could not read, in a link to itself
    const embeds = async (page, image, selector = `.ldh-block-body > img[src="${image}"]`) => {
        await ldh(['add', 'object-block', '--title', 'Image block', '--uri', '#image-block', '--value', image, scratch.container]);
        await goto(page, inMode(scratch.container, CONTENT_MODE));

        const img = page.locator(`div.block[about="${scratch.container}#image-block"] ${selector}`);
        await expect(img).toBeVisible();
        // a broken image is an element too; a decoded one has a width
        await expect.poll(() => img.evaluate(img => img.complete ? img.naturalWidth : 0)).toBeGreaterThan(0);
    };

    test('embeds an uploaded image', async ({ page, allowNoise }, testInfo) => {
        allowNoise.push(
            // the block's RDF request for the upload: the 406 is how it learns to embed the URI instead
            { pattern: /^HTTP 406: .*\/uploads\//, reason: 'an upload has no RDF representation' },
            { pattern: /Failed to load resource: the server responded with a status of 406/, reason: 'the same 406, as the console reports it' });
        // unique bytes per run: uploads are content-addressed, and a file left by an earlier run would answer for this one
        const bytes = Buffer.concat([PNG, Buffer.from(randomUUID())]);
        const path = testInfo.outputPath('image.png');
        await writeFile(path, bytes);
        await ldh(['add', 'file', '--title', 'Image', '--file', path, '--content-type', 'image/png', scratch.container]);

        await embeds(page, `${endUserBase}uploads/${createHash('sha1').update(bytes).digest('hex')}`);
    });

    // An external image from an origin that does not let the page read it (it sends no CORS headers), so the block
    // cannot learn its media type: it embeds it as the browser embeds any image, which needs no CORS, in a link to
    // itself in case it is none. Through the Linked Data proxy, the block read it on the server's side.
    test('embeds an external image', async ({ page, allowNoise }) => {
        const image = 'https://www.w3.org/Icons/w3c_home.png';
        allowNoise.push(
            { pattern: /^console\.error: Access to fetch at 'https:\/\/www\.w3\.org\/Icons\/w3c_home\.png' .* blocked by CORS policy/, reason: 'the origin does not let the page read the image, only embed it' },
            { pattern: /^console\.error: Failed to load resource: net::ERR_FAILED$/, reason: 'the same refused read, as the console reports it' },
            { pattern: /^HTTP 502: .*\?uri=https:\/\/www\.w3\.org\/Icons\/w3c_home\.png/, reason: 'what the client answers a read it could not make' });

        await embeds(page, image, `.ldh-block-body > a[href="${image}"] > img[src="${image}"]`);
    });
});

// An object block with ldh:graph reads its value's description from that document instead of
// dereferencing the value's URI. That is how a dataspace shows an external resource it describes
// itself - one the proxy cannot reach (disabled, unreachable, a URI that serves no RDF) or whose
// remote description is not the one the dataspace curates. The external URIs below resolve to
// nothing an RDF client could read, so a block that went to the proxy instead would render an error.
test.describe('an object block with ldh:graph', { tag: '@owner' }, () => {
    const DCT = 'http://purl.org/dc/terms/', SCHEMA = 'https://schema.org/';
    const scratch = {};

    test.beforeEach(async () => {
        scratch.container = (await ldh(['create', 'container', '--parent', endUserBase, '--title', 'Object graph',
            '--slug', `object-graph-${randomUUID().slice(0, 8)}`])).stdout;
        scratch.descriptions = (await ldh(['create', 'item', '--container', scratch.container, '--title', 'Descriptions',
            '--slug', 'descriptions'])).stdout;
    });

    test.afterEach(async () => {
        if (scratch.container) await ldh(['delete', scratch.container], { allowFailure: true });
    });

    // the value's description in the local document, and an object block naming that document
    const describe = async (value, triples, fragment) => {
        await ldh(['patch', scratch.descriptions], { stdin: `INSERT { <${value}> ${triples} } WHERE {}` });
        await ldh(['add', 'object-block', '--title', 'External', '--uri', `#${fragment}`,
            '--value', value, '--graph', scratch.descriptions, scratch.container]);
        return page => page.locator(`div.block[about="${scratch.container}#${fragment}"] .ldh-obj-value`);
    };

    test('renders the local description of an external resource, without the proxy', async ({ page }) => {
        const value = `https://example.invalid/things/${randomUUID()}`, title = 'Described locally';
        const embedded = await describe(value, `<${DCT}title> "${title}"`, 'external-block');

        const proxied = [];
        page.on('request', request => { if (new URL(request.url()).searchParams.get('uri') === value) proxied.push(request.url()); });
        await goto(page, inMode(scratch.container, CONTENT_MODE));

        await expect(embedded(page)).toContainText(title);
        expect(proxied).toEqual([]);
    });

    test('embeds a YouTube video described as a schema:VideoObject', async ({ page }) => {
        const embedded = await describe('https://www.youtube.com/watch?v=g3i-yH95WZA',
            `a <${SCHEMA}VideoObject> ; <${SCHEMA}name> "LinkedDataHub 6 overview"`, 'video-block');
        await goto(page, inMode(scratch.container, CONTENT_MODE));

        await expect(embedded(page).locator('.ldh-video-embed iframe')).toHaveAttribute('src', 'https://www.youtube.com/embed/g3i-yH95WZA');
    });
});
