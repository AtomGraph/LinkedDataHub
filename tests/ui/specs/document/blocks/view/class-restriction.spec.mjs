// A view attached to a property shows on the pages of the classes that say they use the property, by an OWL
// restriction on it, as it shows on those in the property's domain or range.
//
// A domain or a range is a statement about every use of a property, which an ontology cannot make of a property it
// does not own. What it can say is how one of its classes uses it: "a concept is held in schemes" is
// skos:Concept rdfs:subClassOf [ owl:onProperty :heldIn ; owl:allValuesFrom skos:ConceptScheme ]. The page's lookup of
// its views (client/block.xsl, ldh:ontology-view-query) read domains and ranges only, so a view of a property described
// this way showed on no page at all.
//
// A view (ldh:view) belongs on the page of the restricted class, an inverse view (ldh:inverseView) on the page of the
// class the restriction names for the property's values; the class at the other end is what the view's Create makes.
//
// The properties and views are this spec's own fixture, written into the application's copy of the taxonomy package's
// ontology before the test and removed after it, as the union domain and range spec plants its own there. Every view
// shows when empty, so what it finds does not decide whether it appears.
import { test, expect } from '../../../../lib/console.mjs';
import { goto, settled } from '../../../../lib/settle.mjs';
import { ldh } from '../../../../lib/fixtures.mjs';
import { adminBase } from '../../../../lib/stack.mjs';
import { conceptPage, packageOntologyDocument, scheme } from '../../../../lib/taxonomy.mjs';
import { viewBlock } from '../../../../lib/view.mjs';

const SKOS = 'http://www.w3.org/2004/02/skos/core#';
const LDH = 'https://w3id.org/atomgraph/linkeddatahub#';
const AC = 'https://w3id.org/atomgraph/client#';
const SP = 'http://spinrdf.org/sp#';
const SPIN = 'http://spinrdf.org/spin#';
const DCT = 'http://purl.org/dc/terms/';
const RDFS = 'http://www.w3.org/2000/01/rdf-schema#';
const OWL = 'http://www.w3.org/2002/07/owl#';

// a concept is held in schemes, all of its values: the inverse view belongs on a scheme's page
const INVERSE_PROPERTY = `${packageOntologyDocument}#heldInRestrictionFixture`;
const INVERSE_VIEW = `${packageOntologyDocument}#RestrictionInverseViewFixture`;
const INVERSE_QUERY = `${packageOntologyDocument}#SelectRestrictionInverseViewFixture`;
// a concept is filed under some scheme: the view belongs on a concept's page
const FORWARD_PROPERTY = `${packageOntologyDocument}#filedUnderRestrictionFixture`;
const FORWARD_VIEW = `${packageOntologyDocument}#RestrictionViewFixture`;
const FORWARD_QUERY = `${packageOntologyDocument}#SelectRestrictionViewFixture`;
// declared the other way, by a domain and a range: its view belongs on a concept's page as it always did
const DOMAIN_PROPERTY = `${packageOntologyDocument}#listedInDomainFixture`;
const DOMAIN_VIEW = `${packageOntologyDocument}#DomainViewFixture`;
const DOMAIN_QUERY = `${packageOntologyDocument}#SelectDomainViewFixture`;

const clearOntologies = () => ldh(['admin', 'clear', 'ontology', adminBase], { allowFailure: true });

const view = (uri, title, query, text) => [
    `  <${uri}> a ldh:View ; dct:title "${title}" ; spin:query <${query}> ; ac:mode ac:TableMode ; ldh:showWhenEmpty true .`,
    `  <${query}> a sp:Select ; dct:title "${title}" ; sp:text "${text}" .`,
];

const attach = () => ldh(['patch', packageOntologyDocument], { stdin: [
    `PREFIX skos: <${SKOS}>`, `PREFIX ldh: <${LDH}>`, `PREFIX ac: <${AC}>`, `PREFIX sp: <${SP}>`, `PREFIX spin: <${SPIN}>`,
    `PREFIX dct: <${DCT}>`, `PREFIX rdfs: <${RDFS}>`, `PREFIX owl: <${OWL}>`,
    `INSERT {`,
    `  <${INVERSE_PROPERTY}> a owl:ObjectProperty ; rdfs:label "Held in" ;`,
    `    ldh:inverseView <${INVERSE_VIEW}> .`,
    `  skos:Concept rdfs:subClassOf [ a owl:Restriction ; owl:onProperty <${INVERSE_PROPERTY}> ; owl:allValuesFrom skos:ConceptScheme ] .`,
    ...view(INVERSE_VIEW, 'Restriction inverse view fixture', INVERSE_QUERY,
        `SELECT DISTINCT ?concept WHERE { GRAPH ?graph { ?concept <${SKOS}inScheme> $about } }`),
    `  <${FORWARD_PROPERTY}> a owl:ObjectProperty ; rdfs:label "Filed under" ;`,
    `    ldh:view <${FORWARD_VIEW}> .`,
    `  skos:Concept rdfs:subClassOf [ a owl:Restriction ; owl:onProperty <${FORWARD_PROPERTY}> ; owl:someValuesFrom skos:ConceptScheme ] .`,
    ...view(FORWARD_VIEW, 'Restriction view fixture', FORWARD_QUERY,
        `SELECT DISTINCT ?scheme WHERE { GRAPH ?graph { $about <${SKOS}inScheme> ?scheme } }`),
    `  <${DOMAIN_PROPERTY}> a owl:ObjectProperty ; rdfs:label "Listed in" ;`,
    `    rdfs:domain skos:Concept ; rdfs:range skos:ConceptScheme ;`,
    `    ldh:view <${DOMAIN_VIEW}> .`,
    ...view(DOMAIN_VIEW, 'Domain view fixture', DOMAIN_QUERY,
        `SELECT DISTINCT ?scheme WHERE { GRAPH ?graph { $about <${SKOS}inScheme> ?scheme } }`),
    `} WHERE {}`,
].join('\n') });

// the properties, the views and their queries, and the restrictions on the properties with what makes a class theirs
const detach = () => ldh(['patch', packageOntologyDocument], { allowFailure: true, stdin: [
    `PREFIX rdfs: <${RDFS}>`, `PREFIX owl: <${OWL}>`,
    `DELETE { ?s ?p ?o }`,
    `WHERE {`,
    `    { VALUES ?s { <${INVERSE_PROPERTY}> <${FORWARD_PROPERTY}> <${DOMAIN_PROPERTY}> <${INVERSE_VIEW}> <${FORWARD_VIEW}> <${DOMAIN_VIEW}> <${INVERSE_QUERY}> <${FORWARD_QUERY}> <${DOMAIN_QUERY}> }`,
    `      ?s ?p ?o }`,
    `  UNION`,
    `    { VALUES ?property { <${INVERSE_PROPERTY}> <${FORWARD_PROPERTY}> }`,
    `      ?s owl:onProperty ?property ; ?p ?o }`,
    `  UNION`,
    `    { VALUES ?property { <${INVERSE_PROPERTY}> <${FORWARD_PROPERTY}> }`,
    `      ?o owl:onProperty ?property . ?s ?p ?o FILTER (?p = rdfs:subClassOf) }`,
    `}`,
].join('\n') });

test.describe('a view of a property a class restricts', { tag: '@owner' }, () => {
    // The declaration is the fixture's, and which views a type gets does not depend on who is reading.
    const owner = testInfo => testInfo.project.name === 'owner';
    test.beforeEach(async ({}, testInfo) => {
        test.skip(!owner(testInfo), 'which views a type gets is the same for either agent');
    });
    test.beforeAll(async ({}, testInfo) => {
        if (!owner(testInfo)) return;
        await attach();
        await clearOntologies();
    });
    test.afterAll(async ({}, testInfo) => {
        if (!owner(testInfo)) return;
        await detach();
        await clearOntologies();
    });

    test('an inverse view shows on the page of the class a restriction names for the values', async ({ page }) => {
        await goto(page, conceptPage(scheme));
        await settled(page);

        await expect(viewBlock(page, INVERSE_PROPERTY)).toHaveCount(1);
        // what its Create makes is the restricted class: a concept held in this scheme
        await expect(viewBlock(page, INVERSE_PROPERTY)).toHaveAttribute('data-for-class', `${SKOS}Concept`);
        await expect(viewBlock(page, FORWARD_PROPERTY)).toHaveCount(0);
        await expect(viewBlock(page, DOMAIN_PROPERTY)).toHaveCount(0);
    });

    test('a view shows on the page of the restricted class', async ({ page }) => {
        await goto(page, conceptPage('coffee'));
        await settled(page);

        await expect(viewBlock(page, FORWARD_PROPERTY)).toHaveCount(1);
        // what its Create makes is the class the restriction names for the values: a scheme this concept is filed under
        await expect(viewBlock(page, FORWARD_PROPERTY)).toHaveAttribute('data-for-class', `${SKOS}ConceptScheme`);
        await expect(viewBlock(page, INVERSE_PROPERTY)).toHaveCount(0);
    });

    test("a view still shows on the page of a class in the property's domain", async ({ page }) => {
        await goto(page, conceptPage('coffee'));
        await settled(page);

        await expect(viewBlock(page, DOMAIN_PROPERTY)).toHaveCount(1);
        await expect(viewBlock(page, DOMAIN_PROPERTY)).toHaveAttribute('data-for-class', `${SKOS}ConceptScheme`);
    });
});
