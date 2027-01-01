defmodule Blackboex.LLM.Providers do
  @moduledoc """
  Catalog of the LLM providers that a project can use.

  The list comes from ReqLLM, so an update of the library brings new providers and models
  with no change here. This module only adds what the library does not describe: the
  credentials of the few providers that need more than an API key.

  ReqLLM reads the environment of the server when a request has no credentials. That would
  spend the keys of the server, or send them to the base URL of a project.
  `request_options/1` prevents it: every request carries explicit credentials.
  """

  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.LLM.ProviderOptions

  @type field :: %{
          name: atom(),
          label: String.t(),
          type: :password | :text | :textarea,
          required: boolean()
        }

  @type t :: %__MODULE__{
          id: String.t(),
          key: atom(),
          name: String.t(),
          docs_url: String.t() | nil,
          default_base_url: String.t() | nil,
          base_url_required: boolean(),
          fields: [field()],
          any_of: [[atom()]],
          options: [ProviderOptions.t()]
        }

  @enforce_keys [:id, :key, :name]
  defstruct [
    :id,
    :key,
    :name,
    :docs_url,
    :default_base_url,
    base_url_required: false,
    fields: [],
    any_of: [],
    options: []
  ]

  @cache_key {__MODULE__, :providers}

  # Servers that run without a key. ReqLLM would look for one in the environment.
  @keyless [:lmstudio, :ollama, :vllm]
  @no_key "not-needed"

  # They also have the models of Anthropic
  @claude_too [:amazon_bedrock, :azure, :google_vertex]

  # ReqLLM only calls the rerank API of Cohere, and the videos of Loopling
  @no_text [:cohere, :loopling]

  # ReqLLM leaves the extra headers out of their streaming requests
  @headers_by_hook [:amazon_bedrock, :google_vertex, :openai_codex]

  # ReqLLM picks the version of the API by the feature, but only without a base URL
  @picks_base_url [:google]

  @api_key %{name: :api_key, label: "API key", type: :password, required: true}
  @optional_api_key %{@api_key | required: false}
  @access_token %{name: :access_token, label: "Access token", type: :password, required: false}

  # Every provider accepts them: a proxy or a gateway may ask for more headers
  @headers %{
    name: :headers,
    label: "Extra HTTP headers",
    type: :textarea,
    required: false
  }

  @fields %{
    # ReqLLM sends no key to Ollama
    ollama: [],
    anthropic: [@optional_api_key, @access_token],
    openai: [@optional_api_key, @access_token],
    amazon_bedrock: [
      @optional_api_key,
      %{name: :access_key_id, label: "Access key ID", type: :text, required: false},
      %{name: :secret_access_key, label: "Secret access key", type: :password, required: false},
      %{name: :session_token, label: "Session token", type: :password, required: false},
      %{name: :region, label: "Region", type: :text, required: true}
    ],
    azure: [
      @api_key,
      %{name: :deployment, label: "Deployment", type: :text, required: false},
      %{name: :api_version, label: "API version", type: :text, required: false}
    ],
    google_vertex: [
      %{
        name: :service_account_json,
        label: "Service account JSON",
        type: :textarea,
        required: false
      },
      @access_token,
      %{name: :project_id, label: "Google Cloud project ID", type: :text, required: true},
      %{name: :region, label: "Region", type: :text, required: false}
    ],
    openai_codex: [
      %{@access_token | required: true},
      %{name: :chatgpt_account_id, label: "ChatGPT account ID", type: :text, required: false}
    ]
  }

  # One of these groups of credentials must be complete
  @any_of %{
    amazon_bedrock: [[:api_key], [:access_key_id, :secret_access_key]],
    anthropic: [[:api_key], [:access_token]],
    google_vertex: [[:service_account_json], [:access_token]],
    openai: [[:api_key], [:access_token]]
  }

  # An access token replaces the key only in this mode. In the other one, ReqLLM looks for
  # a key in the environment.
  @oauth [:anthropic, :openai, :openai_codex]

  @names %{
    atlascloud: "Atlas Cloud",
    lmstudio: "LM Studio",
    ollama: "Ollama",
    openai_codex: "OpenAI Codex",
    vllm: "OpenAI-compatible server (vLLM and others)"
  }

  @doc "Lists the providers that can generate text, ordered by name."
  @spec list() :: [t()]
  def list do
    case :persistent_term.get(@cache_key, nil) do
      nil ->
        providers = load()
        :persistent_term.put(@cache_key, providers)
        providers

      providers ->
        providers
    end
  end

  @spec get(String.t() | nil) :: {:ok, t()} | {:error, :unknown_provider}
  def get(id) do
    case Enum.find(list(), &(&1.id == id)) do
      nil -> {:error, :unknown_provider}
      provider -> {:ok, provider}
    end
  end

  @doc "Lists the known model ids of a provider. A project can also use a model that is not here."
  @spec models(t()) :: [String.t()]
  def models(provider), do: provider |> model_choices() |> Enum.map(&elem(&1, 0))

  @doc "Like `models/1`, with a text about each model: its name, context and prices."
  @spec model_choices(t()) :: [{String.t(), String.t()}]
  def model_choices(%__MODULE__{key: key}) do
    key
    |> LLMDB.models()
    |> Enum.filter(&usable?/1)
    |> Enum.map(&{&1.id, about(&1)})
    |> Enum.sort()
  end

  defp about(model) do
    context = get_in(model.limits || %{}, [:context])
    {input, output} = {get_in(model.cost || %{}, [:input]), get_in(model.cost || %{}, [:output])}

    [
      model.name || model.id,
      context && "#{div(context, 1000)}K context",
      input && output && "$#{input} in / $#{output} out per 1M tokens"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  @doc """
  Turns an integration into the options of an LLM call.

  `:model` is always `"provider:id"`. `:model_spec` comes with it when the integration
  changes the limits or the prices of the model, or when the catalog does not say that the
  model streams.
  """
  @spec request_options(Integration.t()) ::
          {:ok, keyword()} | {:error, :unknown_provider | :invalid_options}
  def request_options(%Integration{} = integration) do
    with {:ok, provider} <- get(integration.provider),
         {:ok, options} <- cast_options(provider, integration.options || %{}) do
      model = "#{provider.id}:#{integration.model}"

      {headers, credentials} =
        provider |> credentials(integration.credentials || %{}) |> Keyword.pop(:headers)

      {key, credentials} = Keyword.split(credentials, [:api_key])

      {:ok,
       options.generation
       |> Keyword.merge(key)
       |> Keyword.merge(provider: provider.key, model: model, integration_id: integration.id)
       |> put_present(:model_spec, model_spec(provider, integration.model, options.model))
       |> put_present(:base_url, integration.base_url || explicit_base_url(provider))
       |> put_present(:provider_options, Keyword.merge(options.provider, credentials))
       |> put_headers(provider.key, headers)}
    end
  end

  @doc """
  The options of a call that asks for the meaning of texts: only the address and the credentials of
  the integration, with another model. Its other options are about writing.
  """
  @spec embedding_options(Integration.t(), String.t()) ::
          {:ok, keyword()} | {:error, :unknown_provider | :invalid_options}
  def embedding_options(%Integration{} = integration, model) do
    with {:ok, options} <- request_options(%{integration | model: model, options: %{}}) do
      {:ok, provider} = get(integration.provider)

      {:ok,
       options
       |> Keyword.drop([:model_spec, :on_finch_request])
       |> Keyword.put(:model_spec, embedding_model(provider, model))}
    end
  end

  # ReqLLM only accepts a model that says that it does this, and a server can have any model
  defp embedding_model(provider, id) do
    model = "#{provider.id}:#{id}" |> ReqLLM.model() |> model_or_new(provider, id)
    capabilities = model.capabilities || %{}

    if capabilities[:embeddings] in [nil, false],
      do: %{model | capabilities: Map.put(capabilities, :embeddings, true)},
      else: model
  end

  @doc "Whether the provider can say the meaning of texts."
  @spec embeds?(t()) :: boolean()
  def embeds?(%__MODULE__{key: key} = provider),
    do: key in @keyless or embedding_choices(provider) != []

  @doc "Like `model_choices/1`, for the models that give the meaning of texts."
  @spec embedding_choices(t()) :: [{String.t(), String.t()}]
  def embedding_choices(%__MODULE__{key: key}) do
    key
    |> LLMDB.models()
    |> Enum.filter(&embedding?/1)
    |> Enum.map(&{&1.id, about(&1)})
    |> Enum.sort()
  end

  defp embedding?(model) do
    (model.capabilities || %{})[:embeddings] not in [nil, false] and not model.retired and
      ReqLLM.ProviderDispatch.executable?(model)
  end

  defp explicit_base_url(%{key: key}) when key in @picks_base_url, do: nil
  defp explicit_base_url(provider), do: provider.default_base_url

  defp cast_options(provider, values) do
    with {:error, _messages} <- ProviderOptions.cast(provider.key, values),
         do: {:error, :invalid_options}
  end

  @doc """
  Reads headers written as `Name: value`, one per line.

      iex> Blackboex.LLM.Providers.parse_headers("X-Team: a\\nX-Env: b")
      {:ok, [{"x-team", "a"}, {"x-env", "b"}]}
  """
  @spec parse_headers(String.t()) :: {:ok, [{String.t(), String.t()}]} | :error
  def parse_headers(text) do
    lines = text |> String.split(["\r\n", "\n"]) |> Enum.reject(&(String.trim(&1) == ""))

    headers =
      Enum.map(
        lines,
        &Regex.run(~r/\A([!#$%&'*+.^_`|~0-9A-Za-z-]+):([^\x00-\x08\x0a-\x1f\x7f]*)\z/, &1)
      )

    if Enum.any?(headers, &is_nil/1),
      do: :error,
      else:
        {:ok, for([_, name, value] <- headers, do: {String.downcase(name), String.trim(value)})}
  end

  @doc """
  Limits `wanted` output tokens to what the model accepts.

  Returns `nil`, which leaves the limit to the provider, when the catalog does not know it.
  Claude requires a limit, so it always gets one: ReqLLM would ask for 1,024 tokens.
  """
  @spec max_tokens(String.t() | LLMDB.Model.t(), pos_integer()) :: pos_integer() | nil
  def max_tokens(model, wanted) do
    case ReqLLM.model(model) do
      {:ok, %{limits: %{output: output, context: context}}}
      when is_integer(output) and is_integer(context) and output < context ->
        min(output, wanted)

      {:ok, %{provider: provider, id: id}} ->
        if provider == :anthropic or (provider in @claude_too and id =~ "claude"), do: wanted

      _unknown ->
        nil
    end
  end

  @doc "Whether the catalog says that a model reads PDF files."
  @spec reads_pdf?(String.t() | LLMDB.Model.t()) :: boolean()
  def reads_pdf?(model) do
    case ReqLLM.model(model) do
      {:ok, %{modalities: %{input: input}}} when is_list(input) -> :pdf in input
      _unknown -> false
    end
  end

  @doc """
  Extra provider options for calls that return an object.

  ReqLLM can ask for it with a tool that the model must call, and the newest Claude models refuse
  that (HTTP 400). So Claude always gets the schema as the format of its answer. In Azure, ReqLLM
  has no such option.

  DeepSeek only obeys that tool when it does not think first: while it thinks it can write a text in
  its place, and its documentation says that it will refuse.
  """
  @spec object_options(atom(), String.t()) :: keyword()
  def object_options(:anthropic, _model), do: [anthropic_structured_output_mode: :json_schema]

  def object_options(:deepseek, _model), do: [thinking: %{type: "disabled"}]

  def object_options(provider, model)
      when provider in [:amazon_bedrock, :google_vertex, :openrouter] do
    cond do
      not String.contains?(model, "claude") -> []
      provider == :openrouter -> [openrouter_structured_output_mode: :json_schema]
      true -> [anthropic_structured_output_mode: :json_schema]
    end
  end

  def object_options(_provider, _model), do: []

  # ── Catalog ────────────────────────────────────────────────────

  defp load do
    native = ReqLLM.Providers.list()
    gateway = Enum.map(LLMDB.providers(), & &1.id) -- native

    (Enum.filter(native -- @no_text, &native_text?/1) ++ Enum.filter(gateway, &gateway_text?/1))
    |> Enum.map(&build/1)
    |> Enum.sort_by(&String.downcase(&1.name))
  end

  # A provider with no models in the catalog takes any model id (Ollama, for example)
  defp native_text?(key) do
    case LLMDB.models(key) do
      [] -> true
      models -> Enum.any?(models, &chat?/1)
    end
  end

  # ReqLLM calls these only when the catalog says how
  defp gateway_text?(key), do: key |> LLMDB.models() |> Enum.any?(&usable?/1)

  defp usable?(model) do
    chat?(model) and not model.retired and
      ReqLLM.ProviderDispatch.executable?(model)
  end

  defp chat?(model), do: get_in(model.capabilities || %{}, [:chat]) == true

  defp build(key) do
    info =
      case LLMDB.provider(key) do
        {:ok, provider} -> provider
        {:error, _reason} -> %{name: nil, doc: nil}
      end

    %__MODULE__{
      id: Atom.to_string(key),
      key: key,
      name: @names[key] || info.name || Atom.to_string(key),
      docs_url: info.doc,
      default_base_url: default_base_url(key),
      base_url_required: key in [:azure, :vllm],
      fields: fields(key) ++ [@headers],
      any_of: Map.get(@any_of, key, []),
      options: ProviderOptions.list(key)
    }
  end

  defp fields(key) do
    default = if key in @keyless, do: @optional_api_key, else: @api_key
    Map.get(@fields, key, [default])
  end

  # Some addresses are templates, such as "https://{region}...": only ReqLLM can fill them
  defp default_base_url(key) do
    with {:ok, module} <- ReqLLM.Providers.get(key),
         url when url != "" <- module.default_base_url(),
         false <- String.contains?(url, "{") do
      url
    else
      _ -> nil
    end
  end

  # ── Credentials ────────────────────────────────────────────────

  defp credentials(provider, values) do
    given =
      for %{name: name} <- provider.fields,
          value = values[Atom.to_string(name)],
          value not in [nil, ""],
          do: {name, credential(name, value)}

    cond do
      provider.key in @keyless -> Keyword.put_new(given, :api_key, @no_key)
      provider.key in @oauth and given[:access_token] -> Keyword.put(given, :auth_mode, :oauth)
      true -> given
    end
  end

  # As text, ReqLLM would also take it as the path of a file on the server
  defp credential(:service_account_json, value), do: Jason.decode!(value)

  defp credential(:headers, value) do
    {:ok, headers} = parse_headers(value)
    headers
  end

  defp credential(_name, value), do: value

  defp put_headers(opts, _key, nil), do: opts

  defp put_headers(opts, key, headers) do
    opts = Keyword.put(opts, :req_http_options, headers: headers)

    if key in @headers_by_hook,
      do: Keyword.put(opts, :on_finch_request, &replace_headers(&1, headers)),
      else: opts
  end

  defp replace_headers(request, headers) do
    names = Enum.map(headers, &elem(&1, 0))
    kept = Enum.reject(request.headers, fn {name, _} -> String.downcase(name) in names end)
    %{request | headers: kept ++ headers}
  end

  # ── Model ──────────────────────────────────────────────────────

  defp model_spec(provider, id, changes) do
    known = ReqLLM.model("#{provider.id}:#{id}")

    cond do
      changes != [] -> known |> model_or_new(provider, id) |> change_model(changes)
      silent_about_streaming?(known) -> declare_streaming(elem(known, 1))
      true -> nil
    end
  end

  defp model_or_new({:ok, model}, _provider, _id), do: declare_streaming(model)

  defp model_or_new({:error, _reason}, provider, id),
    do: LLMDB.Model.new!(%{provider: provider.key, id: id})

  # The gateways of the catalog follow the protocol of OpenAI, with streaming. ReqLLM refuses
  # to stream when the catalog says nothing about it.
  defp silent_about_streaming?({:ok, model}), do: declare_streaming(model) != model
  defp silent_about_streaming?({:error, _reason}), do: false

  defp declare_streaming(model) do
    streaming = get_in(model.capabilities || %{}, [:streaming]) || %{}

    if match?({:ok, _module}, ReqLLM.Providers.get(model.provider)) or streaming[:text] == true do
      model
    else
      capabilities =
        Map.put(model.capabilities || %{}, :streaming, Map.put(streaming, :text, true))

      %{model | capabilities: capabilities}
    end
  end

  defp change_model(model, changes) do
    limits = present(context: changes[:context_window], output: changes[:output_limit])
    prices = present(input: changes[:input_price], output: changes[:output_price])

    model = %{model | limits: Map.merge(model.limits || %{}, limits)}

    if prices == %{}, do: model, else: change_prices(model, Map.merge(model.cost || %{}, prices))
  end

  # ReqLLM reads the components and not `cost`. Without one for each kind of token of an answer it
  # gives no cost at all, so what comes from a cache costs the same as the rest of the input
  defp change_prices(model, cost) do
    rates = [
      {"token.input", cost[:input]},
      {"token.output", cost[:output]},
      {"token.cache_read", cost[:cache_read] || cost[:input]},
      {"token.cache_write", cost[:cache_write] || cost[:input]}
    ]

    components =
      for {id, rate} <- rates,
          rate != nil,
          do: %{id: id, kind: "token", unit: "token", per: 1_000_000, rate: rate}

    %{model | cost: cost, pricing: %{currency: "USD", components: components}}
  end

  defp present(values), do: for({key, value} <- values, value != nil, into: %{}, do: {key, value})

  defp put_present(opts, _key, value) when value in [nil, []], do: opts
  defp put_present(opts, key, value), do: Keyword.put(opts, key, value)
end
