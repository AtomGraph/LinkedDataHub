# LinkedDataHub plugin: privacy

The plugin collects, stores and transmits no data of its own. Its skills instruct the agent to run
the `ldh` CLI against the LinkedDataHub instance the user configures, authenticating
with the user's own client certificate. The base, the certificate's path and its password are the plugin's
settings, the password kept in the system keychain. Data goes only to that
instance, under the operator's control. AtomGraph receives nothing.
