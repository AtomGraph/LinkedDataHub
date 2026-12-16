// The page's Solid-OIDC session: the tokens it sends to other origins, as its agent's own WebID.
//
// A page is a Solid-OIDC client of its dataspace (the client ID document at /oidc/client), and its agent's provider is
// the issuer the WebID names; for this deployment's agents, the root dataspace. The page gets a code from the
// provider's authorization endpoint, which knows the agent by the login it already holds there, at the callback page
// (CALLBACK_PATH) on its own origin, which redeems it for tokens bound to a key only this origin holds: a WebCrypto key
// pair whose private key cannot be exported, kept in IndexedDB. Every token request and every request a token goes with
// carries a proof signed by it (DPoP), so a copied token is useless without the key.
//
// start() decides on every page load, before the client renders, whether to sign in silently (prompt=none): when the
// page is authenticated but holds no tokens for its agent, and, on a page the server rendered for nobody, when the
// provider says the browser is logged in there (oidc/session, which only this deployment's pages can read) or when this
// origin signed in with a provider before. A silent sign-in runs in a hidden frame, so the page is not left: the
// callback in the frame hands the result to the page. Each provider is tried once per tab. Only login() leaves the page,
// for a sign-in the agent asks for.

export const CALLBACK_PATH = '/static/com/atomgraph/linkeddatahub/oidc/callback.html';
export const CLIENT_PATH = '/oidc/client';
export const SCOPE = 'openid webid offline_access';

const SESSION = 'ldh.oidc.session'; // localStorage: the tokens and who they are for
const ISSUER = 'ldh.oidc.issuer'; // localStorage: the provider this origin last signed in with
const PENDING = 'ldh.oidc.pending.'; // sessionStorage, by state: the authorization requests the callback answers
const MESSAGE = 'ldh-oidc-callback'; // what the callback in a frame tells the page
const SILENT_TIMEOUT = 10_000;
const TRIED = 'ldh.oidc.tried'; // sessionStorage: the providers a silent sign-in was tried with in this tab
const DB = 'ldh-oidc';
const STORE = 'keys';
const KEY = 'dpop';
const EXPIRY_MARGIN = 30_000; // a token this close to expiring is refreshed first

const encoder = new TextEncoder();
const RETRIES = 3;

/**
 * Sends a request again when the server refuses it with 429, as the client does every other request: after
 * Retry-After, or a second, at most five, a few times. The request is made anew each time, so a token request carries a
 * fresh proof.
 */
export async function retrying(send) {
  for (let attempt = 0; ; attempt++) {
    const response = await send();
    if (response.status !== 429 || attempt >= RETRIES) return response;
    const after = Number(response.headers.get('retry-after'));
    await new Promise(resolve => setTimeout(resolve, Math.min(Number.isFinite(after) && after > 0 ? after * 1000 : 1000, 5000)));
  }
}

/** Base64url of bytes, without padding. */
export function base64url(bytes) {
  let binary = '';
  for (const byte of new Uint8Array(bytes)) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function randomString(bytes = 32) {
  return base64url(crypto.getRandomValues(new Uint8Array(bytes)));
}

/** The PKCE S256 challenge of a verifier. */
export async function challenge(verifier) {
  return base64url(await crypto.subtle.digest('SHA-256', encoder.encode(verifier)));
}

/** The claims of a JWT, unverified: the page reads its own ID token, which came from the provider over TLS. */
export function claims(jwt) {
  const payload = jwt.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
  return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(payload), c => c.charCodeAt(0))));
}

/** A URL without its query and fragment, as a DPoP proof names it. */
export function htu(url) {
  const parsed = new URL(url);
  return parsed.origin + parsed.pathname;
}

/** A provider's identifier with the trailing slash its endpoints are resolved against. */
function slashed(issuer) {
  return issuer.endsWith('/') ? issuer : issuer + '/';
}

function store() {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open(DB, 1);
    open.onupgradeneeded = () => open.result.createObjectStore(STORE);
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => reject(open.error);
  });
}

function stored(db, mode, action) {
  return new Promise((resolve, reject) => {
    const request = action(db.transaction(STORE, mode).objectStore(STORE));
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

let keyPair = null;

/** The origin's DPoP key pair, generated once: the private key cannot be exported, not even by this page. */
async function keys() {
  if (!keyPair) keyPair = (async () => {
    const db = await store();
    const existing = await stored(db, 'readonly', s => s.get(KEY));
    if (existing) return existing;
    const generated = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, false, [ 'sign', 'verify' ]);
    await stored(db, 'readwrite', s => s.put(generated, KEY));
    return generated;
  })();
  return keyPair;
}

/** A DPoP proof for a request, with the hash of the access token it goes with. */
export async function proof(method, url, accessToken) {
  const pair = await keys();
  const { kty, crv, x, y } = await crypto.subtle.exportKey('jwk', pair.publicKey);
  const header = { typ: 'dpop+jwt', alg: 'ES256', jwk: { kty, crv, x, y } };
  const payload = { jti: crypto.randomUUID(), htm: method.toUpperCase(), htu: htu(url), iat: Math.floor(Date.now() / 1000) };
  if (accessToken) payload.ath = base64url(await crypto.subtle.digest('SHA-256', encoder.encode(accessToken)));

  const input = base64url(encoder.encode(JSON.stringify(header))) + '.' + base64url(encoder.encode(JSON.stringify(payload)));
  const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, pair.privateKey, encoder.encode(input));
  return input + '.' + base64url(signature); // WebCrypto's ECDSA signature is r and s, as JWS has it
}

/** The page's tokens and who they are for, if it holds any. */
export function session() {
  try { return JSON.parse(localStorage.getItem(SESSION)); } catch { return null; }
}

function save(issuer, clientId, tokenEndpoint, response, webid) {
  const s = {
    issuer, clientId, tokenEndpoint, webid,
    accessToken: response.access_token,
    expiresAt: Date.now() + (response.expires_in || 300) * 1000,
    refreshToken: response.refresh_token || null
  };
  localStorage.setItem(SESSION, JSON.stringify(s));
  localStorage.setItem(ISSUER, issuer);
  return s;
}

/** Drops the page's tokens. The key stays: it identifies nobody. */
export function logout() {
  localStorage.removeItem(SESSION);
  localStorage.removeItem(ISSUER);
}

async function configuration(fetch, issuer) {
  const response = await retrying(() => fetch(slashed(issuer) + '.well-known/openid-configuration', { credentials: 'omit' }));
  if (!response.ok) throw new Error(`The configuration of ${issuer} cannot be read`);
  const config = await response.json();
  if (slashed(config.issuer) !== slashed(issuer)) throw new Error(`The configuration of ${issuer} names another issuer`);
  return config;
}

/** The client this page is: its origin's client ID document, and the callback the provider sends the browser back to. */
export function client(origin) {
  return { clientId: origin + CLIENT_PATH, redirectUri: origin + CALLBACK_PATH };
}

/** An authorization request: its URL, and what the callback needs to answer it, kept in this tab under its state. */
async function request(fetch, issuer, prompt, returnTo) {
  const config = await configuration(fetch, issuer);
  const { clientId, redirectUri } = client(location.origin);
  const pending = { issuer: config.issuer, tokenEndpoint: config.token_endpoint, verifier: randomString(), state: randomString(16), nonce: randomString(16), returnTo: returnTo || location.href };
  sessionStorage.setItem(PENDING + pending.state, JSON.stringify(pending));

  const url = new URL(config.authorization_endpoint);
  url.search = new URLSearchParams({
    response_type: 'code', client_id: clientId, redirect_uri: redirectUri, scope: SCOPE,
    state: pending.state, nonce: pending.nonce, code_challenge: await challenge(pending.verifier), code_challenge_method: 'S256',
    ...(prompt ? { prompt } : {})
  });
  return { url: url.toString(), pending };
}

/** Sends the browser to sign in with a provider, and back to the page afterwards: a sign-in the agent asked for. */
export async function login(fetch, issuer, { prompt, returnTo } = {}) {
  const { url } = await request(fetch, issuer, prompt, returnTo);
  location.assign(url);
  return new Promise(() => {}); // the page is leaving
}

/**
 * Signs in without leaving the page or showing anything: the authorization request runs in a hidden frame, whose
 * callback hands the result back. Settles with the session, or null if the provider wants a login or a consent, shows
 * a page of its own (which the frame cannot read), or does not answer in time.
 */
export async function silent(fetch, issuer) {
  const { url, pending } = await request(fetch, issuer, 'none');
  return new Promise(resolve => {
    const frame = document.createElement('iframe');
    frame.hidden = true;
    frame.setAttribute('aria-hidden', 'true');
    let timer = null;
    const done = result => {
      window.removeEventListener('message', listen);
      clearTimeout(timer);
      frame.remove();
      sessionStorage.removeItem(PENDING + pending.state);
      resolve(result);
    };
    const listen = event => {
      if (event.origin !== location.origin || event.source !== frame.contentWindow || !event.data || event.data.type !== MESSAGE || event.data.state !== pending.state) return;
      done(event.data.ok ? session() : null);
    };
    window.addEventListener('message', listen);
    // a page the frame cannot read is the provider's own, not the callback: an error, a login or a consent screen
    frame.addEventListener('load', () => {
      try { void frame.contentWindow.location.href; } catch { done(null); }
    });
    timer = setTimeout(() => done(null), SILENT_TIMEOUT);
    frame.src = url;
    (document.body || document.documentElement).appendChild(frame);
  });
}

/**
 * Redeems the code the provider sent the browser back with. Run by the callback page: in a frame, it tells the page
 * that started the sign-in; otherwise it returns to the page that asked.
 */
export async function callback(fetch) {
  const params = new URLSearchParams(location.search);
  const state = params.get('state');
  let pending = null;
  try { pending = state ? JSON.parse(sessionStorage.getItem(PENDING + state)) : null; } catch { /* none */ }
  sessionStorage.removeItem(PENDING + state);
  const framed = window.parent !== window;
  const back = pending && new URL(pending.returnTo, location.origin).origin === location.origin ? pending.returnTo : '/';
  const finish = ok => {
    if (framed) window.parent.postMessage({ type: MESSAGE, state, ok }, location.origin);
    else location.replace(back);
  };

  // the answer must be to a request this tab made, and from the provider it was made to (RFC 9207)
  if (!pending || (params.get('iss') && slashed(params.get('iss')) !== slashed(pending.issuer))) return finish(false);
  if (params.get('error')) {
    if (params.get('error') !== 'login_required' && params.get('error') !== 'consent_required')
      console.warn(`Signing in with ${pending.issuer} failed: ${params.get('error')} ${params.get('error_description') || ''}`);
    return finish(false);
  }

  try {
    const { clientId, redirectUri } = client(location.origin);
    const response = await retrying(async () => fetch(pending.tokenEndpoint, {
      method: 'POST',
      credentials: 'omit',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', DPoP: await proof('POST', pending.tokenEndpoint) },
      body: new URLSearchParams({ grant_type: 'authorization_code', code: params.get('code'), redirect_uri: redirectUri, client_id: clientId, code_verifier: pending.verifier })
    }));
    const tokens = await response.json();
    if (!response.ok) throw new Error(tokens.error_description || tokens.error);

    const id = claims(tokens.id_token);
    const audience = [].concat(id.aud);
    if (slashed(id.iss) !== slashed(pending.issuer) || !audience.includes(clientId) || id.nonce !== pending.nonce)
      throw new Error('The ID token is not for this sign-in');
    save(pending.issuer, clientId, pending.tokenEndpoint, tokens, id.webid || id.sub);
    finish(true);
  } catch (error) {
    console.warn(`Signing in with ${pending.issuer} failed`, error);
    finish(false);
  }
}

let refreshing = null;

/** A valid access token, refreshed if it is about to expire; null if the page holds none, or the grant has ended. */
export async function accessToken(fetch, force = false) {
  const s = session();
  if (!s) return null;
  if (!force && s.expiresAt - EXPIRY_MARGIN > Date.now()) return s.accessToken;
  if (!s.refreshToken) { logout(); return null; }

  if (!refreshing) refreshing = (async () => {
    try {
      const response = await retrying(async () => fetch(s.tokenEndpoint, {
        method: 'POST',
        credentials: 'omit',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded', DPoP: await proof('POST', s.tokenEndpoint) },
        body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: s.refreshToken, client_id: s.clientId })
      }));
      if (!response.ok) { logout(); return null; } // the grant has ended: logged out at the provider, or expired
      return save(s.issuer, s.clientId, s.tokenEndpoint, await response.json(), s.webid).accessToken;
    } catch {
      return null; // the provider is unreachable: try again on the next request
    } finally {
      refreshing = null;
    }
  })();
  return refreshing;
}

/** The headers a request goes with to be authenticated by the page's token. */
export async function authorization(fetch, method, url) {
  const token = await accessToken(fetch);
  if (!token) return null;
  return { authorization: 'DPoP ' + token, dpop: await proof(method, url, token) };
}

function tried(issuer) {
  try { return JSON.parse(sessionStorage.getItem(TRIED)) || []; } catch { return []; }
}

function markTried(issuer) {
  sessionStorage.setItem(TRIED, JSON.stringify([ ...tried(), slashed(issuer) ]));
}

function untried(issuer) {
  return issuer && !tried().includes(slashed(issuer));
}

/** Who the browser is logged in as at this deployment's provider, which only this deployment's pages may ask. */
async function loggedInAt(fetch, issuer) {
  try {
    const response = await retrying(() => fetch(slashed(issuer) + 'oidc/session', { credentials: 'include', cache: 'no-store' }));
    return response.ok ? (await response.json()).webid || null : null;
  } catch {
    return null;
  }
}

/**
 * Decides, as the page loads, whether it has a token session, and signs in silently to get one where the agent has a
 * login to sign in with.
 *
 * @param {Function} fetch the browser's fetch
 * @param {{issuer: string, agent: (string|null)}} config this deployment's provider, and the agent the server rendered
 *   the page for, if any
 * @returns {Promise<{webid: string, issuer: string}|null>} the token session, if the page has one
 */
export async function start(fetch, config) {
  if (!window.crypto || !crypto.subtle || !window.indexedDB) return null;
  const s = session();

  if (config.agent) {
    if (s && s.webid !== config.agent) logout(); // another agent's: the browser has logged in as someone else since
    if (s && s.webid === config.agent && await accessToken(fetch)) return s;
    if (untried(config.issuer)) {
      markTried(config.issuer);
      const signed = await silent(fetch, config.issuer);
      if (signed && signed.webid === config.agent) return signed;
      if (signed) logout(); // the provider's login is someone else's
    }
    return null;
  }

  // a page the server rendered for nobody: the agent is the token's, if the page holds one that is still in force
  if (s && await accessToken(fetch)) return session();

  if (untried(config.issuer)) {
    markTried(config.issuer);
    if (await loggedInAt(fetch, config.issuer)) return silent(fetch, config.issuer);
  }
  const remembered = localStorage.getItem(ISSUER);
  if (remembered && untried(remembered)) {
    markTried(remembered);
    return silent(fetch, remembered);
  }
  return null;
}
