A mock OpenID Connect provider for the HTTP tests, served by the `login-mock` service (nginx) of
`docker-compose.http-tests.yml`. Its two issuers, `http://login-mock/mock-a` and `http://login-mock/mock-b`, are the
login providers `mock-a` and `mock-b` of the test stack's `LOGIN_PROVIDERS`.

The discovery documents are fixed. `oauth/login-providers.sh` writes the rest before each login: the key set
(`jwks.json`, of a key it generates), the token response (`token.json`, with an ID token it signs, carrying the nonce of
that login) and the UserInfo response (`userinfo.json`). The token endpoint answers any code with the token response,
so the code a test sends is never checked: what is tested is the platform's side.
