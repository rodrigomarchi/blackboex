defmodule Blackboex.JsonSchemaTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.JsonSchema

  test "fields of a flow" do
    fields = [
      %{"name" => "name", "type" => "string", "required" => true},
      %{"name" => "score", "type" => "float", "required" => true, "constraints" => %{"max" => 5}},
      %{"name" => "age", "type" => "integer"},
      %{"name" => "kind", "type" => "string", "constraints" => %{"enum" => ["a", "b"]}},
      %{
        "name" => "items",
        "type" => "array",
        "required" => true,
        "constraints" => %{
          "item_type" => "object",
          "min_items" => 1,
          "item_fields" => [%{"name" => "id", "type" => "integer", "required" => true}]
        }
      }
    ]

    assert JsonSchema.from_fields(fields) == %{
             "type" => "object",
             "additionalProperties" => false,
             "required" => ["name", "score", "items"],
             "properties" => %{
               "name" => %{"type" => "string"},
               "score" => %{"type" => "number", "description" => "at most 5"},
               "age" => %{"type" => ["integer", "null"]},
               "kind" => %{"type" => ["string", "null"], "enum" => ["a", "b", nil]},
               "items" => %{
                 "type" => "array",
                 "description" => "at least 1 items",
                 "items" => %{
                   "type" => "object",
                   "additionalProperties" => false,
                   "required" => ["id"],
                   "properties" => %{"id" => %{"type" => "integer"}}
                 }
               }
             }
           }
  end

  test "params of an API" do
    assert JsonSchema.from_params(nil) == %{"type" => "object"}

    assert JsonSchema.from_params(%{"n" => "integer", "x" => "float", "s" => "date"}) == %{
             "type" => "object",
             "properties" => %{
               "n" => %{"type" => "integer"},
               "x" => %{"type" => "number"},
               "s" => %{"type" => "string"}
             }
           }
  end
end
