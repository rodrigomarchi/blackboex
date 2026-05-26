# AI Agent Editing Hardening - Phase 05: Prompt and Sandbox Security

## Goal

Harden prompt boundaries and generated-code validation consistently across all agents.

## Problem

Prompt-injection defenses and sandbox security configuration are inconsistent.

Current verified references:

- `apps/blackboex/lib/blackboex/flow_agent/prompts.ex`
  - user message is sanitized before interpolation.
  - fence openers are neutralized with a zero-width prefix.
- `apps/blackboex/lib/blackboex/page_agent/prompts.ex`
  - current page content is sanitized for markdown fences.
  - user message and rendered history are interpolated without the same fence sanitizer.
- `apps/blackboex/lib/blackboex/playground_agent/prompts.ex`
  - current code, user message, and rendered history are interpolated without fence sanitizer.
- `apps/blackboex/lib/blackboex/llm/edit_prompts.ex`
  - current API code, instruction, and history are interpolated directly into edit prompts.
- `apps/blackboex/lib/blackboex/agent/pipeline/generation.ex`
  - `step_edit_code/7` builds an edit prompt from current code and instruction.
- `apps/blackboex/lib/blackboex/llm/security_config.ex`
  - defines allowed and prohibited modules.
- `apps/blackboex/lib/blackboex/code_gen/ast_validator.ex`
  - also defines hardcoded blocked modules and Erlang modules.
- `apps/blackboex/lib/blackboex/playgrounds/executor.ex`
  - implements a separate playground module allowlist and additional AST checks.

The project rule says `Blackboex.LLM.SecurityConfig` is the single source for allowed/prohibited modules. The current validator duplicates security lists.

## Proposed Solution

Use one prompt boundary policy and one security configuration source.

Prompt hardening:

- Create a shared prompt sanitizer in the LLM or agent layer.
- Sanitize:
  - current artifact content
  - user message
  - conversation history
  - planner continuation summaries
- Neutralize both backtick and tilde fences at line starts.
- Apply length caps before interpolation.
- Keep role labels explicit and stable.
- Add tests per agent prompt builder.

Sandbox/security config:

- Make `SecurityConfig` the source for prohibited modules used by generated API code validation.
- If playground needs a stricter or different allowlist, document it explicitly as playground-specific and keep it named separately.
- Add tests that prove prohibited modules from `SecurityConfig` are blocked by the AST validator.
- Keep prompt fragments and validators aligned so the LLM is not told a different policy than the compiler enforces.

## TDD Plan

Write failing tests first.

### Prompt Sanitizer Tests

Add a shared sanitizer test module.

- Leading ``` is neutralized.
- Leading ~~~ is neutralized.
- Fence-like strings in the middle of normal text are preserved when safe.
- Very long text is capped deterministically.
- Non-binary input becomes an empty safe string or a documented fallback.

### API Prompt Tests

Extend tests around `Blackboex.LLM.EditPrompts` and API generation prompts.

- Current code containing a closing fence cannot escape the code block.
- User instruction containing fences is neutralized.
- History containing fences is neutralized.
- SEARCH/REPLACE output instructions remain unchanged.

### PageAgent Prompt Tests

Extend `apps/blackboex/test/blackboex/page_agent/prompts_test.exs`.

- User message fences are neutralized.
- History fences are neutralized.
- Current content fence behavior remains protected.

### PlaygroundAgent Prompt Tests

Extend `apps/blackboex/test/blackboex/playground_agent/prompts_test.exs`.

- Current code fences are neutralized.
- User message fences are neutralized.
- History fences are neutralized.

### FlowAgent Regression Tests

Extend `apps/blackboex/test/blackboex/flow_agent/prompts_test.exs`.

- Existing FlowAgent sanitizer behavior remains.
- History sanitization is added if the shared sanitizer covers history.

### AST/Security Tests

Extend or add tests around `Blackboex.CodeGen.ASTValidator`.

- Every prohibited Elixir module listed in `SecurityConfig.prohibited_modules/0` is rejected when referenced directly.
- Prohibited Erlang module calls remain rejected.
- Dangerous functions such as dynamic atom creation remain rejected.
- Prompt fragments render the same allowed/prohibited lists as `SecurityConfig`.

### Playground Sandbox Tests

Extend `apps/blackboex/test/blackboex/playgrounds/executor_test.exs` if present, or add focused executor tests.

- Playground-specific allowed modules still work.
- Dynamic module references remain blocked.
- `Function.capture` remains blocked.
- `defmodule` remains blocked.

## Implementation Steps

1. Add a shared prompt sanitizer module with specs.
2. Replace local sanitizer logic in FlowAgent with the shared sanitizer.
3. Apply sanitizer to PageAgent message and history.
4. Apply sanitizer to PlaygroundAgent code, message, and history.
5. Apply sanitizer to API edit and generation prompts.
6. Refactor `ASTValidator` to consume `SecurityConfig` for shared prohibited lists.
7. Keep playground-specific allowlist explicit and documented if it must differ.
8. Update prompt/security AGENTS docs if module boundaries change.

## Acceptance Criteria

- All agent prompt builders protect current content, user message, and history.
- FlowAgent retains existing explain/edit behavior.
- AST validation and prompt module lists cannot drift silently.
- Playground remains stricter where it intentionally differs.
- Security tests fail before the refactor and pass after it.
