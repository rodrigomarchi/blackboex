defmodule BlackboexWeb.QrCodeTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias BlackboexWeb.QrCode

  defp digest(text) do
    %{size: size, dark: dark} = QrCode.encode(text)

    {size,
     :sha256
     |> :crypto.hash(inspect(dark, limit: :infinity))
     |> Base.encode16()
     |> binary_part(0, 12)}
  end

  # A real reader read each one of these. To change the module, look at all of them with a phone
  test "makes the pictures that a phone reads" do
    long = String.duplicate("https://x.example/abcdefghijklmnopqrstuvwxyz0123456789?&", 5)
    assert digest("a") == {21, "4094AF5F73C5"}
    assert digest(binary_part(long, 0, 54)) == {33, "038DE29AFFFD"}
    assert digest(binary_part(long, 0, 154)) == {45, "9F8315B28584"}
    assert digest(binary_part(long, 0, 230)) == {53, "6233B47FB886"}
  end

  test "has the three corners and the empty square of a code" do
    %{size: 21, dark: dark} = QrCode.encode("a")
    assert Enum.all?([{0, 0}, {0, 20}, {20, 0}, {3, 3}, {3, 17}, {17, 3}], &(&1 in dark))
    refute {7, 7} in dark
  end
end
