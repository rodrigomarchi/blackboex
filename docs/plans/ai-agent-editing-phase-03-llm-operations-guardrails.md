# AI Agent Editing Hardening - Phase 03: LLM Operations Guardrails

## Goal

Make LLM calls operationally safe and observable: circuit breaker, rate limiting, configuration checks, usage, cost, and telemetry must be enforced in one consistent path.

## Problem

The project has LLM guardrail modules, but agent calls do not consistently use them.

Current verified references:

- `apps/blackboex/lib/blackboex/llm/req_llm_client.ex`
  - `generate_text/2` and `stream_text/2` return `{:ok, ...}` or `{:error, ...}`.
  - They do not call `CircuitBreaker.record_success/1` or `CircuitBreaker.record_failure/1`.
- `apps/blackboex/lib/blackboex/llm.ex`
  - exposes `record_usage/1`, `record_success/1`, and `record_failure/1`.
- `apps/blackboex/lib/blackboex/agent/session.ex`
  - checks `CircuitBreaker.allow?(:anthropic)` before running the chain.
- `apps/blackboex/lib/blackboex/page_agent/session.ex`
  - checks the same circuit breaker before running.
- `apps/blackboex/lib/blackboex/flow_agent/session.ex`
  - checks the same circuit breaker before running.
- `apps/blackboex/lib/blackboex/playground_agent/session.ex`
  - checks the same circuit breaker before running.
- `apps/blackboex/lib/blackboex/agent/pipeline/budget.ex`
  - accumulates input/output tokens in process state.
  - does not persist usage rows.
- `apps/blackboex/lib/blackboex/page_agent/chain_runner.ex`,
  `apps/blackboex/lib/blackboex/flow_agent/chain_runner.ex`, and
  `apps/blackboex/lib/blackboex/playground_agent/chain_runner.ex`
  - persist `cost_cents: 0`.
- `apps/blackboex/lib/blackboex/project_agent/planner.ex`
  - calls `ReqLLM.Generation.generate_object/4` directly after resolving project LLM config.
- `apps/blackboex/lib/blackboex/project_agent/kickoff_worker.ex`
  - calls `Planner.build_plan/2` without an explicit rate-limit check in that worker.

This means dashboards, limits, billing/cost visibility, and circuit breaker behavior can be misleading.

## Proposed Solution

Create one LLM execution path for all agents.

The implementation can be a new module or an extension of the existing `Blackboex.LLM` facade, but callers should not call provider clients directly unless they are inside this wrapper.

Responsibilities:

- Resolve provider/model/project options.
- Check provider circuit breaker before the call.
- Check per-user/per-plan/per-tier rate limits before the call.
- Execute sync, stream, and structured-object calls.
- Record success/failure into `CircuitBreaker`.
- Normalize provider errors.
- Persist usage via `LLM.record_usage/1`.
- Calculate cost in cents based on provider/model pricing config.
- Emit telemetry for every call.
- Return usage/cost data to the calling run so `Run.cost_cents` and conversation totals can be accurate.

This wrapper should support at least:

- text generation
- streaming text generation
- structured object generation used by ProjectAgent planner

## TDD Plan

Write tests against the wrapper before changing callers.

### Circuit Breaker Tests

- A successful LLM call records provider success.
- A failed LLM call records provider failure.
- After enough failures, `CircuitBreaker.allow?/1` blocks new calls.
- Half-open success closes the breaker.
- Half-open failure reopens the breaker.

Use fake client modules rather than real network calls.

### Rate Limit Tests

- Free/pro plan rate limits are checked before the provider client is called.
- Planner calls can use a planner tier if that tier is introduced.
- A rate-limited request returns a stable error and does not call the client.

### Usage and Cost Tests

- A text call with usage metadata creates an `llm_usage` row.
- A streaming call with usage metadata creates an `llm_usage` row.
- A structured planner call creates an `llm_usage` row.
- Run metrics receive input tokens, output tokens, and cost cents.
- Conversation totals are incremented from completed runs.
- Missing usage from a provider does not crash and records zeros with a warning or metadata flag.

### Configuration Tests

- Missing project LLM configuration returns `:not_configured` before enqueue or before the provider call, depending on the final product decision.
- Invalid API key errors are normalized and do not leak provider payloads to the UI.

### Regression Tests

- Existing `Blackboex.LLM.CircuitBreakerTest` still passes.
- Existing `Blackboex.LLM.RateLimiterTest` still passes.
- Agent pipeline tests using Mox still work after the wrapper is introduced.

## Implementation Steps

1. Define a single LLM operation API in the domain layer.
2. Add pricing config by provider/model.
3. Add operation metadata:
   - project id
   - organization id
   - user id
   - run id
   - operation name
   - provider
   - model
4. Move circuit breaker recording into the wrapper.
5. Move usage persistence into the wrapper.
6. Update API Agent `Budget.guarded_llm_call/3` to call the wrapper.
7. Update PageAgent, FlowAgent, and PlaygroundAgent pipelines to call the wrapper.
8. Update ProjectAgent planner structured call to call the wrapper.
9. Update run/conversation metric persistence to use wrapper-returned usage/cost.
10. Update dashboards only if their assumptions change.

## Acceptance Criteria

- There is no production LLM call path that bypasses circuit breaker recording.
- LLM usage rows are created for successful calls.
- Failures affect the circuit breaker.
- Cost is no longer always zero for completed agent runs.
- Rate-limited calls do not reach provider clients.
- Planner calls are included in the same usage/rate/circuit system.
