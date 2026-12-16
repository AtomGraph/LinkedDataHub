import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parse } from '../index.js';

// Compiles the client's standalone conversion stylesheets with the Saxon-JS compiler and runs them on Saxon-JS, the
// engine the browser runs them on. Neither declares DTD entities, so they compile as they are. convert/rdf-xml.xsl
// imports Web-Client's group-sort-triples.xsl, which the webapp has only once the Web-Client WAR is overlaid: it is
// staged next to it at the same relative path, from the overlaid target/ROOT when there is one, else from the
// Web-Client WAR the platform's pom names, in the local Maven repository (the JS-tests workflow downloads it there).

const require = createRequire(import.meta.url);
const SaxonJS = require('saxonjs-he');

const here = dirname(fileURLToPath(import.meta.url));
export const xsl = join(here, '../../../webapp/static/com/atomgraph/linkeddatahub/xsl');
export const resources = join(here, '../../../resources/com/atomgraph/linkeddatahub/xsl');
const root = join(here, '../../../../..');

// group-sort-triples.xsl, from the overlaid webapp or the Web-Client WAR
export function groupSortTriples() {
  const overlaid = join(root, 'target/ROOT/static/com/atomgraph/client/xsl/group-sort-triples.xsl');
  if (existsSync(overlaid)) return readFileSync(overlaid, 'utf8');

  const pom = readFileSync(join(root, 'pom.xml'), 'utf8');
  const version = pom.match(/<artifactId>client<\/artifactId>\s*<version>([^<]+)<\/version>\s*<type>war<\/type>/)[1];
  const war = join(process.env.MAVEN_REPOSITORY || join(homedir(), '.m2/repository'), `com/atomgraph/client/${version}/client-${version}.war`);
  if (!existsSync(war)) throw new Error(`Web-Client ${version} WAR not found at ${war}: build the platform or download it there`);
  return execFileSync('unzip', [ '-p', war, 'static/com/atomgraph/client/xsl/group-sort-triples.xsl' ], { encoding: 'utf8' });
}

// convert/rdf-xml.xsl staged with what it imports, compiled
export function compileRdfXml() {
  const dir = mkdtempSync(join(tmpdir(), 'ldh-rdf-xml-'));
  mkdirSync(join(dir, 'com/atomgraph/linkeddatahub/xsl/convert'), { recursive: true });
  mkdirSync(join(dir, 'com/atomgraph/client/xsl'), { recursive: true });
  copyFileSync(join(xsl, 'convert/rdf-xml.xsl'), join(dir, 'com/atomgraph/linkeddatahub/xsl/convert/rdf-xml.xsl'));
  writeFileSync(join(dir, 'com/atomgraph/client/xsl/group-sort-triples.xsl'), groupSortTriples());
  return compile(join(dir, 'com/atomgraph/linkeddatahub/xsl/convert/rdf-xml.xsl'));
}

export function compile(path) {
  const dir = mkdtempSync(join(tmpdir(), 'ldh-convert-'));
  const sef = join(dir, 'out.sef.json');
  execFileSync(process.execPath, [ require.resolve('xslt3-he/xslt3.js'), `-xsl:${path}`, `-export:${sef}`, '-nogo' ], { stdio: 'pipe' });
  return sef;
}

// a stylesheet's serialized result, from its initial template or a named one
export async function run(sef, params, initialTemplate) {
  const result = await SaxonJS.transform({
    stylesheetFileName: sef,
    ...(initialTemplate ? { initialTemplate } : {}),
    stylesheetParams: params,
    destination: initialTemplate ? 'raw' : 'serialized'
  }, 'async');
  return result.principalResult;
}

// triples as N-Triples-like lines with blank nodes renamed in order of appearance, sorted: two graphs whose blank nodes
// are only relabelled compare equal as long as they are written in the same order, which suffices for the tests' graphs
export function canonical(triples) {
  const labels = new Map();
  const term = t => t.t === 'bnode' ? `_:${labels.has(t.v) ? labels.get(t.v) : labels.set(t.v, labels.size).get(t.v)}`
    : t.t === 'iri' ? `<${t.v}>` : `"${t.v}"${t.lang ? '@' + t.lang : ''}${t.dt ? '^^<' + t.dt + '>' : ''}`;
  return triples.map(({ s, p, o }) => `${term(s)} ${term(p)} ${term(o)} .`).sort();
}

export { parse };
