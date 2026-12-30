// The assistant: a request in words becomes a plan, and the plan runs only when the reader says so.
//
// A conversation is a block. An ldh:Chat resource is placed in a document by an object block, like a
// view or a chart, and its turns are ldh:ChatTurn resources, its rdf:_N members. So a page holds as
// many conversations as it has chat blocks, a conversation is there when the reader comes back, and
// each chat block ends in its own composer. The create bar's Assistant button starts a new chat
// block before the bar; nothing is written until its first question, which writes the chat and the
// block that places it. Every turn is written when it ends - its question, its plan, who asked and
// when, and the facts of its run, never its rows or its answer - and the block draws its turns from
// the store whenever it is rendered, running nothing: a reader replays a turn's plan on a click, as
// themselves. Turns stored before that, with their rows and answer, are drawn as they were.
//
// Most of what follows needs no model: a chat is seeded with the CLI, and the plan service is
// answered by the spec where only the exchange matters - a reply that declines in words is a whole
// turn, and the request carries the history the conversation sends. The last specs need the
// web-algebra service and a model key behind it; what they assert is the shape of the exchange, not
// the model's wording, and their requests are ones the ldh-* family answers with one operation.
import { randomUUID } from 'node:crypto';
import { test, expect } from '../../lib/console.mjs';
import { goto, hydrated } from '../../lib/settle.mjs';
import { ldh } from '../../lib/fixtures.mjs';
import { adminBase, endUserBase } from '../../lib/stack.mjs';
import { CONTENT_MODE, inMode } from '../../lib/mode.mjs';

const WA = 'https://w3id.org/atomgraph/web-algebra';
const WALDH = 'https://w3id.org/atomgraph/web-algebra/linkeddatahub';
const XHTML = 'http://www.w3.org/1999/xhtml';
const SEEDED_QUESTION = 'Which titles are in the seeded chat?';
const SEEDED_ANSWER = 'Two titles: Seeded alpha and Seeded beta.';
const DECLINED = 'Declined by the spec.';

// A container of this spec's own under the root: the plans create documents, and nothing counts the
// root's children. The spec removes what it made.
const scratch = { container: null, written: [], authorization: null };

test.beforeEach(async () => {
    const slug = `assistant-${randomUUID().slice(0, 8)}`;
    scratch.container = (await ldh(['create', 'container', '--parent', endUserBase, '--title', 'Assistant spec', '--slug', slug])).stdout;
    scratch.written = [];
    scratch.authorization = null;
});

// The plan service writes no turns unless a spec says so: its turns route answers 404, as an older service without it
// does, and the page then writes each turn itself - without its rows and its answer. A spec about a service that writes
// them routes it again, which takes precedence over this
const TURNS = /\/webalgebra\/turns$/;
test.beforeEach(async ({ page, allowNoise }) => {
    await page.route(TURNS, route => route.fulfill({ status: 404, contentType: 'text/plain', body: 'Not Found' }));
    allowNoise.push({ pattern: /^HTTP 404: .*\/webalgebra\/turns$/, reason: 'a plan service without the turns route answers 404' });
    allowNoise.push({ pattern: /^console\.error: Failed to load resource: the server responded with a status of 404 /, reason: 'the browser logs that 404 too' });
});

test.afterEach(async () => {
    for (const uri of scratch.written) await ldh(['delete', uri], { allowFailure: true });
    if (scratch.container) await ldh(['delete', scratch.container], { allowFailure: true });
    if (scratch.authorization) await ldh(['delete', scratch.authorization], { allowFailure: true });
});

// A stored chat with one read-only turn that returned two rows: placed by an object block, which the
// CLI appends as the document's next rdf:_N, and described by one POST of the chat and its turn
async function seedChat(doc, name = 'seeded') {
    const chat = `${doc}#${name}-chat`;
    const turn = `${doc}#${name}-turn-1`;
    await ldh(['add', 'object-block', '--title', `${name} block`, '--uri', `#${name}-block`, '--value', chat, doc]);
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Lists the titles</wa:summary><SELECT xmlns="${WA}"><endpoint>${endUserBase}sparql</endpoint><query>SELECT ?title WHERE { GRAPH ?g { ?s &lt;http://purl.org/dc/terms/title&gt; ?title } } LIMIT 2</query></SELECT></wa:plan>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="120"/></wa:steps><wa:result><sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="title"/></head><results><result><binding name="title"><literal>Seeded alpha</literal></binding></result><result><binding name="title"><literal>Seeded beta</literal></binding></result></results></sparql></wa:result></wa:execution>`;
    const turtle = `@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .
@prefix ldh: <https://w3id.org/atomgraph/linkeddatahub#> .
@prefix dct: <http://purl.org/dc/terms/> .
<${chat}> a ldh:Chat ; dct:title "Seeded chat" ; rdf:_1 <${turn}> .
<${turn}> a ldh:ChatTurn ;
    ldh:question "${SEEDED_QUESTION}" ;
    ldh:answer "${SEEDED_ANSWER}" ;
    ldh:plan """${plan}"""^^rdf:XMLLiteral ;
    ldh:execution """${execution}"""^^rdf:XMLLiteral ;
    ldh:outcome "2 rows" .
`;
    await ldh(['post', '--content-type', 'text/turtle', doc], { stdin: turtle });
    return chat;
}

const content = page => page.locator('.ldh-pane.is-active .content-body');
const dock = page => content(page).locator('> .ldh-create-dock');
const button = page => dock(page).locator('.ldh-chat-open');
const chatOf = (page, uri) => page.locator(`.ldh-chat[data-chat="${uri}"]`);
const ephemeral = page => content(page).locator('> .ldh-chat-ephemeral');
const composer = chat => chat.locator('> form.ldh-chat-composer textarea');
const cards = chat => chat.locator('.ldh-chat-log > .ldh-chat-plan');

// the plan service answered by the spec: it declines in words, which is a whole turn, and the request
// is kept so the history it carried can be read
async function declinePlans(page) {
    const requests = [];
    await page.route(/\/webalgebra\/plans$/, async route => {
        requests.push(route.request().postDataJSON());
        await route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:plan xmlns:wa="${WA}"><wa:message>${DECLINED}</wa:message></wa:plan>` });
    });
    return requests;
}

const stored = async doc => (await ldh(['get', '--accept', 'text/turtle', doc])).stdout;

// The question to the real plan service, for the specs that need a model to write the plan. A stack
// whose plan service has no model key - CI declares none - answers 503, and such a spec is skipped:
// it cannot say anything about a plan nobody wrote. Any other answer is the spec's to judge.
async function askTheModel(page, chat, question, allowNoise) {
    allowNoise.push({ pattern: /^HTTP 503: .*\/webalgebra\/plans$/, reason: 'a plan service without a model key declines with 503' });
    allowNoise.push({ pattern: /^console\.error: Failed to load resource: the server responded with a status of 503 /, reason: 'the browser logs that 503 too' });
    const planned = page.waitForResponse(response => /\/webalgebra\/plans$/.test(response.url()));
    await composer(chat).fill(question);
    await composer(chat).press('Enter');
    test.skip((await planned).status() === 503, 'the plan service runs without a model key');
}

// The Assistant button is offered only by a stack that runs the assistant - the "assistant" compose profile, which
// /context advertises as lds:assistant - and CI runs without it. A spec that starts a chat from the button is skipped
// there; a stored chat block draws its turns and continues without it, so those specs run on every stack.
let assistantOffered;
async function requireAssistant() {
    assistantOffered ??= (await ldh(['get', '--accept', 'application/n-triples', `${endUserBase}context`])).stdout.includes('<https://w3id.org/atomgraph/linkeddatahub/dataspaces#assistant>');
    test.skip(!assistantOffered, 'the stack runs without the assistant');
}

test('the Assistant button starts a chat block with its own composer, and nothing is written until a question', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    // the bar holds the button and nothing else of the assistant's
    await expect(dock(page).locator('form')).toHaveCount(0);
    await button(page).click();

    // a chat block before the bar, headed as a block is, ending in its own composer, which takes the focus
    await expect(ephemeral(page)).toHaveCount(1);
    await expect(content(page).locator('> .ldh-chat-ephemeral + .ldh-create-dock')).toHaveCount(1);
    const first = ephemeral(page).nth(0).locator('.ldh-chat');
    await expect(first.locator('> form.ldh-chat-composer')).toBeVisible();
    await expect(composer(first)).toBeFocused();
    await expect(ephemeral(page).locator('.ldh-block-head .ttl')).toHaveText(/\S/);

    // every press starts another
    await button(page).click();
    await expect(ephemeral(page)).toHaveCount(2);
    const second = ephemeral(page).nth(1).locator('.ldh-chat');
    await expect(composer(second)).toBeFocused();
    expect(await first.getAttribute('data-chat')).not.toBe(await second.getAttribute('data-chat'));

    // one nothing was asked in goes with Escape from its composer, or with its x
    await composer(second).press('Escape');
    await expect(ephemeral(page)).toHaveCount(1);
    await ephemeral(page).locator('.ldh-chat-close').click();
    await expect(ephemeral(page)).toHaveCount(0);

    // and none of it reached the document
    expect(await stored(scratch.container)).not.toContain('linkeddatahub#Chat');
});

test('a stored chat draws its turns, continues with its own history, and stores the new turn', { tag: '@owner' }, async ({ page }) => {
    const chatUri = await seedChat(scratch.container);
    const requests = await declinePlans(page);
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    // the turn as it was stored: the question, the answer first on its card, the trace folded under its count and
    // gone green, and the rows it returned in a well
    const chat = chatOf(page, chatUri);
    await expect(chat.locator('.ldh-chat-turn')).toHaveText([SEEDED_QUESTION], { timeout: 30_000 });
    const card = cards(chat).first();
    await expect(card.locator('> :first-child')).toHaveClass(/ldh-chat-answer/);
    await expect(card.locator('.ldh-chat-answer')).toHaveText(SEEDED_ANSWER);
    const trace = card.locator('details.ldh-chat-trace');
    await expect(trace).not.toHaveAttribute('open', '');
    await expect(trace.locator('> summary')).toContainText(/1 steps/);
    await expect(trace.locator('> summary > .st.is-done')).toBeVisible();
    await expect(card.locator('.ldh-chat-result-block table')).toContainText('Seeded alpha');
    await expect(card.locator('.ldh-chat-result-block table')).toContainText('Seeded beta');
    // the trace's row folds out the stored plan's XML
    await trace.locator('> summary').click();
    const step = card.locator('.ldh-chat-step.is-done').first();
    await step.locator('summary').click();
    await expect(step.locator('pre')).toContainText(WA);

    // the block ends in its own composer
    await expect(composer(chat)).toBeEnabled();

    // a follow-up is sent with the stored turn as its history: the question, the plan it became and its rows
    await composer(chat).fill('And how many are there?');
    await composer(chat).press('Enter');
    await expect(cards(chat).last().locator('.ldh-chat-answer')).toHaveText(DECLINED, { timeout: 30_000 });
    expect(requests).toHaveLength(1);
    expect(requests[0].history.map(turn => turn.question)).toEqual([SEEDED_QUESTION]);
    expect(requests[0].history[0].plan).toContain('SELECT');
    expect(requests[0].history[0].result).toContain('Seeded alpha');

    // and the new turn is written to the chat as its second member: the question, not the service's words
    await expect(cards(chat).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });
    await expect.poll(() => stored(scratch.container), { timeout: 30_000 }).toContain('And how many are there?');
    expect(await stored(scratch.container)).not.toContain(DECLINED);

    // leave the page and come back: the conversation is there, both turns, and it continues
    await goto(page, endUserBase);
    await page.goBack();
    const back = chatOf(page, chatUri);
    await expect(back.locator('.ldh-chat-turn')).toHaveText([SEEDED_QUESTION, 'And how many are there?'], { timeout: 30_000 });
    await expect(cards(back).first().locator('.ldh-chat-answer')).toHaveText(SEEDED_ANSWER);
    await expect(cards(back).last().locator('.ldh-chat-answer')).toHaveCount(0);
    await expect(composer(back)).toBeEnabled();
});

test('a step shows the value it resolved to, and the operation around it shows the call resolved', { tag: '@owner' }, async ({ page }) => {
    // a SELECT whose query a SPARQLString wrote, and the step reports carrying what it wrote
    const chat = `${scratch.container}#resolved-chat`;
    const turn = `${scratch.container}#resolved-turn-1`;
    const generated = 'SELECT ?title WHERE { GRAPH ?g { ?s <http://purl.org/dc/terms/title> ?title } }';
    await ldh(['add', 'object-block', '--title', 'resolved block', '--uri', '#resolved-block', '--value', chat, scratch.container]);
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Lists the titles</wa:summary><SELECT xmlns="${WA}"><endpoint>${endUserBase}sparql</endpoint><query><sparql-string><endpoint>${endUserBase}sparql</endpoint><question>Which titles are there?</question></sparql-string></query></SELECT></wa:plan>`;
    const escaped = generated.replace(/</g, '&lt;').replace(/>/g, '&gt;');
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="900"/><wa:step operation="wa:sparql-string" depth="1" outcome="complete" elapsed="800"><wa:value>${escaped}</wa:value></wa:step></wa:steps></wa:execution>`;
    await ldh(['post', '--content-type', 'text/turtle', scratch.container], { stdin: `@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .
@prefix ldh: <https://w3id.org/atomgraph/linkeddatahub#> .
<${chat}> a ldh:Chat ; rdf:_1 <${turn}> .
<${turn}> a ldh:ChatTurn ; ldh:question "Which titles are there?" ; ldh:outcome "executed" ;
    ldh:plan """${plan}"""^^rdf:XMLLiteral ;
    ldh:execution """${execution}"""^^rdf:XMLLiteral .
` });
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await card.locator('details.ldh-chat-trace > summary').click();
    const [select, sparqlString] = [card.locator('.ldh-chat-step').nth(0), card.locator('.ldh-chat-step').nth(1)];
    await expect(select.locator('.op')).toHaveText('SELECT');
    await expect(sparqlString.locator('.op')).toHaveText('sparql-string');

    // the SELECT as it ran: the query it executed where the call was
    await select.locator('> summary').click();
    // (as XML, so the query's angle brackets are escaped), declaring no namespace the plan did not use
    await expect(select.locator('> .ac-codefield pre')).toContainText(escaped);
    await expect(select.locator('> .ac-codefield pre')).not.toContainText('sparql-string');
    await expect(select.locator('> .ac-codefield pre')).not.toContainText('xmlns:j.');

    // the SPARQLString as written, and what it resolved to
    await sparqlString.locator('> summary').click();
    await expect(sparqlString.locator('> .ac-codefield pre').first()).toContainText('<question>Which titles are there?</question>');
    await expect(sparqlString.locator('> .ldh-chat-plan-meta')).toHaveText(/\S/);
    await expect(sparqlString.locator('> .ac-codefield pre').last()).toHaveText(generated);
});

test('a plan that shows a grid draws its graph as cards with their images, also from the store', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // the plan service answered by the spec: a CONSTRUCT shown as a grid, and its graph of two depicted resources
    const AC = 'https://w3id.org/atomgraph/client#';
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Shows two presidents with their portraits.</wa:summary><wa:present xmlns:ac="${AC}" ac:mode="${AC}GridMode"/><wa:operations><wa:operation name="wa:CONSTRUCT"/></wa:operations><CONSTRUCT xmlns="${WA}"><endpoint>https://query.wikidata.org/sparql</endpoint><query>CONSTRUCT { ?p &lt;http://xmlns.com/foaf/0.1/depiction&gt; ?image } WHERE { ?p &lt;http://www.wikidata.org/prop/direct/P18&gt; ?image } LIMIT 2</query></CONSTRUCT></wa:plan>`;
    const people = [['Q76', 'Barack Obama'], ['Q207', 'George W. Bush']];
    const graph = `<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:rdfs="http://www.w3.org/2000/01/rdf-schema#" xmlns:foaf="http://xmlns.com/foaf/0.1/">${people.map(([q, name]) =>
        `<rdf:Description rdf:about="http://www.wikidata.org/entity/${q}"><rdfs:label>${name}</rdfs:label><foaf:depiction rdf:resource="https://images.example/${q}.svg"/></rdf:Description>`).join('')}</rdf:RDF>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>grid</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:CONSTRUCT" depth="0" outcome="complete" elapsed="300"/></wa:steps><wa:result>${graph}</wa:result></wa:execution>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>grid</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/grid\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Two presidents, with their portraits.</p></div></wa:answer>` }));
    await page.route(/^https:\/\/images\.example\//, route => route.fulfill({ status: 200, contentType: 'image/svg+xml', body: '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>' }));
    // the cards' labels: the view's metadata lookups against Wikidata, answered empty
    await page.route(/query\.wikidata\.org/, route => route.fulfill({ status: 200, contentType: 'application/rdf+xml', body: '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"/>' }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Show the latest presidents with images');
    await composer(chatOf(page, chatUri)).press('Enter');

    const grid = card => card.locator(`.ldh-chat-result-block[data-mode="${AC}GridMode"] ul.ldh-grid-block`);
    const assertCards = async card => {
        await expect(grid(card).locator('a.card')).toHaveCount(2, { timeout: 30_000 });
        for (const [q, name] of people)
            await expect(grid(card).locator(`a.card[title="http://www.wikidata.org/entity/${q}"] .img img`)).toHaveAttribute('src', `https://images.example/${q}.svg`);
        await expect(card.locator('.ldh-chat-result-block .ldh-block-head .ttl')).toHaveText(/\S/);
    };
    await assertCards(cards(chatOf(page, chatUri)).last());
    await expect(cards(chatOf(page, chatUri)).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });

    // stored with its plan, the hint included, and without its graph: replayed, the turn draws the same grid again
    await page.route(/\/webalgebra\/replays$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>grid</wa:id></wa:execution>` }));
    await page.reload();
    await expect(cards(chatOf(page, chatUri)).last().locator('.ldh-chat-result-block')).toHaveCount(0, { timeout: 30_000 });
    await cards(chatOf(page, chatUri)).last().locator('.ldh-chat-replay').click();
    await assertCards(cards(chatOf(page, chatUri)).last());
});

// A Web-Algebra server that names a graph in the envelope (<wa:graph media-type="..."/>) instead of inlining it gives
// it from the same result URL by Accept: the card asks for it as RDF/XML once and draws it as it draws an inlined one.
// A server that names a graph it does not give as RDF/XML (406) leaves the card ended, without the graph's rows
for (const given of ['as RDF/XML', 'not at all'])
test(`a graph the envelope names is fetched from the result by Accept and drawn as an inlined one (given ${given})`, { tag: '@owner' }, async ({ page, allowNoise }) => {
    await requireAssistant();
    allowNoise.push({ pattern: /^HTTP 406: .*\/webalgebra\/named\/result$/, reason: 'a server that names a graph it does not give as RDF/XML answers 406' });
    const AC = 'https://w3id.org/atomgraph/client#';
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Shows two presidents with their portraits.</wa:summary><wa:present xmlns:ac="${AC}" ac:mode="${AC}GridMode"/><wa:operations><wa:operation name="wa:CONSTRUCT"/></wa:operations><CONSTRUCT xmlns="${WA}"><endpoint>https://query.wikidata.org/sparql</endpoint><query>CONSTRUCT { ?p &lt;http://xmlns.com/foaf/0.1/depiction&gt; ?image } WHERE { ?p &lt;http://www.wikidata.org/prop/direct/P18&gt; ?image } LIMIT 2</query></CONSTRUCT></wa:plan>`;
    const people = [['Q76', 'Barack Obama'], ['Q207', 'George W. Bush']];
    const graph = `<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:rdfs="http://www.w3.org/2000/01/rdf-schema#" xmlns:foaf="http://xmlns.com/foaf/0.1/">${people.map(([q, name]) =>
        `<rdf:Description rdf:about="http://www.wikidata.org/entity/${q}"><rdfs:label>${name}</rdfs:label><foaf:depiction rdf:resource="https://images.example/${q}.svg"/></rdf:Description>`).join('')}</rdf:RDF>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>named</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:CONSTRUCT" depth="0" outcome="complete" elapsed="300"/></wa:steps><wa:result><wa:graph triples="${people.length * 2}" media-type="application/rdf+xml"/></wa:result></wa:execution>`;
    const accepted = [];
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>named</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/named\/result$/, route => {
        const accept = route.request().headers()['accept'] ?? '';
        accepted.push(accept);
        if (!accept.startsWith('application/rdf+xml')) return route.fulfill({ status: 200, contentType: 'application/xml', body: execution });
        return given === 'as RDF/XML'
            ? route.fulfill({ status: 200, contentType: 'application/rdf+xml', body: graph })
            : route.fulfill({ status: 406, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:status>error</wa:status><wa:message>Not acceptable</wa:message></wa:execution>` });
    });
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Two presidents, with their portraits.</p></div></wa:answer>` }));
    await page.route(/^https:\/\/images\.example\//, route => route.fulfill({ status: 200, contentType: 'image/svg+xml', body: '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>' }));
    await page.route(/query\.wikidata\.org/, route => route.fulfill({ status: 200, contentType: 'application/rdf+xml', body: '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"/>' }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Show the latest presidents with images');
    await composer(chatOf(page, chatUri)).press('Enter');

    const card = cards(chatOf(page, chatUri)).last();
    // the card ends either way: its outcome is set once the execution has ended
    await expect(card).toHaveAttribute('data-outcome', /\S/, { timeout: 30_000 });
    const grid = card.locator(`.ldh-chat-result-block[data-mode="${AC}GridMode"] ul.ldh-grid-block a.card`);
    if (given === 'as RDF/XML') {
        await expect(grid).toHaveCount(2, { timeout: 30_000 });
        for (const [q] of people)
            await expect(card.locator(`.ldh-chat-result-block a.card[title="http://www.wikidata.org/entity/${q}"] .img img`)).toHaveAttribute('src', `https://images.example/${q}.svg`);
    }
    else await expect(grid).toHaveCount(0);
    // asked for as RDF/XML once, after the envelope named it
    expect(accepted.filter(accept => accept.startsWith('application/rdf+xml'))).toHaveLength(1);
});

test('a plan the service kept from an earlier question says it was approved, and when', { tag: '@owner' }, async ({ page }) => {
    const chatUri = await seedChat(scratch.container, 'kept');
    // the plan service answers with a plan a person approved earlier: the operation, then its wa:kept mark
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Lists the titles</wa:summary><wa:operations><wa:operation name="wa:SELECT"/></wa:operations><SELECT xmlns="${WA}"><endpoint>${endUserBase}sparql</endpoint><query>SELECT ?title WHERE { GRAPH ?g { ?s &lt;http://purl.org/dc/terms/title&gt; ?title } } LIMIT 2</query></SELECT><wa:kept turn="${scratch.container}#earlier-turn" accepted="2026-12-17T10:00:00Z"/></wa:plan>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>kept</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="50"/></wa:steps><wa:result><sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="title"/></head><results/></sparql></wa:result></wa:execution>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>kept</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/kept\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>None.</p></div></wa:answer>` }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    const chat = chatOf(page, chatUri);
    await expect(chat.locator('.ldh-chat-turn')).toHaveCount(1, { timeout: 30_000 });
    await composer(chat).fill('Which titles are there?');
    await composer(chat).press('Enter');

    const card = cards(chat).last();
    await expect(card.locator('.ldh-chat-kept')).toContainText('A kept question, approved', { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-kept time')).toHaveAttribute('datetime', '2026-12-17T10:00:00Z');
});

test('a plan that shows a timeline draws each row as a span, the one still under way included', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    const AC = 'https://w3id.org/atomgraph/client#';
    const LDH = 'https://w3id.org/atomgraph/linkeddatahub#';
    const XSD = 'http://www.w3.org/2001/XMLSchema#';
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Shows the latest presidents' terms.</wa:summary><wa:present xmlns:ac="${AC}" xmlns:ldh="${LDH}" ac:mode="${AC}ChartMode" ldh:chartType="${AC}Timeline" ldh:categoryVarName="name" ldh:seriesVarName="start until"/><wa:operations><wa:operation name="wa:SELECT"/></wa:operations><SELECT xmlns="${WA}"><endpoint>https://query.wikidata.org/sparql</endpoint><query>SELECT ?name ?start (COALESCE(?end, NOW()) AS ?until) WHERE { ?p &lt;http://example.org/name&gt; ?name ; &lt;http://example.org/start&gt; ?start . OPTIONAL { ?p &lt;http://example.org/end&gt; ?end } } ORDER BY ?start</query></SELECT></wa:plan>`;
    // the last term has no end of its own: COALESCE gave it the time of the query
    const terms = [['Barack Obama', '2009-01-20T00:00:00Z', '2017-01-20T00:00:00Z'], ['Joe Biden', '2021-01-20T00:00:00Z', '2025-01-20T00:00:00Z'], ['Donald Trump', '2025-01-20T00:00:00Z', '2026-10-04T12:00:00.000Z']];
    const literal = value => `<literal datatype="${XSD}dateTime">${value}</literal>`;
    const rows = terms.map(([name, start, until]) => `<result><binding name="name"><literal xml:lang="en">${name}</literal></binding><binding name="start">${literal(start)}</binding><binding name="until">${literal(until)}</binding></result>`).join('');
    const results = `<sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="name"/><variable name="start"/><variable name="until"/></head><results>${rows}</results></sparql>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>timeline</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="300"/></wa:steps><wa:result>${results}</wa:result></wa:execution>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>timeline</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/timeline\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Three terms.</p></div></wa:answer>` }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Who were the latest presidents, and when?');
    await composer(chatOf(page, chatUri)).press('Enter');

    // a chart well, and in its canvas Google's timeline: one labelled row per term, each with its bar
    const card = cards(chatOf(page, chatUri)).last();
    const canvas = card.locator(`.ldh-chat-result-block[data-mode="${AC}ChartMode"] .chart-canvas`);
    await expect(canvas.locator('svg')).toBeVisible({ timeout: 30_000 });
    for (const [name] of terms) await expect(canvas.locator('svg text', { hasText: name })).toHaveCount(1);
    await expect(canvas.locator('svg rect[stroke]')).not.toHaveCount(0);
});

test('an answer is XHTML: its list and links are drawn, anything else is not, and it is not stored', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // the plan service answered by the spec: a SELECT that returned two customers, and an answer that lists them -
    // with what a model must not get into the page: a script, an attribute, an element outside the answer's, a
    // javascript: link and an element left empty
    const customers = [['https://example.org/customers/SAVEA/#this', 'Save-a-lot Markets', '17'], ['https://example.org/customers/ERNSH/#this', 'Ernst Handel', '15']];
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Finds the customers with the most orders.</wa:summary><wa:operations><wa:operation name="wa:SELECT"/></wa:operations><SELECT xmlns="${WA}"><endpoint>${endUserBase}sparql</endpoint><query>SELECT ?customer ?orders WHERE { ?customer ?p ?orders } LIMIT 2</query></SELECT></wa:plan>`;
    const rows = customers.map(([uri, , orders]) => `<result><binding name="customer"><uri>${uri}</uri></binding><binding name="orders"><literal>${orders}</literal></binding></result>`).join('');
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>answer</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="300"/></wa:steps><wa:result><sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="customer"/><variable name="orders"/></head><results>${rows}</results></sparql></wa:result></wa:execution>`;
    const items = customers.map(([uri, name, orders]) => `<li><a href="${uri}">${name}</a>: <strong>${orders}</strong> orders</li>`).join('');
    const answer = `<div xmlns="${XHTML}"><p class="lead" onclick="alert(1)">The customers with the most orders:<script>alert(2)</script></p><ol>${items}<li><span>Also</span> <a href="javascript:alert(3)">this</a><em></em></li></ol></div>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>answer</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/answer\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}">${answer}</wa:answer>` }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Which customers ordered the most?');
    await composer(chatOf(page, chatUri)).press('Enter');

    // the answer first on the card: a paragraph and an ordered list, each customer a link, the hostile parts gone
    const assertAnswer = async card => {
        const drawn = card.locator('> .ldh-chat-answer');
        await expect(drawn).toBeVisible({ timeout: 30_000 });
        await expect(drawn.locator('> p')).toHaveText('The customers with the most orders:');
        await expect(drawn.locator('> ol > li')).toHaveCount(3);
        for (const [uri, name] of customers) await expect(drawn.locator(`a[href="${uri}"]`)).toHaveText(name);
        await expect(drawn.locator('strong')).toHaveText(['17', '15']);
        await expect(drawn.locator('script, span, em, [onclick], [class]:not(.ldh-chat-answer)')).toHaveCount(0);
        await expect(drawn.locator('a')).toHaveCount(2);
        await expect(drawn.locator('> ol > li').last()).toHaveText('Also this');
    };
    await assertAnswer(cards(chatOf(page, chatUri)).last());
    await expect(cards(chatOf(page, chatUri)).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });

    // the turn is stored without it: the answer is the asker's, read off their own result
    expect(await stored(scratch.container)).not.toContain('https://w3id.org/atomgraph/linkeddatahub#answer');
    expect(await stored(scratch.container)).not.toContain('The customers with the most orders');
});

test('a question asked before the page has read its document waits for it, and the plan request carries the dataspace\'s ontology', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    const requests = await declinePlans(page);
    // the page's own read of the document is held: its response is what names the dataspace's ontology, and a reader who
    // types fast, or a script, asks before it has arrived. Only the first read is held - the chat's first question reads
    // the document again to write itself into it
    let release, reads = 0;
    const held = new Promise(resolve => { release = resolve; });
    await page.route(url => url.href.split('?')[0] === scratch.container, async route => {
        const request = route.request();
        if (request.method() === 'GET' && (request.headers()['accept'] ?? '').includes('application/rdf+xml') && reads++ === 0) await held;
        await route.continue();
    });

    await page.goto(inMode(scratch.container, CONTENT_MODE), { waitUntil: 'domcontentloaded' });
    await hydrated(page);
    await button(page).click();
    const chat = chatOf(page, await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat'));
    await composer(chat).fill('Which documents are here?');
    await composer(chat).press('Enter');

    // nothing goes to the plan service while the document is still on its way
    await page.waitForTimeout(1_500);
    expect(requests).toHaveLength(0);

    release();
    await expect.poll(() => requests.length, { timeout: 30_000 }).toBe(1);
    expect(requests[0].ontology).toBe(`${endUserBase}ns#`);
    expect(requests[0].question).toBe('Which documents are here?');
});

test('a value the service did not find in the result is underlined and explained, and the request names the execution', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // the plan service answered by the spec: a SELECT that returned one row with 14, and an answer that says 15 - which
    // the service has marked, as it marks a number or a date it looked up in the result and did not find there
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Counts the customers.</wa:summary><wa:operations><wa:operation name="wa:SELECT"/></wa:operations><SELECT xmlns="${WA}"><endpoint>${endUserBase}sparql</endpoint><query>SELECT (COUNT(*) AS ?customers) WHERE { ?customer ?p ?o }</query></SELECT></wa:plan>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>marked</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="300"/></wa:steps><wa:result><sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="customers"/></head><results><result><binding name="customers"><literal>14</literal></binding></result></results></sparql></wa:result></wa:execution>`;
    const answer = `<div xmlns="${XHTML}"><p>There are <mark>15</mark> customers.</p></div>`;
    let asked;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>marked</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/marked\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => {
        asked = route.request().postDataJSON();
        return route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}" checked="result" rows="1" unmatched="1">${answer}</wa:answer>` });
    });

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('How many customers are there?');
    await composer(chatOf(page, chatUri)).press('Enter');

    // the marked value where the answer has it, and one line after the answer saying what the marking means
    const assertAnswer = async card => {
        const drawn = card.locator('> .ldh-chat-answer');
        await expect(drawn).toBeVisible({ timeout: 30_000 });
        await expect(drawn.locator('> p').first()).toHaveText('There are 15 customers.');
        await expect(drawn.locator('mark')).toHaveText(['15']);
        await expect(drawn.locator('> p.ldh-chat-answer-note')).toHaveCount(1);
        await expect(drawn.locator('> p.ldh-chat-answer-note')).not.toBeEmpty();
    };
    await assertAnswer(cards(chatOf(page, chatUri)).last());
    await expect(cards(chatOf(page, chatUri)).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });

    // the service was told which execution the answer is of, beside the rows it was sent
    expect(asked.execution).toBe('marked');
    expect(asked.rows).toEqual([{ customers: '14' }]);

    // the answer, its mark included, is not stored
    expect(await stored(scratch.container)).not.toContain('There are');
});

test('a plan that shows a map or a 3D graph draws its canvas, both on one page, and again when replayed', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // the plan service answered by the spec: two CONSTRUCTs, the first shown as a map, the second as a graph
    const AC = 'https://w3id.org/atomgraph/client#';
    const construct = `<CONSTRUCT xmlns="${WA}"><endpoint>https://query.wikidata.org/sparql</endpoint><query>CONSTRUCT { ?s ?p ?o } WHERE { ?s ?p ?o } LIMIT 2</query></CONSTRUCT>`;
    const plans = [
        ['map', `<wa:plan xmlns:wa="${WA}"><wa:summary>Shows two capitals on a map.</wa:summary><wa:present xmlns:ac="${AC}" ac:mode="${AC}MapMode"/><wa:operations><wa:operation name="wa:CONSTRUCT"/></wa:operations>${construct}</wa:plan>`],
        ['graph', `<wa:plan xmlns:wa="${WA}"><wa:summary>Shows how two capitals connect.</wa:summary><wa:present xmlns:ac="${AC}" ac:mode="${AC}GraphMode"/><wa:operations><wa:operation name="wa:CONSTRUCT"/></wa:operations>${construct}</wa:plan>`],
    ];
    const capitals = [['Q1748', 'Copenhagen', 55.6761, 12.5683], ['Q216', 'Vilnius', 54.6872, 25.2797]];
    const rdf = body => `<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:rdfs="http://www.w3.org/2000/01/rdf-schema#" xmlns:geo="http://www.w3.org/2003/01/geo/wgs84_pos#" xmlns:schema="https://schema.org/">${body}</rdf:RDF>`;
    const graphs = {
        map: rdf(capitals.map(([q, name, lat, long]) => `<rdf:Description rdf:about="http://www.wikidata.org/entity/${q}"><rdfs:label>${name}</rdfs:label><geo:lat rdf:datatype="http://www.w3.org/2001/XMLSchema#double">${lat}</geo:lat><geo:long rdf:datatype="http://www.w3.org/2001/XMLSchema#double">${long}</geo:long></rdf:Description>`).join('')),
        graph: rdf(`<rdf:Description rdf:about="http://www.wikidata.org/entity/Q1748"><rdfs:label>Copenhagen</rdfs:label><schema:isPartOf rdf:resource="http://www.wikidata.org/entity/Q216"/></rdf:Description><rdf:Description rdf:about="http://www.wikidata.org/entity/Q216"><rdfs:label>Vilnius</rdfs:label></rdf:Description>`),
    };
    let asked = 0, executed = 0;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plans[asked++][1] }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>${plans[executed++][0]}</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/(map|graph)\/result$/, route => {
        const id = route.request().url().match(/\/webalgebra\/(map|graph)\/result$/)[1];
        route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>${id}</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:CONSTRUCT" depth="0" outcome="complete" elapsed="300"/></wa:steps><wa:result>${graphs[id]}</wa:result></wa:execution>` });
    });
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Two capitals.</p></div></wa:answer>` }));
    // the map's tiles, answered blank: what is drawn is the map, not the tile server's availability
    await page.route(/tile\.openstreetmap\.org/, route => route.fulfill({ status: 200, contentType: 'image/png', body: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=', 'base64') }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    const chat = () => chatOf(page, chatUri);

    // each drawn on its own canvas in its well, headed with its mode's name, the canvases named apart
    const well = mode => chat().locator(`.ldh-chat-result-block[data-mode="${AC}${mode}"]`);
    const assertCanvases = async () => {
        await expect(well('MapMode').locator('.map-canvas .ol-viewport')).toBeVisible({ timeout: 30_000 });
        await expect(well('GraphMode').locator('.graph-3d-canvas canvas').first()).toBeVisible({ timeout: 30_000 });
        await expect(well('MapMode').locator('.ldh-block-head .ttl')).toHaveText('Map');
        await expect(well('GraphMode').locator('.ldh-block-head .ttl')).toHaveText('Graph');
        const ids = [await well('MapMode').locator('.map-canvas').getAttribute('id'), await well('GraphMode').locator('.graph-3d-canvas').getAttribute('id')];
        expect(ids[0]).not.toBe(ids[1]);
    };

    await composer(chat()).fill('Where are Copenhagen and Vilnius?');
    await composer(chat()).press('Enter');
    await expect(well('MapMode').locator('.map-canvas .ol-viewport')).toBeVisible({ timeout: 30_000 });
    await expect(cards(chat()).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });
    await expect(composer(chat())).toBeEnabled();
    await composer(chat()).fill('How are they connected?');
    await composer(chat()).press('Enter');
    await assertCanvases();
    await expect(cards(chat()).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });

    // stored with their plans, the hints included, and without their graphs: replayed, the turns draw both canvases
    // again. The two plans run the same operation, so the replay route answers them in the order they are replayed
    let replayed = 0;
    await page.route(/\/webalgebra\/replays$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>${plans[replayed++][0]}</wa:id></wa:execution>` }));
    await page.reload();
    await expect(chat().locator('.ldh-chat-replay')).toHaveCount(2, { timeout: 30_000 });
    await cards(chat()).first().locator('.ldh-chat-replay').click();
    await expect(well('MapMode').locator('.map-canvas .ol-viewport')).toBeVisible({ timeout: 30_000 });
    await cards(chat()).last().locator('.ldh-chat-replay').click();
    await assertCanvases();
});

test('two chat blocks on one page are independent, and the first question writes a new one', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    const seeded = await seedChat(scratch.container);
    const requests = await declinePlans(page);
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await expect(chatOf(page, seeded).locator('.ldh-chat-turn')).toHaveCount(1, { timeout: 30_000 });

    await button(page).click();
    // addressed by its chat: the draft's class goes once the first question writes it
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    const chat = chatOf(page, chatUri);
    await composer(chat).fill('A question for the new chat');
    await composer(chat).press('Enter');

    // the turn lands in the block it was asked in, and only there
    await expect(cards(chat).last().locator('.ldh-chat-answer')).toHaveText(DECLINED, { timeout: 30_000 });
    await expect(chat.locator('.ldh-chat-turn')).toHaveText(['A question for the new chat']);
    await expect(chatOf(page, seeded).locator('.ldh-chat-turn')).toHaveText([SEEDED_QUESTION]);
    // with a history of its own, which is none
    expect(requests).toHaveLength(1);
    expect(requests[0].history).toEqual([]);

    // asking made the block the document's: written, a member of the document, no longer closable as a draft
    const block = content(page).locator('> .ldh-block-row').filter({ has: chatOf(page, chatUri) });
    await expect(block).toHaveAttribute('about', /#block-/);
    await expect(block).not.toHaveClass(/ldh-chat-ephemeral/);
    await expect(block.locator('.ldh-chat-close')).toHaveCount(0);
    await expect.poll(() => stored(scratch.container), { timeout: 30_000 }).toContain('A question for the new chat');

    // drawn again from the store, the page has both conversations, each with its own turns and composer
    await page.reload();
    await expect(chatOf(page, chatUri).locator('.ldh-chat-turn')).toHaveText(['A question for the new chat'], { timeout: 30_000 });
    await expect(chatOf(page, seeded).locator('.ldh-chat-turn')).toHaveText([SEEDED_QUESTION]);
    await expect(page.locator('.ldh-chat > form.ldh-chat-composer')).toHaveCount(2);
});

// A turn as it is stored now: the question, the plan, who asked and when, and the facts of the run - how many rows, the
// result's digest, how it went, the documents it wrote - and no rows and no answer. Seeded by one POST of the chat, the
// object block that places it and its turn; `extra` is Turtle about the turn
const LDH_NS = 'https://w3id.org/atomgraph/linkeddatahub#';
const SELECT_PLAN = `<wa:plan xmlns:wa="${WA}"><wa:summary>Lists the titles</wa:summary><wa:operations><wa:operation name="wa:SELECT"/></wa:operations><SELECT xmlns="${WA}"><endpoint>${endUserBase}sparql</endpoint><query>SELECT ?title WHERE { GRAPH ?g { ?s &lt;http://purl.org/dc/terms/title&gt; ?title } } LIMIT 2</query></SELECT></wa:plan>`;
const TWO_TITLES = `<sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="title"/></head><results><result><binding name="title"><literal>Replayed alpha</literal></binding></result><result><binding name="title"><literal>Replayed beta</literal></binding></result></results></sparql>`;
async function seedFactsTurn(doc, { name = 'facts', plan = SELECT_PLAN, extra = '' } = {}) {
    const chat = `${doc}#${name}-chat`;
    const turn = `${doc}#${name}-turn-1`;
    await ldh(['add', 'object-block', '--title', `${name} block`, '--uri', `#${name}-block`, '--value', chat, doc]);
    await ldh(['post', '--content-type', 'text/turtle', doc], { stdin: `@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .
@prefix ldh: <${LDH_NS}> .
@prefix dct: <http://purl.org/dc/terms/> .
@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .
<${chat}> a ldh:Chat ; dct:title "Facts chat" ; rdf:_1 <${turn}> .
<${turn}> a ldh:ChatTurn ;
    ldh:question "${SEEDED_QUESTION}" ;
    ldh:plan """${plan}"""^^rdf:XMLLiteral ;
    dct:created "2026-12-01T10:00:00Z"^^xsd:dateTime ;
    dct:creator <https://example.org/agents/asker#this> ;
    ${extra}
    ldh:outcome "2 rows" .
` });
    return { chat, turn };
}

// every request the page sends to the plan service, by its path under /webalgebra
function watchPlanService(page) {
    const sent = [];
    page.on('request', request => {
        const path = new URL(request.url()).pathname;
        if (path === '/webalgebra' || path.startsWith('/webalgebra/')) sent.push({ method: request.method(), path });
    });
    return sent;
}

test('a turn the page writes holds the question, the plan and the facts of the run, and no rows and no answer', { tag: '@owner' }, async ({ page }) => {
    // a chat on the page, continued: its next turn is a SELECT that runs on arrival, and the plan service, answered by
    // the spec, states the whole result's size and digest with it. Its turns route is the default 404, so the page
    // writes the turn itself
    const chatUri = await seedChat(scratch.container);
    const plan = SELECT_PLAN.replace('Lists the titles', 'Lists two titles');
    const execution = `<wa:execution xmlns:wa="${WA}" rows="2" digest="digest-of-two"><wa:id>facts</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="100"/></wa:steps><wa:result>${TWO_TITLES}</wa:result></wa:execution>`;
    const turns = [];
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>facts</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/facts\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Two titles, answered.</p></div></wa:answer>` }));
    await page.route(TURNS, route => {
        turns.push(route.request().postDataJSON());
        return route.fulfill({ status: 404, contentType: 'text/plain', body: 'Not Found' });
    });
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    const chat = chatOf(page, chatUri);
    await composer(chat).fill('Which two titles are there?');
    await composer(chat).press('Enter');

    // the asker sees the rows and the answer, as before
    const card = cards(chat).last();
    await expect(card.locator('.ldh-chat-answer')).toHaveText('Two titles, answered.', { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-result-block table')).toContainText('Replayed alpha');
    await expect(card).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });

    // the plan service was offered the turn first: the chat, the page, the question, the plan, the execution and how it went
    expect(turns).toHaveLength(1);
    expect(turns[0]).toMatchObject({ chat: chatUri, document: scratch.container, question: 'Which two titles are there?', execution: 'facts', outcome: '2 rows' });
    expect(turns[0].plan).toContain('<wa:summary>Lists two titles</wa:summary>');
    expect(Object.keys(turns[0]).sort()).toEqual(['chat', 'document', 'execution', 'outcome', 'plan', 'question']);

    // and the page wrote what the service would have: the question, the plan, the facts; not the rows, not the answer
    const turnUri = await card.getAttribute('data-turn');
    const about = (await ldh(['get', '--accept', 'application/n-triples', scratch.container])).stdout.split('\n').filter(line => line.startsWith(`<${turnUri}> `));
    const has = predicate => about.some(line => line.includes(`<${predicate}>`));
    expect(has(`${LDH_NS}question`)).toBe(true);
    expect(has(`${LDH_NS}plan`)).toBe(true);
    expect(about.find(line => line.includes(`<${LDH_NS}resultCount>`))).toContain('"2"^^<http://www.w3.org/2001/XMLSchema#long>');
    expect(about.find(line => line.includes(`<${LDH_NS}resultDigest>`))).toContain('"digest-of-two"');
    expect(has('http://purl.org/dc/terms/created')).toBe(true);
    expect(has(`${LDH_NS}answer`)).toBe(false);
    expect(has(`${LDH_NS}execution`)).toBe(false);
    expect(about.join('\n')).not.toContain('Replayed alpha');
    expect(about.join('\n')).not.toContain('Two titles, answered.');
});

test('a turn the plan service writes is the service\'s write: the page writes none of it', { tag: '@owner' }, async ({ page }) => {
    // the plan service, played by the spec, writes the turn into the page with the CLI, as it would on the asker's
    // behalf, and answers with the turn
    const chatUri = await seedChat(scratch.container);
    const turns = [];
    await declinePlans(page);
    await page.route(TURNS, async route => {
        const asked = route.request().postDataJSON();
        turns.push(asked);
        const turn = `${asked.document}#service-turn-${turns.length}`;
        await ldh(['post', '--content-type', 'text/turtle', asked.document], { stdin: `@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .
@prefix ldh: <${LDH_NS}> .
<${asked.chat}> rdf:_2 <${turn}> .
<${turn}> a ldh:ChatTurn ; ldh:question "${asked.question}" ; ldh:outcome "${asked.outcome}" .
` });
        await route.fulfill({ status: 201, contentType: 'application/xml', body: `<wa:turn xmlns:wa="${WA}" uri="${turn}"/>` });
    });
    // every RDF the page writes itself (queries are POSTed too, as SPARQL)
    const writes = [];
    page.on('request', request => { if (['POST', 'PUT', 'PATCH'].includes(request.method()) && (request.headers()['content-type'] ?? '').startsWith('application/rdf+xml')) writes.push(request.url()); });
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    const chat = chatOf(page, chatUri);
    await composer(chat).fill('A question whose turn the service writes');
    await composer(chat).press('Enter');

    await expect(cards(chat).last()).toHaveAttribute('data-turn', `${scratch.container}#service-turn-1`, { timeout: 30_000 });
    expect(turns).toHaveLength(1);
    expect(turns[0]).toMatchObject({ chat: chatUri, document: scratch.container, question: 'A question whose turn the service writes', outcome: 'declined' });
    expect(writes).toHaveLength(0);
});

test('opening a page with a stored turn runs nothing: it shows the question, the plan and when it was asked, and offers Replay', { tag: '@owner' }, async ({ page }) => {
    const { chat } = await seedFactsTurn(scratch.container, { extra: 'ldh:resultCount "2"^^xsd:long ; ldh:resultDigest "digest-of-two" ;' });
    const sent = watchPlanService(page);
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await expect(chatOf(page, chat).locator('.ldh-chat-turn')).toHaveText([SEEDED_QUESTION], { timeout: 30_000 });
    await expect(card.locator('> p').first()).toHaveText('Lists the titles');
    await expect(card.locator('.ldh-chat-asked time')).toHaveAttribute('datetime', '2026-12-01T10:00:00Z');
    await expect(card.locator('details.ldh-chat-trace > summary')).toContainText(/1 /);
    await expect(card.locator('.ldh-chat-replay')).toBeVisible();
    // the asker's rows and answer are not there, because they were never stored
    await expect(card.locator('.ldh-chat-result-block, .ldh-chat-answer')).toHaveCount(0);

    // and nothing went to the plan service, a replay least of all
    await page.waitForTimeout(1_500);
    expect(sent).toEqual([]);
});

test('Replay runs the plan as the reader, draws their result, says when it differs from when it was asked, and writes the answer only when asked', { tag: '@owner' }, async ({ page }) => {
    const { chat } = await seedFactsTurn(scratch.container, { extra: 'ldh:resultCount "12"^^xsd:long ; ldh:resultDigest "digest-when-asked" ;' });
    const execution = `<wa:execution xmlns:wa="${WA}" rows="15" digest="digest-now"><wa:id>replayed</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="100"/></wa:steps><wa:result>${TWO_TITLES}</wa:result></wa:execution>`;
    const replays = [], answers = [];
    await page.route(/\/webalgebra\/replays$/, route => {
        replays.push(route.request().postData());
        return route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>replayed</wa:id></wa:execution>` });
    });
    await page.route(/\/webalgebra\/replayed\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => {
        answers.push(route.request().postDataJSON());
        return route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Two titles now.</p></div></wa:answer>` });
    });
    const sent = watchPlanService(page);
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await card.locator('.ldh-chat-replay').click();

    // the plan went to the replay route, and the reader's own result is drawn
    await expect(card.locator('.ldh-chat-result-block table')).toContainText('Replayed alpha', { timeout: 30_000 });
    expect(replays).toHaveLength(1);
    expect(replays[0]).toContain('SELECT');
    await expect(card.locator('.ldh-chat-replay-changed')).toContainText(/12 rows when asked; 15 now|12 filas al preguntar; 15 ahora/);

    // no answer until it is asked for, and nothing of the replay is stored
    await expect(card.locator('.ldh-chat-answer')).toHaveCount(0);
    expect(answers).toHaveLength(0);
    await card.locator('.ldh-chat-write-answer').click();
    await expect(card.locator('> .ldh-chat-answer')).toHaveText('Two titles now.', { timeout: 30_000 });
    expect(answers).toHaveLength(1);
    expect(answers[0].execution).toBe('replayed');
    expect(sent.filter(({ path }) => path === '/webalgebra' || path === '/webalgebra/turns')).toEqual([]);
    expect(await stored(scratch.container)).not.toContain('Two titles now.');
});

test('a replay whose result is the one stored says nothing about it', { tag: '@owner' }, async ({ page }) => {
    const { chat } = await seedFactsTurn(scratch.container, { extra: 'ldh:resultCount "2"^^xsd:long ; ldh:resultDigest "digest-of-two" ;' });
    const execution = `<wa:execution xmlns:wa="${WA}" rows="2" digest="digest-of-two"><wa:id>same</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="100"/></wa:steps><wa:result>${TWO_TITLES}</wa:result></wa:execution>`;
    await page.route(/\/webalgebra\/replays$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>same</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/same\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await card.locator('.ldh-chat-replay').click();
    await expect(card.locator('.ldh-chat-result-block table')).toContainText('Replayed beta', { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-write-answer')).toBeVisible();
    await expect(card.locator('.ldh-chat-replay-changed')).toHaveCount(0);
});

test('a replay without a digest is compared by its row count alone', { tag: '@owner' }, async ({ page }) => {
    // a deployment without a key states no digest: a missing one is no change, and the counts are still compared
    const { chat } = await seedFactsTurn(scratch.container, { extra: 'ldh:resultCount "2"^^xsd:long ; ldh:resultDigest "hmac-sha256:digest-when-asked" ;' });
    const execution = rows => `<wa:execution xmlns:wa="${WA}" rows="${rows}"><wa:id>nodigest</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:SELECT" depth="0" outcome="complete" elapsed="100"/></wa:steps><wa:result>${TWO_TITLES}</wa:result></wa:execution>`;
    let rows = 2;
    await page.route(/\/webalgebra\/replays$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>nodigest</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/nodigest\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution(rows) }));
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await card.locator('.ldh-chat-replay').click();
    await expect(card.locator('.ldh-chat-write-answer')).toBeVisible({ timeout: 30_000 });
    await expect(card.locator('.ldh-chat-replay-changed')).toHaveCount(0);

    // another count says so, digest or not
    rows = 3;
    await page.reload();
    const again = cards(chatOf(page, chat)).first();
    await again.locator('.ldh-chat-replay').click();
    await expect(again.locator('.ldh-chat-replay-changed')).toContainText(/2 rows when asked; 3 now|2 filas al preguntar; 3 ahora/, { timeout: 30_000 });
});

// A plan service that answers with a reason of its own was reached, whatever the status: a 503 without a model key
// says the key is missing, any other reason says the service refused, and only an answer without a reason - a 502
// from the proxy in front of a service that is not running - says the service could not be reached. Answered by the
// spec, so it needs neither the assistant profile nor a model key
test('a plan the service refuses says it refused, the missing model key by name, and only a service not there is unreachable', { tag: '@owner' }, async ({ page, allowNoise }) => {
    const noKey = 'No model API key is configured: set OPENAI_API_KEY or ANTHROPIC_API_KEY, or OPENAI_API_KEY_FILE or ANTHROPIC_API_KEY_FILE to a file holding one';
    const other = 'The plan service is shutting down';
    const answers = [
        { status: 503, contentType: 'application/xml', body: `<wa:plan xmlns:wa="${WA}"><wa:message>${noKey}</wa:message></wa:plan>` },
        { status: 500, contentType: 'application/xml', body: `<wa:plan xmlns:wa="${WA}"><wa:message>${other}</wa:message></wa:plan>` },
        { status: 502, contentType: 'text/html', body: '<html><body>Bad Gateway</body></html>' }
    ];
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill(answers.shift()));
    allowNoise.push({ pattern: /^HTTP 50[023]: .*\/webalgebra\/plans$/, reason: 'the spec answers the plan service with its failures' });
    allowNoise.push({ pattern: /^console\.error: Failed to load resource: the server responded with a status of 50[023] /, reason: 'the browser logs them too' });
    const chatUri = await seedChat(scratch.container);
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    const chat = chatOf(page, chatUri);
    await expect(composer(chat)).toBeEnabled({ timeout: 30_000 });

    const ask = async question => {
        await composer(chat).fill(question);
        await composer(chat).press('Enter');
        const failure = cards(chat).last().locator('.ldh-failure');
        await expect(failure).toHaveCount(1, { timeout: 30_000 });
        await expect(composer(chat)).toBeEnabled();
        return failure;
    };

    const missing = await ask('Which titles are there?');
    await expect(missing).toContainText('The plan could not be written');
    await expect(missing).toContainText('no model key is configured on the server');
    await expect(missing).not.toContainText('could not be reached');
    await expect(missing.locator('details pre')).toContainText('HTTP 503');
    await expect(missing.locator('details pre')).toContainText(noKey);

    const refused = await ask('And how many?');
    await expect(refused).toContainText('refused the request');
    await expect(refused).not.toContainText('could not be reached');
    await expect(refused.locator('details pre')).toContainText('HTTP 500');
    await expect(refused.locator('details pre')).toContainText(other);

    const unreachable = await ask('And now?');
    await expect(unreachable).toContainText('could not be reached');
});

test('a replay the plan service refuses says why, in its own words',{ tag: '@owner' }, async ({ page }) => {
    // a plan the service does not run again ends failed before any step, with its reason
    const reason = 'A plan that asks the model is not replayed';
    const { chat } = await seedFactsTurn(scratch.container);
    await page.route(/\/webalgebra\/replays$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>refused</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/refused\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>refused</wa:id><wa:status>error</wa:status><wa:message>${reason}</wa:message></wa:execution>` }));
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await card.locator('.ldh-chat-replay').click();
    await expect(card.locator('.ldh-chat-replay-refused')).toHaveText(reason, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-result-block, .ldh-chat-write-answer')).toHaveCount(0);
});

test('a turn whose plan wrote is not offered Replay: it shows the documents it wrote', { tag: '@owner' }, async ({ page }) => {
    const written = `${scratch.container}written-by-the-plan/`;
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Writes one document.</wa:summary><wa:operations><wa:operation name="wa:PUT"/></wa:operations><PUT xmlns="${WA}"><url>${written}</url><graph/></PUT></wa:plan>`;
    const { chat } = await seedFactsTurn(scratch.container, { plan, extra: `<http://www.w3.org/ns/prov#generated> <${written}> ;` });
    const sent = watchPlanService(page);
    await goto(page, inMode(scratch.container, CONTENT_MODE));

    const card = cards(chatOf(page, chat)).first();
    await expect(card.locator('.ldh-chat-docs a.iri')).toHaveAttribute('href', written, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-replay')).toHaveCount(0);
    await expect(card.locator('.ldh-chat-execute')).toHaveCount(0);
    expect(sent).toEqual([]);
});

test('a reader who may not append sees the transcript and nothing to type into', async ({ page }, testInfo) => {
    test.skip(testInfo.project.name !== 'anonymous', 'the claim is about holding no certificate');
    const chatUri = await seedChat(scratch.container);
    const slug = `assistant-public-${randomUUID().slice(0, 8)}`;
    await ldh(['admin', 'create', 'authorization', '--label', 'Assistant spec public chat', '--slug', slug,
        '--agent-class', 'http://xmlns.com/foaf/0.1/Agent', '--to', scratch.container, '--read', adminBase]);
    scratch.authorization = `${adminBase}acl/authorizations/${slug}/`;

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    const chat = chatOf(page, chatUri);
    await expect(chat.locator('.ldh-chat-turn')).toHaveText([SEEDED_QUESTION], { timeout: 30_000 });
    await expect(chat.locator('.ldh-chat-answer')).toHaveText(SEEDED_ANSWER);
    await expect(chat.locator('form.ldh-chat-composer')).toHaveCount(0);
    await expect(page.locator('.ldh-chat-open')).toHaveCount(0);
});

test('a question becomes a plan that waits for Execute, and Cancel takes it away', { tag: '@owner' }, async ({ page, allowNoise }) => {
    await requireAssistant();
    test.setTimeout(120_000);
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chat = chatOf(page, await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat'));

    await askTheModel(page, chat, 'Create a child container titled Assistant test under this document', allowNoise);
    await expect(chat.locator('.ldh-chat-turn').last()).toHaveText('Create a child container titled Assistant test under this document');

    // Execute by default is on, and this plan writes - a write waits for Execute whatever the checkbox says
    const card = cards(chat).last();
    await expect(chat.locator('.ldh-chat-run input')).toBeChecked();
    await expect(card.locator('.ldh-chat-execute')).toBeVisible({ timeout: 90_000 });
    await expect(card.locator('.ldh-chat-cancel')).toBeVisible();
    await expect(card.locator('details.ldh-chat-trace')).toHaveAttribute('open', '');
    const first = card.locator('.ldh-chat-steps .ldh-chat-step.is-planned').first();
    await first.locator('summary').click();
    await expect(first.locator('pre')).toContainText(WA);
    await expect(composer(chat)).toBeEnabled();

    // the card keeps its own plan; nothing ran
    const id = await card.getAttribute('id');
    expect(await page.evaluate(id => !!window.LinkedDataHub.chat[id], id)).toBe(true);
    await expect(card.locator('.ldh-chat-step.is-done, .ldh-chat-step.is-failed, .ldh-chat-step.is-running')).toHaveCount(0);

    // Cancel takes the card and its plan away
    await card.locator('.ldh-chat-cancel').click();
    await expect(cards(chat)).toHaveCount(0);
    expect(await page.evaluate(id => id in window.LinkedDataHub.chat, id)).toBe(false);
});

test('Execute runs the plan, reports what it wrote, and the stored turn comes back with the block', { tag: '@owner' }, async ({ page, allowNoise }) => {
    await requireAssistant();
    test.setTimeout(240_000);
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    const chat = chatOf(page, chatUri);

    await askTheModel(page, chat, 'Create a child container titled Assistant run under this document', allowNoise);
    await expect(cards(chat).last().locator('.ldh-chat-execute')).toBeVisible({ timeout: 90_000 });
    await cards(chat).last().locator('.ldh-chat-execute').click();

    // the steps end one way or the other; this one wrote one document under this container
    const rows = cards(chat).last().locator('.ldh-chat-step');
    await expect(rows.first()).toHaveClass(/is-done|is-failed/, { timeout: 120_000 });
    await expect(cards(chat).last().locator('.ldh-chat-step.is-failed')).toHaveCount(0);
    const written = cards(chat).last().locator('.ldh-chat-docs a.iri');
    await expect(written).toHaveCount(1);
    const href = await written.getAttribute('href');
    scratch.written.push(href);
    expect(href.startsWith(scratch.container)).toBe(true);

    // once answered, the turn is stored and the page catches up with the write: the new child is listed, and the
    // chat block, drawn again from the store, holds the turn with the document it wrote, and no Replay - it would
    // write again
    await expect(page.locator(`.document-body a[href="${href}"]`).first()).toBeVisible({ timeout: 90_000 });
    const card = cards(chatOf(page, chatUri)).last();
    await expect(card).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-docs a.iri')).toHaveAttribute('href', href);
    await expect(card.locator('.ldh-chat-replay')).toHaveCount(0);
    await expect(card.locator('.ldh-chat-result-block')).toHaveCount(0);
    await expect(composer(chatOf(page, chatUri))).toBeEnabled();
});

test('a plan that adds a block to the page being read reloads the page with the block shown and scrolled to', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // the plan service and the executor answered by the spec; the executor's write is a real one, made with the
    // CLI, so the page that catches up reads a document that has the block
    const block = `${scratch.container}#added-block`;
    const plan = `<wa:plan xmlns:wa="${WA}" xmlns:waldh="${WALDH}"><wa:summary>Adds a block to this document.</wa:summary><wa:operations><wa:operation name="waldh:add-object-block"/></wa:operations><waldh:add-object-block xmlns:waldh="${WALDH}" xmlns="${WA}"><url>${scratch.container}</url><value>${endUserBase}</value><title>Added block</title></waldh:add-object-block></wa:plan>`;
    const execution = `<wa:execution xmlns:wa="${WA}" xmlns:waldh="${WALDH}"><wa:id>added</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="waldh:add-object-block" depth="0" outcome="complete" elapsed="200"/></wa:steps><wa:written><wa:document uri="${scratch.container}"/></wa:written></wa:execution>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, async route => {
        await ldh(['add', 'object-block', '--title', 'Added block', '--uri', '#added-block', '--value', endUserBase, scratch.container]);
        await route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>added</wa:id></wa:execution>` });
    });
    await page.route(/\/webalgebra\/added\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Added a block to this document.</p></div></wa:answer>` }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    const breadcrumb = page.locator('.ldh-pane.is-active .ldh-bc');
    await expect(breadcrumb).toContainText('Assistant spec');
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Add a block to this document');
    await composer(chatOf(page, chatUri)).press('Enter');
    const execute = cards(chatOf(page, chatUri)).last().locator('.ldh-chat-execute');
    await expect(execute).toBeVisible();
    await execute.click();

    // the page reloads with what the plan wrote: the same document, its breadcrumb included, the added block drawn
    // and brought into view, and the chat with the turn and the document it wrote
    const added = page.locator(`.ldh-pane.is-active .content-body [about="${block}"]`).first();
    await expect(added).toBeVisible({ timeout: 30_000 });
    await expect(added).toBeInViewport();
    await expect(breadcrumb).toContainText('Assistant spec');
    const card = cards(chatOf(page, chatUri)).last();
    await expect(card).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-docs a.iri')).toHaveAttribute('href', scratch.container);
    await expect(card.locator('.ldh-chat-replay')).toHaveCount(0);
});

test('a write reported with ?url alone, as an executor that applies the writes after the plan reports it, is listed, not drawn as a result', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // an executor with strict effects applies a plan's writes after evaluating it, so a write's value is the one row with
    // ?url, the status known only when the write is made (Web-Algebra's D1); the plan service and the executor are the spec's
    const written = `${scratch.container}stubbed-write/`;
    const plan = `<wa:plan xmlns:wa="${WA}"><wa:summary>Writes one document.</wa:summary><wa:operations><wa:operation name="wa:PUT"/></wa:operations><PUT xmlns="${WA}"><url>${written}</url><graph/></PUT></wa:plan>`;
    const report = `<sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="url"/></head><results><result><binding name="url"><uri>${written}</uri></binding></result></results></sparql>`;
    const execution = `<wa:execution xmlns:wa="${WA}"><wa:id>urlonly</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="wa:PUT" depth="0" outcome="complete" elapsed="50"/></wa:steps><wa:result>${report}</wa:result><wa:written><wa:document uri="${written}"/></wa:written></wa:execution>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>urlonly</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/urlonly\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Wrote one document.</p></div></wa:answer>` }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Write one document');
    await composer(chatOf(page, chatUri)).press('Enter');
    const execute = cards(chatOf(page, chatUri)).last().locator('.ldh-chat-execute');
    await expect(execute).toBeVisible();
    await execute.click();

    // the turn, stored and drawn again once the page has caught up with the write, lists the document
    const card = cards(chatOf(page, chatUri)).last();
    await expect(card).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-docs a.iri')).toHaveAttribute('href', written, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-result-block'), 'the write report is not a result to show').toHaveCount(0);
});

test('an upload reported with ?url and ?sha1 is listed, not drawn as a result', { tag: '@owner' }, async ({ page }) => {
    await requireAssistant();
    // waldh:AddFile with deferred writes: ?url is the uploaded file, known before the upload is made, ?sha1 its bytes' digest
    const file = `${scratch.container}uploads/0beec7b5ea3f0fdbc95d0dd47f3c5bc275da8a33`;
    const plan = `<wa:plan xmlns:wa="${WA}" xmlns:waldh="${WALDH}"><wa:summary>Uploads one file.</wa:summary><wa:operations><wa:operation name="waldh:add-file"/></wa:operations><PUT xmlns="${WA}"><url>${file}</url><graph/></PUT></wa:plan>`;
    const report = `<sparql xmlns="http://www.w3.org/2005/sparql-results#"><head><variable name="url"/><variable name="sha1"/></head><results><result><binding name="url"><uri>${file}</uri></binding><binding name="sha1"><literal>0beec7b5ea3f0fdbc95d0dd47f3c5bc275da8a33</literal></binding></result></results></sparql>`;
    const execution = `<wa:execution xmlns:wa="${WA}" xmlns:waldh="${WALDH}"><wa:id>upload</wa:id><wa:status>complete</wa:status><wa:steps><wa:step operation="waldh:add-file" depth="0" outcome="complete" elapsed="50"/></wa:steps><wa:result>${report}</wa:result><wa:written><wa:document uri="${scratch.container}"/></wa:written></wa:execution>`;
    await page.route(/\/webalgebra\/plans$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: plan }));
    await page.route(/\/webalgebra$/, route => route.fulfill({ status: 202, contentType: 'application/xml', body: `<wa:execution xmlns:wa="${WA}"><wa:id>upload</wa:id></wa:execution>` }));
    await page.route(/\/webalgebra\/upload\/result$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: execution }));
    await page.route(/\/webalgebra\/answers$/, route => route.fulfill({ status: 200, contentType: 'application/xml', body: `<wa:answer xmlns:wa="${WA}"><div xmlns="${XHTML}"><p>Uploaded one file.</p></div></wa:answer>` }));

    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    await composer(chatOf(page, chatUri)).fill('Upload one file');
    await composer(chatOf(page, chatUri)).press('Enter');
    const execute = cards(chatOf(page, chatUri)).last().locator('.ldh-chat-execute');
    await expect(execute).toBeVisible();
    await execute.click();

    const card = cards(chatOf(page, chatUri)).last();
    await expect(card).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-docs a.iri')).toHaveAttribute('href', scratch.container, { timeout: 30_000 });
    await expect(card.locator('.ldh-chat-result-block'), 'the upload report is not a result to show').toHaveCount(0);
});

test('a question is answered in words, with its result as a block in the card, and after a reload offers Replay', { tag: '@owner' }, async ({ page, allowNoise }) => {
    await requireAssistant();
    test.setTimeout(300_000);
    for (const title of ['Answer alpha', 'Answer beta'])
        scratch.written.push((await ldh(['create', 'item', '--container', scratch.container, '--title', title, '--slug', title.toLowerCase().replace(' ', '-')])).stdout);
    await goto(page, inMode(scratch.container, CONTENT_MODE));
    await button(page).click();
    const chatUri = await ephemeral(page).locator('.ldh-chat').getAttribute('data-chat');
    const chat = chatOf(page, chatUri);

    await askTheModel(page, chat, 'List the titles of the documents in this container', allowNoise);

    // a read-only plan runs on arrival; it ends in an answer, and its result sits in a well headed like a block
    await expect(cards(chat).last().locator('.ldh-chat-answer')).not.toBeEmpty({ timeout: 180_000 });
    await expect(cards(chat).last().locator('.ldh-chat-result-block').first()).toBeVisible();
    await expect(cards(chat).last()).toHaveAttribute('data-turn', /#turn-/, { timeout: 30_000 });

    // the same turn, drawn from the store: its question and plan, and Replay, which draws the result again
    await page.reload();
    const card = cards(chatOf(page, chatUri)).last();
    await expect(card.locator('.ldh-chat-replay')).toBeVisible({ timeout: 30_000 });
    await expect(card.locator('.ldh-chat-answer, .ldh-chat-result-block')).toHaveCount(0);
    await card.locator('.ldh-chat-replay').click();
    await expect(card.locator('.ldh-chat-result-block .ldh-block-head .ttl').first()).not.toBeEmpty({ timeout: 180_000 });
});
