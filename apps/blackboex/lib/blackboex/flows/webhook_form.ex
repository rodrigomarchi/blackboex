defmodule Blackboex.Flows.WebhookForm do
  @moduledoc """
  The input of a flow from a request with a form (`multipart/form-data`), which is how other
  systems send files. A form only has texts, so the fields of the Start step say what each one is.
  A text that does not fit stays as it is, and the Start step explains it.
  """

  alias Blackboex.Files
  alias Blackboex.Files.Upload
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow

  @doc "`params` has texts, maps, lists and `%Upload{}`. The files are saved in the project."
  @spec input(Flow.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def input(flow, params) do
    with {:ok, params} <- save(params, flow.project_id),
         do: {:ok, read(params, Flows.payload_schema(flow))}
  end

  # ── Files ────────────────────────────────────────────────────

  defp save(%Upload{} = upload, project_id) do
    case Files.store(project_id, upload, %{source: "webhook"}) do
      {:ok, file} -> {:ok, Files.reference(file)}
      {:error, problem} -> {:error, "the file #{upload.name} #{problem}"}
    end
  end

  defp save(%{} = map, project_id) do
    save_each(map, %{}, fn {key, value}, saved ->
      with {:ok, value} <- save(value, project_id), do: {:ok, Map.put(saved, key, value)}
    end)
  end

  defp save(list, project_id) when is_list(list) do
    list
    |> Enum.reverse()
    |> save_each([], fn value, saved ->
      with {:ok, value} <- save(value, project_id), do: {:ok, [value | saved]}
    end)
  end

  defp save(text, _project_id), do: {:ok, text}

  defp save_each(items, start, fun) do
    Enum.reduce_while(items, {:ok, start}, fn item, {:ok, saved} ->
      case fun.(item, saved) do
        {:ok, saved} -> {:cont, {:ok, saved}}
        error -> {:halt, error}
      end
    end)
  end

  # ── Texts ────────────────────────────────────────────────────

  defp read(params, schema) do
    Enum.reduce(schema, params, fn %{"name" => name} = field, params ->
      case params do
        %{^name => value} -> Map.put(params, name, value(value, field))
        _missing -> params
      end
    end)
  end

  defp value(%{} = map, %{"type" => "object"} = field), do: read(map, field["fields"] || [])

  # One file for a field that takes many
  defp value(%{"file_id" => _id} = file, %{"type" => "array"}), do: [file]

  defp value(text, %{"type" => "boolean"}) when text in ~w(true false), do: text == "true"

  defp value(text, %{"type" => type})
       when is_binary(text) and type in ~w(integer float array object) do
    case Jason.decode(text) do
      {:ok, value} -> value
      {:error, _reason} -> text
    end
  end

  defp value(value, _field), do: value
end
