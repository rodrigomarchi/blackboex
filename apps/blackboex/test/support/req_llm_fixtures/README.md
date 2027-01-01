# Recorded provider answers

These are the recordings of the [ReqLLM](https://github.com/agentjido/req_llm) test suite
(Apache License 2.0), version 1.33.0. Later versions publish only a small sample, so these stay after
an update. With them, the tests exercise every
integration with no key and no network.

- `Blackboex.ReqLLMFixtures` reads them and replays one from a local server
- `Blackboex.ReqLLMCase` makes the same call through an integration and through ReqLLM alone,
  and compares the two requests and the two answers
- `provider_replay_test.exs` runs the scenarios that providers share, for each provider
- `provider_features_test.exs` runs what only some providers have
- `every_provider_test.exs` covers the providers without a recording, with a similar one

Do not edit the files. `make sync.llm-fixtures` copies them again. The keys were redacted by ReqLLM.

A recording with no usable answer is listed with its reason in `req_llm_fixtures.ex`.
