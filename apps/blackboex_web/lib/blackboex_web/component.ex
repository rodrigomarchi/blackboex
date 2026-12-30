defmodule BlackboexWeb.Component do
  @moduledoc false

  defmacro __using__(_opts) do
    quote do
      use Phoenix.Component

      import BlackboexWeb.ComponentHelpers

      alias Phoenix.LiveView.JS

      defp classes(input), do: merge_classes(input)
    end
  end
end
