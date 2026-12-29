Placeholder clients of the mock login providers `mock-a` and `mock-b` (`../../login-mock`). The client ID is the
audience of the ID tokens `oauth/login-providers.sh` signs; the secret is sent to the mock's token endpoint, which does
not check it.
