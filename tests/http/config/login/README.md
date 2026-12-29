Placeholder clients of the test stack's login providers (`LOGIN_PROVIDERS` in `../../docker-compose.http-tests.yml`).

- `google` and `orcid` (ORCID on `https://orcid.invalid`): not registered with Google or ORCID. They only make the
  platform offer both logins, so the tests can run a login's two requests (authorize, then the callback) through nginx
  and Varnish. A provider refuses the code these tests send, so no login completes.
- `mock-a` and `mock-b`, of the mock provider (`../../login-mock`): the client ID is the audience of the ID tokens
  `oauth/login-providers.sh` signs; the secret is sent to the mock's token endpoint, which does not check it.
