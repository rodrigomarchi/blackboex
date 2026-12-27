#!/usr/bin/env bash
# Copies the recorded provider answers of ReqLLM into our tests, for the version in mix.lock.
# Run it after an update of req_llm. The Hex package does not include the recordings.
set -euo pipefail

cd "$(dirname "$0")/.."
target="apps/blackboex/test/support/req_llm_fixtures"
version="$(sed -n 's/.*"req_llm": {:hex, :req_llm, "\([^"]*\)".*/\1/p' mix.lock)"

# Text generation only: Blackboex has no embeddings, images, speech or rerank
scenarios="basic streaming usage token_limit context_append_1 context_append_2 multi_tool no_tool
  tool_round_trip_1 tool_round_trip_2 object_basic object_streaming reasoning_basic
  reasoning_streaming"

# Features that belong to some providers only
scenarios="$scenarios
  astra_async_streaming astra_async_tools_1 astra_async_tools_2
  astra_async_tools_3 astra_reasoning_update_1 astra_reasoning_update_2
  astra_reasoning_update_3 audio_chat chat compaction_server_side_basic
  compaction_server_side_streaming context_append converse_citations
  converse_citations_streaming converse_document_pdf converse_json_schema
  converse_reasoning_streaming converse_reasoning_tool_1 converse_reasoning_tool_2
  converse_stream_validation_exception converse_strict_tool fips_base_url grounding_basic
  grounding_context grounding_streaming guard_content_converse guardrail_converse_allowed
  guardrail_converse_blocked guardrail_converse_blocked_stream guardrail_invoke_allowed
  guardrail_invoke_blocked guardrail_invoke_blocked_stream interactions_basic
  interactions_streaming interactions_xhigh invoke_json_schema invoke_strict_tool labels_basic
  logprobs_non_streaming mantle_basic mantle_json_schema mantle_responses mantle_streaming
  mantle_strict_tool mantle_ultrafast multimodal_tool_result_1 multimodal_tool_result_2
  non_strict_tool_schema object object_context_append object_streaming_auto
  object_streaming_auto_with_tools object_streaming_json_schema object_streaming_tool_strict
  prompt_cache_1h prompt_cache_explicit prompt_cache_streaming prompt_cache_tools
  reasoning_context_1 reasoning_context_2 reasoning_summary_basic reasoning_summary_streaming
  runtime_compatible_basic runtime_compatible_guardrail runtime_compatible_streaming
  sequential_tool_cache_1 sequential_tool_cache_2 sequential_tool_cache_3
  sequential_tool_cache_4 stream_context_append stream_object_context_append streaming_object
  streaming_tool streaming_truncated tool_call tool_result tool_search_1 tool_search_2
  tool_search_streaming_1 tool_search_streaming_2 tool_streaming vision web_fetch_basic web_search_basic
  web_search_chat_completions web_search_chat_completions_streaming web_search_streaming
  x_search_streaming"

source="$(mktemp -d)"
trap 'rm -rf "$source"' EXIT

curl -fsSL "https://codeload.github.com/agentjido/req_llm/tar.gz/refs/tags/v${version}" |
  tar xz -C "$source" --strip-components 1

find "$target" -name '*.json.gz' -delete
cp "$source/LICENSE" "$target/LICENSE"

cd "$source/test/support/fixtures"
for scenario in $scenarios; do
  find . -mindepth 3 -maxdepth 3 -name "$scenario.json" -size +0 | while read -r file; do
    mkdir -p "$OLDPWD/$target/$(dirname "$file")"
    gzip -9 -n -c "$file" >"$OLDPWD/$target/$file.gz"
  done
done
cd "$OLDPWD"

echo "req_llm $version: $(find "$target" -name '*.json.gz' | wc -l | tr -d ' ') recordings"
