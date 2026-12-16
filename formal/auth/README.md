# LinkedDataHub authentication model in Lean

A Lean 4 model of how LinkedDataHub establishes the agent a request is made by: the WebID filter with its cache and
`On-Behalf-Of` delegation, the ID token filters, and the OAuth callback's first login. It proves what each
guarantees and where each does not. It also models the other end of delegation: the credentials the Linked Data proxy
sends for a caller, hop by hop. The agent is the authorization decision's input, so this model builds on the
ACL model in [`../acl/`](../acl/), which it requires by path, and puts authentication in front of that model's answer.

The model is a specification. It is not extracted from the Java: each definition is transcribed from the code listed
in the mapping below, and when that code changes, the definition changes in the same commit.

## Building

```bash
cd formal/auth
lake build
```

Lean `v4.15.0` (pinned in `lean-toolchain`), core library only, with no Mathlib.

`lake build` builds the graph store and ACL models first. The `Formal` workflow builds every model on every push,
fails on a `sorry`, and on a pull request runs `tracks-code.sh`, which fails when a source listed under "Mapping to the
code" changes without a change in this directory. `web.xml` counts only through the three queries the mapping names.
Run it locally against the branch point:

```bash
formal/auth/tracks-code.sh origin/develop
```

## Files

| File | Contents |
|------|----------|
| `LdhAuth/Model.lean` | The certificate, the web and the WebID cache, the WebID filter, ID tokens and their filters, and the filter chain |
| `LdhAuth/Theorems.lean` | What the WebID filter and the ID token filters guarantee, and two counterexamples |
| `LdhAuth/Login.lean` | The OAuth callback's first login, and what it links an account to |
| `LdhAuth/Gate.lean` | The server's answer with authentication in front of `LdhAcl.serveB`, and delegation as non-interference |
| `LdhAuth/Enrolment.lean` | The delegation that signing up and the first login write into an agent's document, and which agent a first login makes the account's |
| `LdhAuth/Proxy.lean` | The Linked Data proxy's outbound side: the credentials each hop carries, redirects, and the headers it forwards |
| `LdhAuth/Token.lean` | Solid-OIDC: the filter that authenticates by an access token, in front of the chain, and the provider's authorization and token decisions |
| `Main.lean` | `ldh-auth`: the WebID filter over a request and WebID documents, for `tests/http/formal/` to replay against the server |

## The model

- **The chain (`authenticate`):** the WebID filter runs, then each ID token filter in turn. The first filter that sets
  an agent ends the chain, and so does the first failure. Every request goes through it: a request for a mounted URI
  (`lds:Mount`) is authenticated and authorized like any other, so the chain has no case for it. (It had one for
  `lds:Dataset`, which it never authenticated, before mounts replaced it.) Every failure is answered by an exception
  mapper (`AuthError`: `400`, a `303` to log in again, `500`) or caught, which leaves the request anonymous.
- **The certificate:**
  - `Client-Cert` counts only on a request whose `Proxy-Secret` matches, which nginx sets.
  - Its WebID is the first subjectAltName URI, and only with an RSA key.
  - `URLValidator` must let the WebID through.
  - The WebID's document comes from the cache or is dereferenced. With it comes its `cert:key` document, if the key
    is a URI.
  - The WebID is accepted if the first row of `webIDQuery` over that document is the WebID with the certificate's
    modulus and exponent.
  - The document is cached once the key matches.
- **`On-Behalf-Of`:** the principal's document comes from the cache or is dereferenced. The principal replaces the
  agent if it is the agent, or if its own document says `<agent> acl:delegates <principal>`. That is one hop, with no
  chain. The principal's document is then cached.
- **The web (`Web`):** a dereference returns a document, a status other than 2xx (`400`), a redirect `URLValidator`
  refused (`400`), or nothing (anonymous). A WebID's document is the URI without its fragment.
- **ID tokens:**
  - **Trusted checks:** the two checks `JWTVerifier` makes are each provider's functions, and the model trusts what
    they check. `signed` covers the algorithm, the signature, the issuer and the audience. `verified` adds the dates.
  - **Sessions (`Env.live`):** a login starts a session, named by the digest of its token. The cookie's token must be
    that of a session in force: not logged out of, and not older than the limit (a week by default). Any other token
    leaves the request anonymous, and is not refreshed.
  - **Expiry:** a signed token with `exp` is used as it is or, once expired, refreshed. A refresh needs a refresh
    token stored for the subject; without one, the filter answers `303`.
  - **The token in use must be verified.**
  - **The cache:** the account's model comes from the token cache, keyed by the admin dataspace, the issuer and the
    subject, or else from `userAccountQuery` over that dataspace's admin dataset when it has an account for the
    subject (one made before accounts moved to root), and over the root admin dataset otherwise. The root is the
    admin dataspace holding the secretary's WebID; no other dataspace's admin dataset is read.
  - **The agent** is the `sioc:account_of` of the resource with the subject as `sioc:id`.
- **The callback's nonce (`callback`, `nonceOk`):** the authorize redirect gives the browser a nonce in a cookie and
  asks the provider to put it into the ID token. The callback accepts the token only when its `nonce` is the
  cookie's, and writes nothing otherwise. The filters do not read the claim: a refreshed token carries none.
- **The first login (`login`):**
  - A subject with no account, in the dataspace's admin dataset or the root's, gets an account of its own, in the
    root's. The dataspace's own admin dataset is only read.
  - That account is linked to the root's agent whose `foaf:mbox` is the token's email, if there is one and the
    provider verified the address (`email_verified`), and to a new agent if not. An unverified address counts as none.
- **The proxy (`Proxy.lean`):** the caller is anonymous, a WebID, or an ID token with its account's agent.
  - **Each hop's credentials (`target`):** they depend on whether the hop's origin is one of this instance's dataspaces
    and on the method the hop uses.
    - This instance's dataspaces: the platform's certificate and `On-Behalf-Of` naming the caller, plus the ID token
      for an ID token caller.
    - Another origin, a write: the certificate and `On-Behalf-Of`, and never the token.
    - Another origin, a read: nothing.
  - **Redirects (`follow`, `methods`):** a `303` is followed for any method and continues as `GET` (`HEAD` stays
    `HEAD`). `301`, `302`, `307` and `308` are followed for reads only.
  - **Forwarded headers (`forwarded`):** only the four conditional request headers.
- **Solid-OIDC (`Token.lean`):** `DPoPFilter` runs first. A request carrying a DPoP-bound access token is
  authenticated by it or refused (`401`): as the token's `webid`, when the token and its proof verify and the WebID's
  profile names the token's issuer. A request without one goes through the chain as before (`no_token_unchanged`), so
  every theorem about `authenticate` stands. The provider's authorization endpoint issues a code only for the agent the
  browser is logged in as, whose WebID names it, to a registered redirect URI, for a client of the deployment or one
  the agent consented to; the token endpoint redeems a code once, by its client, at its redirect URI, with its PKCE
  verifier, while its login is in force. What the signature and proof checks verify is Nimbus's, taken as given.
- **The server's answer (`Gate.lean`):** a request that fails authentication is answered with the failure's status
  and changes nothing. Otherwise it gets `LdhAcl.serveB` for the agent.

## Mapping to the code

| Lean | Code |
|------|------|
| `authenticate` | `AuthenticationFilter.filter`, the filters' priorities in `Application` |
| `Token.dpop`, `Token.authenticateWith` | `DPoPFilter.authenticate` (priority `USER - 5`, before `WebIDFilter`), `TokenVerifier.verify`, `DPoPFilter.isIssuer` |
| `Token.authorize` | `resource/oidc/Authorize.get`, `Clients.resolve`, `Issuer.hasConsent` |
| `Token.redeem`, `Token.refresh` | `resource/oidc/Token.post`, `Issuer.redeemCode`, `Issuer.isCodeVerifier`, `Issuer.redeemRefreshToken`, `Issuer.isLive` |
| `Request.fromProxy`, the `cert` of `authenticate` | `ProxiedWebIDFilter.filter`, `isProxySecret`, `getWebIDCertificate` |
| `Cert` | `WebIDFilter.getWebIDURI`, `checkValidity` |
| `webid` | `WebIDFilter.authenticate(ContainerRequestContext)` |
| `keyRows`, `keyMatch` | `webIDQuery` (`web.xml`), `WebIDFilter.authenticate(Model, URI, RSAPublicKey)` |
| `loadWebID`, `loadFromURI`, `fetchDoc`, `Cache` | `WebIDFilter.loadWebID`, `loadWebIDFromURI`, `webIDModelCache` |
| `Delegates` | the `On-Behalf-Of` branch of `WebIDFilter.authenticate` |
| `Provider.signed`, `Provider.verified` | `JWTVerifier.verifySignature`, `verify` |
| `Env.live` | `Sessions.isLive`, `start` (the callback), `end` (`SessionFilter`, the logout path), `alias` (a refresh) |
| `current` | `IDTokenFilterBase.authenticate`'s expiry branch, `refreshIDToken` |
| `token`, `accountRows`, `describe`, `accountModel`, `accountAgent`, `TokenCache` | `IDTokenFilterBase.authenticate`, `userAccountQuery` (`web.xml`), `oidcModelCache` |
| `accountModelOf`, `hasAccount`, `Env.root` | `IDTokenFilterBase.authenticate`'s cache miss, `getRootAgentService`, `Application.getRootAdminDataspace` |
| `tokens` | `IDTokenFilterBase.filter`: the login and authorize URLs it skips |
| `callback`, `nonceOk` | `LoginBase.get`, `isNonce`; the nonce and its cookie in `AuthorizeBase.get` |
| `login`, `agentByMbox` | `LoginBase.get`, `isKnownSubject`, `userAccountExists`, `findAgentByEmail`, `getAgentService`, `agentQuery` (`web.xml`); the claims `getUserInfo` gives it (`google/Login`, `orcid/Login`) |
| `loginAgent`, `enrolment` | `LoginBase.get`: the agent it links, and the `acl:delegates` it writes for a new agent and adds to an existing one's; `SignUp.post` writes the same for an agent with a certificate |
| `Proxy.target`, `Proxy.delegate` | the `targets` function of `ProxyRequestFilter.filter`; `GraphStoreClient.delegate`, `WebIDDelegationFilter`, `IDTokenDelegationFilter` |
| `Proxy.follow`, `Proxy.methods` | `RedirectingClient.invoke` |
| `Proxy.forwarded` | `ProxyRequestFilter.FORWARDED_REQUEST_HEADERS` |
| `AuthError.code` | `InvalidWebIDPublicKeyExceptionMapper`, `WebIDDelegationExceptionMapper`, `WebIDLoadingExceptionMapper`, `InternalURLExceptionMapper`, `TokenExpiredExceptionMapper` |

`ProxyRequestFilter` is deprecated, as the browser client reads documents on other origins itself: the deprecation
adds a note, an annotation and a comment, and the credentials it sends for a caller stand as `Proxy.lean` has them.

The filters live in `server/filter/request/` and `server/filter/request/auth/`, the mappers in `server/mapper/auth/`,
`JWTVerifier` and `Sessions` in `server/util/`, `SessionFilter` in `server/filter/request/auth/` and `LoginBase` and the providers' `Login` in `resource/oauth2/`, all under
`src/main/java/com/atomgraph/linkeddatahub/`.

`LoginBase.get` queues a version commit of each document a login writes (the agent, its authorization, the account)
on a versioned dataspace. The commit runs after the login has answered and records what the store already has, so it
changes no login, account or delegation of this model, which stands.

## Results

Proven with no `sorry`, using only the axioms `propext` and `Quot.sound`:

| Theorem | Statement |
|---------|-----------|
| `forged_cert_inert` | Without the proxy's secret, a request is authenticated the same whatever certificate and `On-Behalf-Of` it carries |
| `obo_needs_cert` | Without a certificate, `On-Behalf-Of` changes nothing |
| `webid_sound` | A certificate authenticates as its WebID only when the WebID's document gives it the certificate's key; with `On-Behalf-Of`, as exactly the principal, whose own document delegates to the WebID |
| `first_row_refuses` | Only the first key row is read: a document that gives the WebID its key can still be refused, never the other way round |
| `obo_acts_as_principal`, `authenticate_obo` | A request on behalf of a principal is authenticated as the principal, unless its certificate gave no identity at all and the ID token filters took over |
| `obo_complete` | A certificate that authenticates can act for every principal whose document delegates to it, which signing up arranges for the secretary and every agent |
| `revocation_waits_for_cache` | A cached principal's document is the one read, whatever the document now says |
| `auth_never_403` | Authentication answers `400`, `303` or `500`, never `403`: that status stays the decision's (`LdhAcl.decide_forbidden_iff`) |
| `token_sound` | A token identity needs a signed token and, after any refresh, a verified one: the agent comes from the cached model for its issuer and subject, or from `userAccountQuery` over the dataspace's admin dataset or the root's |
| `ended_session_anonymous` | The token of a session that was logged out of, is older than the limit, or that no login started establishes no agent, and is not refreshed |
| `session_is_the_tokens` | A token that authenticates is that of a session in force: ending a session ends it for every copy of its token |
| `accountAgent_sound` | On a cache miss, the agent is the `sioc:account_of` of a bound account, as any admin graph states it |
| `legacy_account_first` | An account the dataspace made before accounts moved to root stands: the root's is not read |
| `account_from_own_or_root` | On a cache miss, the agent is a `sioc:account_of` stated in the dataspace's admin dataset or the root's, never another dataspace's: no other dataspace's owner can point a subject's account at an agent of theirs |
| `token_cache_per_dataspace` | A token is authenticated by its own dataspace's accounts and the root's: one used on another dataspace first leaves it anonymous where neither has an account for it |
| `root_account_everywhere` | A root account authenticates the token on a dataspace with none of its own, as the root's agent; a dataspace's own account still wins there |
| `nonce_binds_login` | The callback accepts a token only when its `nonce` is the nonce cookie's: one issued for this browser's own authorization request |
| `nonce_needs_cookie`, `nonce_needs_claim` | Without the nonce cookie, or without the claim, no token logs in |
| `unverified_email_ignored` | A first login whose provider has not verified the address it claims writes what a login with no address writes |
| `verified_email_links` | A first login whose provider verified the address links the account to the root's agent with that `foaf:mbox` |
| `legacy_subject_unchanged` | A first login of a subject the dataspace already has an account for writes nothing to root, so no second agent is made |
| `login_links_loginAgent` | The account a first login writes is the account of `loginAgent`: the root's agent with the verified mailbox, else a new one, whatever the issuer |
| `login_agent_local` | A first login's agent is the deployment's own: a new agent, or one its root admin dataset already gives that mailbox |
| `enrolled_delegates` | A document that holds what enrolling an agent wrote says the secretary delegates it, with or without a key of the agent's |
| `certificate_agent_linked_by_email` | An agent made with a certificate, with no account, is the agent of a first login at any issuer whose provider verified the agent's mailbox |
| `serve_unauthenticated` | A request that fails authentication changes nothing |
| `delegation_noninterference` | Two requests authenticated as the same agent get the same answer to every request, however the agent was established |
| `delegation_needs_write` | A delegation is put in force by an authorized write of the principal's document |
| `anon_anonymous` | An anonymous caller is proxied anonymous, to every origin |
| `foreign_read_anonymous` | A read of another origin carries nothing, whoever the caller: browsing does not announce the caller |
| `foreign_write_delegated` | A write to another origin carries the platform's certificate and `On-Behalf-Of` naming the caller, and no token |
| `token_stays_home` | The ID token goes to this instance's dataspaces only |
| `no_token_unchanged` | A request without a Solid-OIDC token is authenticated as before |
| `token_authenticates_its_webid` | A token authenticates exactly its WebID, and only one whose profile names the token's issuer |
| `token_never_anonymous`, `token_outranks_ambient` | A request with a token is its agent's or refused, whatever certificate, `On-Behalf-Of` or cookie it also carries |
| `unverified_refused`, `invalid_token_401` | A token or proof that does not verify is refused with `401` |
| `code_conditions`, `unregistered_refused`, `silent_shows_nothing` | A code only for the logged-in agent whose WebID names the provider, to a registered redirect URI, for a trusted or consented client; nothing sent to an unregistered one; `prompt=none` shows nothing |
| `redeem_conditions`, `refresh_needs_key_and_login` | Tokens for the code's agent only, by its client, at its redirect URI, with its verifier, while its login is in force; a refresh token needs the key it was issued to |
| `obo_is_caller`, `obo_has_cert` | `On-Behalf-Of` names the caller and no one else, and goes with the certificate the receiver verifies it against |
| `follow_write`, `follow_read` | A write is followed only through a `303`, as `GET`; every hop followed to is a read |
| `redirects_read`, `redirect_foreign_anonymous` | Every hop after the first is a read, so a redirect to another origin carries nothing |
| `origin_not_forwarded`, `credentials_not_forwarded` | The caller's `Origin`, `Cookie`, `Authorization`, `On-Behalf-Of` and `Client-Cert` are not forwarded |

`request_method_delegates_redirect` is the case that shows why each hop's own method decides. Delegation decided by the
request's method would send a write's credentials on to the read a `303` turns it into, which is how the proxy behaved
until each hop was given its own method.

Three of these were counterexamples, proven of the code as it was, until the fix that turned each into the theorem it
names:

- `token_cache_crosses_dataspaces`, now `token_cache_per_dataspace`: the cache was keyed by the issuer and subject
  alone, so the account model one dataspace's admin dataset gave a token authenticated it on every other dataspace
  until the entry expired, and `acl:AuthenticatedAgent` grants there applied to an account they never made. The key
  is now the admin dataspace's base URI, the issuer and the subject, a tuple: `cacheKey_inj`, which said when the
  concatenated key was unambiguous, has nothing left to state.
- `email_link_takeover`, now `unverified_email_ignored`: a first login linked the new account to the agent whose
  `foaf:mbox` the provider's email claim named, whether or not the provider had verified it, and Google's claims did
  not even carry `email_verified`, a boolean that `getUserInfo` dropped. An unverified address is now no address: it
  links nothing, and it becomes no new agent's `foaf:mbox`, which a later verified login would link to.
- `nonce_unchecked`, now `nonce_binds_login`: the authorize redirect sent the provider a nonce it kept nowhere, and
  nothing read the token's claim, so the callback accepted a token issued for any authorization request. The nonce
  is now kept in a cookie and the callback compares the claim with it.

None is replayed by the HTTP tests: all take ID tokens a provider signed, and the suite has no provider.

## Delegation (roadmap step 5)

`delegation_noninterference` and `authenticate_obo` together say that on behalf of a caller, the secretary can do
exactly what the caller can do alone, whatever an LLM put in the plan. The request is authenticated as the caller.
From that point on, the decision and the graph store see the caller and nothing of the secretary.

What they do not say is which caller the request names. Two things decide that:

- **The secretary can act as anyone.** Every agent's document says `<secretary> acl:delegates <agent>`
  (`obo_complete`). So the secretary can name any agent, and what keeps a plan within its caller's rights is that
  `/webalgebra` sets `On-Behalf-Of` from the caller's certificate.
- **Anyone who can write a document can grant delegation on it.** Whoever may write an agent's document can make any
  WebID its delegate (`delegation_needs_write`). That is the agent's owner and the admin role.

Scoped `acl:delegates` would narrow the first. Neither is a property of this layer to fix.

## Linking by email

`certificate_agent_linked_by_email` is `verified_email_links` said of the case that matters most. The issuer is no
input to `loginAgent`: a first login at any provider that verified an address is the login of the agent with that
mailbox, however the agent was made and whatever it can do, the owner included. So whoever holds a mailbox at any
configured provider holds its agent, and the weakest provider's check of an address is the one that counts. That is
the design, not a fault of the code: linking only by issuer and subject would need another way for an agent to add a
login to itself.

## Replaying the model against the server

`ldh-auth` runs the WebID filter on a request and the WebID documents the server would dereference, with a WebID
cache in and out:

```bash
lake build
.lake/build/bin/ldh-auth --doc https://admin.localhost:4443/acl/agents/1/ agent.nt --doc ... \
  --cache cache.nq --cache-out cache-next.nq --request request.tsv
```

A request is `WEBID<TAB>MODULUS<TAB>EXPONENT<TAB>ON-BEHALF-OF`:

- `WEBID` is the certificate's WebID, or `-` for no certificate.
- `MODULUS` is in lower-case hex without leading zeros, and `EXPONENT` in decimal, as `WebIDFilter` binds them.
- `ON-BEHALF-OF` is a URI, `-` for none, or `!` for a value that is not a URI.

The answer is `agent URI`, `anonymous` or the status.

`tests/http/formal/auth-conformance.sh` drives it:

- **Agents:** it signs up two fresh agents.
- **Requests:** it pairs a certificate (none, the owner's, the secretary's, either fresh agent's) with an
  `On-Behalf-Of` value (none, each agent, a document that does not exist, a value that is not a URI).
- **Delegations:** between requests the owner grants and revokes delegations in the fresh agents' documents.
- **The check:** before each request, it fetches every WebID and key document as the server does and asks the model.
  The server's answer has to match: the agent in its `Link: <agent>; rel="…acl#agent"`, anonymous, or the status.
- **The cache:** the model's cache is carried from one request to the next. A revocation the server's cache still
  holds is predicted as the server honours it. Only the fresh agents' documents change, and the server cannot have
  cached them before the test signed them up.
- **Replay:** `AUTH_CONFORMANCE_SEED` replays a scenario.

The ID token path is not replayed. It needs a provider's signed tokens.

## Not modelled

- **The store's failures:** the model's store always answers. When it answers the authentication filters' queries
  with an error instead, the request is refused with `502`, or `504` on a read timeout, before any agent is found.
- **What the token checks check:** the JWT's algorithm, signature, issuer, audience and dates. They are auth0's and
  the provider's, behind `Provider.signed` and `Provider.verified`.
- **How the token reaches the cookie, and how it leaves:** the callback hands the browser a one-time code, which the
  origin it returns to redeems for an `HttpOnly` cookie, and a `POST` to the logout path ends the session of the
  cookie's token (`SessionFilter`). The model has their effect on `live` only, and takes the cookie as the request
  carries it. Both answer with a redirect before the chain runs.
- **A refreshed token as its session's.** The token a refresh returns is in force with the session it was refreshed
  in, for the requests the platform sends on for the agent. The model checks the cookie's token only.
- **Expiry of the caches:** a day for WebID documents (`webIDCacheExpiration`), and the token's lifetime for
  accounts. The model takes each cache as it is when the request arrives.
- **Order:**
  - SPARQL row order and Jena's choice among several values of a property. The model takes document order.
    `first_row_refuses` holds in any order that puts another subject's row first.
  - The order of the Google and ORCID filters, which run at the same priority in an order Jersey does not specify.
    The model takes a list.
- **Literal matching:** `webIDQuery` matches the key's literals by value in Jena's in-memory graph. The model matches
  them as terms, and the replay sends the key as `WebIDFilter` writes it.
- **Writes other than the account and the delegation:** the rest of the agent document and the authorization the
  first login writes. `login` models the triples the token path reads, and `enrolment` the one the WebID filter reads.
- **The read-allowed dataspace shortcut, and what the proxy is allowed to do:** both are past authentication, and the
  ACL model's. `Proxy.lean` covers only what the proxy sends.
- **The proxy's responses:** which body is re-serialized and which relayed, and the headers it returns, among them the
  `Content-Security-Policy` a relayed body is sandboxed with. They are what the caller gets back, not what is sent
  for the caller.
- **The request body a hop carries:** whether it is forwarded, and with which media type, an empty one included. It is
  the caller's payload, not a credential or a header the model's `forwarded` decides.
