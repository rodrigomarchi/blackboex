defmodule Blackboex.Apis.FileNames do
  @moduledoc """
  The names of the files that a person adds to an API: where each kind goes, and what it starts with.

  A person writes `Price Rules`, and the file is `/src/price_rules.ex`.
  """

  alias Blackboex.LLM.SecurityConfig

  @type kind :: :source | :test | :doc

  @folders %{source: "/src", test: "/test", doc: "/docs"}
  @max_length 60

  @doc "The path of a new file of this kind."
  @spec new_path(kind(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def new_path(kind, name), do: path(kind, Map.fetch!(@folders, kind), name)

  @doc "The path of a file with another name, in the same folder."
  @spec renamed_path(String.t(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def renamed_path(path, name), do: path(kind(path), Path.dirname(path), name)

  @doc "What a new file starts with."
  @spec starter(String.t()) :: String.t()
  def starter(path) do
    name = path |> Path.basename() |> Path.rootname()
    starter(kind(path), name)
  end

  defp starter(:source, name) do
    """
    defmodule #{Macro.camelize(name)} do
      @moduledoc "Called in the other files as #{Macro.camelize(name)}.total(2, 10)."

      @doc "The price of everything."
      @spec total(number(), number()) :: number()
      def total(quantity, price), do: quantity * price
    end
    """
  end

  defp starter(:test, name) do
    """
    defmodule #{Macro.camelize(name)} do
      use ExUnit.Case

      # Call the code as the API does: Handler.handle(%{"n" => 1})
      test "says what it checks" do
        assert Enum.sum([1, 2]) == 3
      end
    end
    """
  end

  defp starter(:doc, name),
    do: "# #{name |> String.replace("_", " ") |> String.capitalize()}\n"

  defp kind(path) do
    cond do
      String.ends_with?(path, ".md") -> :doc
      String.starts_with?(path, "/test") -> :test
      true -> :source
    end
  end

  defp path(kind, folder, name) do
    with {:ok, name} <- file_name(name),
         :ok <- free(kind, name) do
      {:ok, Path.join(folder, name <> ending(kind, name))}
    end
  end

  defp file_name(name) do
    name =
      name
      |> String.trim()
      |> String.replace(~r/\.(ex|exs|md)$/, "")
      |> String.normalize(:nfd)
      |> String.replace(~r/\p{Mn}/u, "")
      |> Macro.underscore()
      |> String.replace(~r/[^a-z0-9]+/, "_")
      |> String.trim("_")

    if name =~ ~r/^[a-z]/ and String.length(name) <= @max_length,
      do: {:ok, name},
      else: {:error, "Starts with a letter, and has up to #{@max_length} letters and numbers"}
  end

  # The code could not use the module of Elixir any more
  defp free(:source, name) do
    module = Macro.camelize(name)

    if module in SecurityConfig.allowed_modules() or module in SecurityConfig.prohibited_modules(),
      do: {:error, "Elixir already has #{module}: choose another name"},
      else: :ok
  end

  defp free(_kind, _name), do: :ok

  defp ending(:doc, _name), do: ".md"
  defp ending(:source, _name), do: ".ex"
  defp ending(:test, name), do: if(String.ends_with?(name, "_test"), do: ".ex", else: "_test.ex")
end
