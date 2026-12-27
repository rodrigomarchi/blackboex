defmodule Blackboex.LLM.ProviderOptions do
  @moduledoc """
  The settings that an integration can change in the calls to its provider.

  They come from the option schemas of ReqLLM: the ones common to every provider and the
  ones of each provider. An update of the library brings new options with no change here.

  A few options stay out, and `excluded/0` lists them. They read files or accounts of the
  server, belong to a single call, or serve operations that Blackboex does not use.

  Values are stored as the user typed them and `cast/2` turns them into ReqLLM options.
  """

  alias ReqLLM.Provider.Options

  @type group :: :generation | :provider | :connection | :model

  @type t :: %{
          name: atom(),
          label: String.t(),
          hint: String.t() | nil,
          group: group(),
          input: :select | :number | :text | :textarea,
          choices: [String.t()]
        }

  @type cast :: %{
          generation: keyword(),
          provider: keyword(),
          model: keyword()
        }

  # Fields of the credentials: see `Blackboex.LLM.Providers`
  @credentials [
    :access_key_id,
    :access_token,
    :api_key,
    :api_version,
    :chatgpt_account_id,
    :deployment,
    :project_id,
    :region,
    :secret_access_key,
    :service_account_json,
    :session_token
  ]

  # They read files or the signed-in accounts of the server, or take Elixir terms
  @server_only [
    :auth_file,
    :auth_mode,
    :cache,
    :cache_key,
    :cache_options,
    :cache_ttl,
    :defer_http_events_until_telemetry?,
    :github_copilot_auth,
    :oauth_file,
    :oauth_http_options,
    :on_finch_request,
    :openai_reuse_websocket,
    :openai_websocket_session,
    :output_repair,
    :req_http_options,
    :telemetry
  ]

  # They identify Blackboex as another product
  @impersonation [:claude_code_version, :with_claude_subscription]

  # Blackboex sets them for each call, or they continue an earlier call
  @per_call [
    :background,
    :base_url,
    :codex_turn_metadata,
    :continuation_token,
    :interactions_resume_id,
    :last_event_id,
    :n,
    :output,
    :output_config,
    :output_format,
    :output_validation,
    :previous_interaction_id,
    :previous_response_id,
    :provider_options,
    :response_format,
    :stream,
    :stream_transport,
    :system_prompt,
    :tool_call_id_compat,
    :tool_choice,
    :tool_outputs,
    :tools
  ]

  # Embeddings, images, audio and video
  @other_operations [
    :audio,
    :audio_format,
    :audio_track_extraction,
    :dimensions,
    :document_ocr,
    :embedding_types,
    :enable_itn,
    :encoding_format,
    :fast_pretreatment,
    :images,
    :input_type,
    :inputs,
    :instruction,
    :markdown_filter,
    :modalities,
    :output_dimension,
    :output_dtype,
    :prompt_optimizer,
    :pronunciation_map,
    :response_modalities,
    :return_url,
    :sample_rate,
    :stream_format,
    :subject_reference,
    :task_type,
    :truncate,
    :volume
  ]

  @excluded @credentials ++ @server_only ++ @impersonation ++ @per_call ++ @other_operations

  @connection [
    :connect_timeout,
    :json_repair,
    :max_retries,
    :on_unsupported,
    :receive_timeout,
    :retry_statuses,
    :stream_idle_timeout,
    :total_timeout
  ]

  # For models that the catalog does not know, or whose limits and prices are different
  @model_schema [
    context_window: [type: :pos_integer, doc: "Tokens that the model accepts in total."],
    output_limit: [type: :pos_integer, doc: "Tokens that the model can generate in one answer."],
    input_price: [type: :float, doc: "USD per million input tokens."],
    output_price: [type: :float, doc: "USD per million output tokens."]
  ]

  @doc "Lists the options of a ReqLLM provider."
  @spec list(atom()) :: [t()]
  def list(key) do
    for {scope, name, spec} <- schemas(key), do: describe(scope, name, spec)
  end

  @doc "Options of ReqLLM that a project cannot set."
  @spec excluded() :: [atom()]
  def excluded, do: @excluded

  @doc """
  Turns the stored values into ReqLLM options.

  Empty values and unknown names are ignored.
  """
  @spec cast(atom(), map()) :: {:ok, cast()} | {:error, [String.t()]}
  def cast(key, values) do
    results =
      for {scope, name, spec} <- schemas(key),
          text = values[Atom.to_string(name)],
          is_binary(text) and String.trim(text) != "" do
        {scope, name, cast_value(name, spec, String.trim(text))}
      end

    case for {_scope, _name, {:error, message}} <- results, do: message do
      [] ->
        options =
          Enum.group_by(results, &elem(&1, 0), fn {_, name, {:ok, value}} -> {name, value} end)

        {:ok, Map.merge(%{generation: [], provider: [], model: []}, options)}

      messages ->
        {:error, messages}
    end
  end

  # ── Schemas ────────────────────────────────────────────────────

  defp schemas(key) do
    generation = Options.generation_schema().schema

    for {scope, schema} <- [
          generation: generation,
          provider: provider_schema(key),
          model: @model_schema
        ],
        {name, spec} <- schema,
        name not in @excluded,
        do: {scope, name, spec}
  end

  defp provider_schema(key) do
    with {:ok, module} <- ReqLLM.Providers.get(key),
         {:module, _} <- Code.ensure_loaded(module),
         true <- function_exported?(module, :provider_schema, 0) do
      module.provider_schema().schema
    else
      _ -> []
    end
  end

  defp describe(scope, name, spec) do
    kind = kind(spec[:type])

    %{
      name: name,
      label: name |> Atom.to_string() |> humanize(),
      hint: hint(spec[:doc], kind),
      group: if(name in @connection, do: :connection, else: scope),
      input: input(kind),
      choices: choices(kind)
    }
  end

  @acronyms ~w(api aws gcp http id ip json mcp pdf ttl url vad)

  defp humanize(name) do
    name
    |> String.split("_")
    |> Enum.map_join(" ", &if(&1 in @acronyms, do: String.upcase(&1), else: &1))
    |> then(fn <<first::utf8, rest::binary>> -> String.upcase(<<first::utf8>>) <> rest end)
  end

  defp input({:choice, _values}), do: :select
  defp input(kind) when kind in [:integer, :float], do: :number
  defp input(kind) when kind in [:json, :text_map, :lines], do: :textarea
  defp input(_kind), do: :text

  defp choices({:choice, values}), do: Enum.map(values, &to_string/1)
  defp choices(_kind), do: []

  defp hint(doc, kind) do
    first = (doc || "") |> String.split("\n", trim: true) |> List.first("") |> String.trim()

    case {first, kind} do
      {"", _kind} -> nil
      {text, kind} when kind in [:json, :text_map] -> text <> " (JSON)"
      {text, :lines} -> text <> " (one per line)"
      {text, _kind} -> text
    end
  end

  # ── Types ──────────────────────────────────────────────────────

  defp kind(:boolean), do: {:choice, [true, false]}
  defp kind({:or, [:boolean, nil]}), do: {:choice, [true, false]}
  defp kind({:in, %Range{}}), do: :integer
  defp kind({:in, values}), do: {:choice, Enum.uniq_by(values, &to_string/1)}

  defp kind({:or, [in: atoms, in: strings]}) when is_list(atoms) and is_list(strings),
    do: {:choice, atoms}

  defp kind(type) when type in [:integer, :pos_integer, :non_neg_integer], do: :integer
  defp kind(:float), do: :float

  defp kind({:or, [:pos_integer, {:in, [:infinity]}]}), do: :timeout
  defp kind({:or, [:string, :non_neg_integer]}), do: :integer_or_text
  defp kind({:or, [:string, {:list, :string}]}), do: :lines
  defp kind({:list, :string}), do: :lines
  defp kind({:list, {:or, [:atom, :string]}}), do: :lines
  defp kind(:string), do: :text
  defp kind({:or, [:atom, :string]}), do: :text
  defp kind({:or, [:string, {:in, _values}]}), do: :text
  defp kind({:map, :string, _values}), do: :text_map
  defp kind(_other), do: :json

  # ── Values ─────────────────────────────────────────────────────

  defp cast_value(name, spec, text) do
    with {:ok, value} <- parse(kind(spec[:type]), text),
         {:ok, _valid} <- NimbleOptions.validate([{name, value}], [{name, spec}]) do
      {:ok, value}
    else
      {:error, reason} -> {:error, "#{describe(:provider, name, spec).label}: #{message(reason)}"}
    end
  end

  defp message(%NimbleOptions.ValidationError{} = error), do: Exception.message(error)
  defp message(text), do: text

  defp parse({:choice, values}, text) do
    case Enum.find(values, &(to_string(&1) == text)) do
      nil -> {:error, "must be one of #{Enum.map_join(values, ", ", &to_string/1)}"}
      value -> {:ok, value}
    end
  end

  defp parse(:integer, text) do
    case Integer.parse(text) do
      {integer, ""} -> {:ok, integer}
      _ -> {:error, "must be a whole number"}
    end
  end

  defp parse(:float, text) do
    case Float.parse(text) do
      {float, ""} -> {:ok, float}
      _ -> {:error, "must be a number"}
    end
  end

  defp parse(:timeout, "infinity"), do: {:ok, :infinity}

  defp parse(:timeout, text) do
    with {:error, _} <- parse(:integer, text),
         do: {:error, "must be milliseconds, or infinity"}
  end

  defp parse(:integer_or_text, text) do
    with {:error, _} <- parse(:integer, text), do: {:ok, text}
  end

  defp parse(:lines, text), do: {:ok, text |> String.split(["\r\n", "\n"], trim: true)}
  defp parse(:text, text), do: {:ok, text}

  defp parse(:json, text) do
    with {:ok, value} <- parse(:text_map, text), do: {:ok, known_keys(value)}
  end

  # The names are the ones of the user, such as the labels of Vertex AI
  defp parse(:text_map, text) do
    with {:error, _reason} <- Jason.decode(text), do: {:error, "is not valid JSON"}
  end

  # ReqLLM matches some of its own keys as atoms. Other keys stay as text.
  defp known_keys(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {known_key(key), known_keys(value)} end)

  defp known_keys(list) when is_list(list), do: Enum.map(list, &known_keys/1)
  defp known_keys(value), do: value

  defp known_key(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> key
  end
end
