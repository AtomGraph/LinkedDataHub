// Where the stack is, and how to authenticate against it.
//
// Environment variable names mirror tests/http/run.sh, so the two suites can be
// pointed at the same instance with one set of exports.
import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

export const repoRoot = fileURLToPath(new URL('../../..', import.meta.url));

export const endUserBase = process.env.END_USER_BASE_URL ?? 'https://localhost:4443/';
export const adminBase = process.env.ADMIN_BASE_URL ?? 'https://admin.localhost:4443/';
export const endUserEndpoint = process.env.END_USER_ENDPOINT_URL ?? 'http://localhost:3030/end-user';
export const adminEndpoint = process.env.ADMIN_ENDPOINT_URL ?? 'http://localhost:3030/admin';

// A second end-user dataspace, for the one thing the root dataspace cannot show on its own: a
// resource embedded from ANOTHER origin, which the browser fetches through the Linked Data proxy
// rather than directly. Which dataspace that is depends on the stack: the CI overlay
// (tests/http/config/dataspaces.trig) declares test.localhost, the dev config declares the
// demo's. So the preflight resolves it - from this variable when set, else by probing the
// origins those two files declare - and publishes the answer here for the workers, since a
// variable set in globalSetup reaches every spec.
//
// A function, not a constant: the module is evaluated before the preflight runs.
export const remoteEndUserBase = () => {
    const base = process.env.REMOTE_END_USER_BASE_URL;
    if (!base) {
        throw new Error('REMOTE_END_USER_BASE_URL is not set: the preflight resolves the remote dataspace before any spec runs');
    }
    return base;
};

// Its admin dataspace, by the platform's own convention for pairing the two origins.
export const remoteAdminBase = () => {
    const url = new URL(remoteEndUserBase());
    return `${url.protocol}//admin.${url.host}/`;
};

// ldh reads the PKCS12 keystore; the PEM beside it is what curl -E takes. Playwright
// wants the keystore too, so the suite never touches the PEM.
export const ownerKeystore = process.env.OWNER_CERT_KEYSTORE ?? join(repoRoot, 'ssl/owner/keystore.p12');
const ownerPasswordFile = process.env.OWNER_CERT_PASSWORD_FILE ?? join(repoRoot, 'secrets/owner_cert_password.txt');

// Read, never inline. Every ad-hoc script so far hardcoded this passphrase.
export function ownerPassword() {
    if (process.env.OWNER_CERT_PWD) return process.env.OWNER_CERT_PWD;
    if (!existsSync(ownerPasswordFile)) {
        throw new Error(`No owner certificate password at ${ownerPasswordFile}. `
            + `Run 'make cert' to generate the certificates, or set OWNER_CERT_PWD.`);
    }
    return readFileSync(ownerPasswordFile, 'utf8').trim();
}

// Every origin of the deployment, as an owner's browser presents its certificate to each. The end-user page issues
// requests against the admin origin while it loads, and the client reads another dataspace from that dataspace's own
// origin with the browser's credentials (js/fetch.js), so a context holding the certificate for fewer origins
// authenticates part of the page. The origins are the ones the stack's dataspace configs declare, read here because the
// config is evaluated before the preflight resolves the remote dataspace.
export function ownerCertificates() {
    const cert = { pfxPath: ownerKeystore, passphrase: ownerPassword() };
    const declared = ['config/dataspaces.trig', 'tests/http/config/dataspaces.trig'].map(path => join(repoRoot, path))
        .filter(path => existsSync(path))
        .flatMap(path => [...readFileSync(path, 'utf8').matchAll(/lds:origin\s+<([^>]+)>/g)].map(match => new URL(match[1]).origin));
    const origins = new Set([new URL(endUserBase).origin, new URL(adminBase).origin, ...declared]);
    if (process.env.REMOTE_END_USER_BASE_URL) {
        const remote = new URL(process.env.REMOTE_END_USER_BASE_URL);
        origins.add(remote.origin).add(`${remote.protocol}//admin.${remote.host}`);
    }
    return [...origins].map(origin => ({ origin, ...cert }));
}

// The stock SEF `make sef` produces. Since #383 this is NOT what the browser executes on a
// dataspace that imports a package: the app composes the platform's modules with the package's
// and publishes the result under sefDir, and the page names that file in its bootstrap script.
// The stock SEF still matters, because ClientStylesheetService digests it to derive the composed
// key - so it is the fingerprint the composition is keyed on, not the artifact that runs.
export const sefPath = 'static/com/atomgraph/linkeddatahub/xsl/client.xsl.sef.json';
export const localSef = join(repoRoot, 'target/ROOT', sefPath);

// Where the app writes composed stylesheets, bind-mounted from the host (docker-compose.yml:105).
// One file per distinct (platform build × import set), named by the key the page requests.
export const sefDir = join(repoRoot, 'sef');
// The public prefix of a composed stylesheet, mirroring ClientStylesheetService.PUBLIC_PATH.
export const composedSefPrefix = 'static/xsl/sef/';
