defmodule Blackboex.Interfaces.FormFieldsTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  import Blackboex.Samples.FlowTemplates.Builder, only: [field: 3, field: 4]

  alias Blackboex.Interfaces.FormField
  alias Blackboex.Interfaces.FormFields

  defp object(name, required, fields),
    do: name |> field("object", required) |> Map.put("fields", fields)

  defp build(schema, values, saved \\ []),
    do: FormFields.build_input(schema, FormFields.resolve(schema, saved), values)

  describe "resolve/2" do
    test "chooses a type from the rules and the name" do
      schema = [
        field("full_name", "string", true),
        field("work_email", "string", false),
        field("message", "string", false),
        field("bio", "string", false, %{"max_length" => 500}),
        field("start_date", "string", false),
        field("plan", "string", false, %{"enum" => ["free", "paid"]}),
        field("age", "integer", false),
        field("score", "float", false),
        field("agree", "boolean", false),
        field("tags", "array", false, %{"item_type" => "string"}),
        field("lines", "array", false, %{"item_type" => "object"}),
        field("extra", "object", false)
      ]

      fields = FormFields.resolve(schema, [])

      assert Enum.map(fields, & &1.type) ==
               ~w(text email long_text long_text date choice number number boolean list json json)

      assert %{label: "Full name", required: true, types: ["text", "long_text", "email" | _]} =
               hd(fields)

      assert Enum.at(fields, 5).options == ["free", "paid"]
    end

    test "an object is a group, and its fields are required only when it is" do
      city = field("city", "string", true)
      schema = [object("home", true, [city]), object("work", false, [city])]

      assert [
               %{name: "home.city", label: "Home: city", required: true},
               %{name: "work.city", required: false}
             ] = FormFields.resolve(schema, [])
    end

    test "keeps what was saved, but a required field is never hidden" do
      schema = [field("name", "string", true), field("phone", "string", false)]

      saved = [
        %FormField{name: "name", type: "number", label: "Who are you?", hidden: true},
        %FormField{name: "phone", type: "long_text", help: "With country code", hidden: true},
        %FormField{name: "gone", type: "text"}
      ]

      assert [
               %{label: "Who are you?", type: "text", hidden: false},
               %{label: "Phone", type: "long_text", help: "With country code", hidden: true}
             ] = FormFields.resolve(schema, saved)
    end

    test "a flow without fields has a form without fields",
      do: assert(FormFields.resolve([], []) == [])
  end

  describe "build_input/3" do
    test "turns texts into the types of the flow" do
      schema = [
        field("name", "string", true),
        field("age", "integer", false),
        field("agree", "boolean", false),
        field("tags", "array", false, %{"item_type" => "string"}),
        field("sizes", "array", false, %{"item_type" => "integer"}),
        object("home", false, [field("city", "string", true), field("zip", "string", false)])
      ]

      values = %{
        "name" => "Ana",
        "age" => "31",
        "agree" => "true",
        "tags" => "a\n\n b \n",
        "sizes" => "1\n2",
        "home.city" => "Recife"
      }

      assert build(schema, values) ==
               {:ok,
                %{
                  "name" => "Ana",
                  "age" => 31,
                  "agree" => true,
                  "tags" => ["a", "b"],
                  "sizes" => [1, 2],
                  "home" => %{"city" => "Recife"}
                }}
    end

    test "leaves out what is empty" do
      schema = [
        field("name", "string", false),
        field("age", "integer", false),
        object("home", false, [field("city", "string", true)])
      ]

      assert build(schema, %{"name" => "", "home.city" => ""}) == {:ok, %{}}
    end

    test "says what is wrong in the words of the person" do
      schema = [
        field("name", "string", true),
        field("email", "string", false),
        field("age", "integer", false, %{"min" => 18}),
        field("people", "integer", false),
        field("sizes", "array", false, %{"item_type" => "integer"}),
        field("code", "string", false, %{"pattern" => "^[A-Z]+$"}),
        object("home", true, [field("city", "string", true)])
      ]

      values = %{
        "email" => "ana",
        "age" => "7",
        "people" => "2.5",
        "sizes" => "1\nx",
        "code" => "abc"
      }

      assert build(schema, values) ==
               {:error,
                %{
                  "name" => "is required",
                  "email" => "is not a valid email",
                  "age" => "must be at least 18",
                  "people" => "must be a whole number",
                  "sizes" => "must have one number in each line",
                  "code" => "is not in the expected format",
                  "home.city" => "is required"
                }}
    end

    test "ignores what the form does not ask" do
      schema = [field("name", "string", true), field("role", "string", false)]
      saved = [%FormField{name: "role", type: "text", hidden: true}]

      assert build(schema, %{"name" => "Ana", "role" => "admin", "x" => "1"}, saved) ==
               {:ok, %{"name" => "Ana"}}
    end
  end

  test "values/2 reads an input by the name of each field" do
    schema = [
      field("name", "string", true),
      object("home", false, [field("city", "string", true)])
    ]

    fields = FormFields.resolve(schema, [])

    assert FormFields.values(fields, %{"name" => "Ana", "home" => %{"city" => "Recife"}}) ==
             %{"name" => "Ana", "home.city" => "Recife"}

    assert FormFields.values(fields, %{"home" => "?"}) == %{"name" => nil, "home.city" => nil}
  end
end
