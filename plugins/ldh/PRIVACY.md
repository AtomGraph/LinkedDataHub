# LinkedDataHub plugin: privacy

The plugin collects, stores and transmits no data of its own. Its skills instruct the agent to run
the `ldh` CLI against the LinkedDataHub instance the user configures. The instance's base URL is the
plugin's only setting. How `ldh` identifies itself to the instance is the CLI's own configuration, which the
user sets up with `ldh config` and the plugin neither reads nor stores. Data goes only to that
instance, under the operator's control. AtomGraph receives nothing.
