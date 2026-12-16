// The client side of Solid-OIDC for the HTTP tests, as the browser's js/oidc.js does it with WebCrypto:
//   node dpop.mjs keygen <key file>                         a P-256 key pair, as a private JWK
//   node dpop.mjs proof <key file> <method> <url> [token]  a DPoP proof for a request
//   node dpop.mjs pkce                                      a PKCE verifier and its S256 challenge, on two lines
//   node dpop.mjs claim <jwt> <name>                        a claim of a JWT, unverified
import crypto from 'node:crypto';
import fs from 'node:fs';

const b64url = buffer => Buffer.from(buffer).toString('base64url');
const [ command, ...args ] = process.argv.slice(2);

if (command === 'keygen') {
  const { privateKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
  fs.writeFileSync(args[0], JSON.stringify(privateKey.export({ format: 'jwk' })), { mode: 0o600 });
} else if (command === 'proof') {
  const [ keyFile, method, url, token ] = args;
  const jwk = JSON.parse(fs.readFileSync(keyFile, 'utf8'));
  const key = crypto.createPrivateKey({ key: jwk, format: 'jwk' });
  const parsed = new URL(url);
  const header = { typ: 'dpop+jwt', alg: 'ES256', jwk: { kty: jwk.kty, crv: jwk.crv, x: jwk.x, y: jwk.y } };
  const payload = { jti: crypto.randomUUID(), htm: method, htu: parsed.origin + parsed.pathname, iat: Math.floor(Date.now() / 1000) };
  if (token) payload.ath = b64url(crypto.createHash('sha256').update(token).digest());
  const input = b64url(JSON.stringify(header)) + '.' + b64url(JSON.stringify(payload));
  const signature = crypto.sign('sha256', Buffer.from(input), { key, dsaEncoding: 'ieee-p1363' });
  process.stdout.write(input + '.' + b64url(signature));
} else if (command === 'pkce') {
  const verifier = b64url(crypto.randomBytes(32));
  process.stdout.write(verifier + '\n' + b64url(crypto.createHash('sha256').update(verifier).digest()) + '\n');
} else if (command === 'claim') {
  const value = JSON.parse(Buffer.from(args[0].split('.')[1], 'base64url').toString())[args[1]];
  process.stdout.write(typeof value === 'string' ? value : JSON.stringify(value));
} else {
  console.error('Usage: node dpop.mjs keygen|proof|pkce|claim ...');
  process.exit(2);
}
