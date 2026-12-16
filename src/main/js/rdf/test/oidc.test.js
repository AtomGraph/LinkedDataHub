import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import { base64url, challenge, claims, client, htu } from '../oidc.js';

// The pure parts of the page's Solid-OIDC session; the flow itself runs in a browser (tests/ui).

describe('oidc', () => {
  test('a PKCE challenge is the base64url SHA-256 of the verifier (RFC 7636, appendix B)', async () => {
    assert.equal(await challenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'), 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
  });

  test('base64url has no padding and no + or /', () => {
    assert.equal(base64url(new Uint8Array([ 0xfb, 0xff ])), '-_8');
  });

  test('a proof names the URL without its query and fragment', () => {
    assert.equal(htu('https://remote.org/doc/?query=1#frag'), 'https://remote.org/doc/');
  });

  test('a page\'s client is its origin\'s client ID document, answered at its callback', () => {
    assert.deepEqual(client('https://other.localhost:4443'), {
      clientId: 'https://other.localhost:4443/oidc/client',
      redirectUri: 'https://other.localhost:4443/static/com/atomgraph/linkeddatahub/oidc/callback.html'
    });
  });

  test('the claims of a JWT are its payload', () => {
    const payload = Buffer.from(JSON.stringify({ webid: 'https://x.org/#me', aud: 'c' })).toString('base64url');
    assert.deepEqual(claims(`e30.${payload}.sig`), { webid: 'https://x.org/#me', aud: 'c' });
  });
});

describe('retrying', () => {
  test('sends a request refused with 429 again, anew, and gives up after a few', async () => {
    const { retrying } = await import('../oidc.js');
    let sent = 0;
    const ok = await retrying(async () => (++sent < 2 ? new Response(null, { status: 429, headers: { 'retry-after': '0' } }) : new Response('ok')));
    assert.equal(await ok.text(), 'ok');
    assert.equal(sent, 2);
    sent = 0;
    const refused = await retrying(async () => { sent++; return new Response(null, { status: 429, headers: { 'retry-after': '0.01' } }); });
    assert.equal(refused.status, 429);
    assert.equal(sent, 4);
  });
});
