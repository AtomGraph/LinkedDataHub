Placeholder OAuth clients for the HTTP tests. They are not registered with Google or ORCID, nor with any OpenID Connect provider: they only make the
platform offer the logins, so the tests can run a login's two requests (authorize, then the callback) through nginx
and Varnish. A provider refuses the code these tests send, so no login completes.
