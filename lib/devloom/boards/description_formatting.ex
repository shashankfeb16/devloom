defmodule Devloom.Boards.DescriptionFormatting do
  @moduledoc false
  import Ecto.Changeset

  @font_families [
    "Arial, Helvetica, sans-serif",
    "Georgia, serif",
    "'Courier New', Courier, monospace"
  ]
  @font_sizes ~w(tiny small big huge)
  @max_formatting_bytes 180_000

  def apply(changeset) do
    case fetch_change(changeset, :description_formatting) do
      {:ok, formatting} when is_binary(formatting) ->
        case to_plain_text(formatting) do
          {:ok, text} -> put_change(changeset, :description, text)
          :error -> add_error(changeset, :description, "contains unsupported formatting")
        end

      :error ->
        if changed?(changeset, :description),
          do: put_change(changeset, :description_formatting, nil),
          else: changeset

      {:ok, nil} ->
        changeset
    end
  end

  defp to_plain_text(json) when byte_size(json) <= @max_formatting_bytes do
    with {:ok, paragraphs} when is_list(paragraphs) <- Jason.decode(json),
         true <- Enum.all?(paragraphs, &valid_paragraph?/1) do
      text =
        Enum.map_join(paragraphs, "\n", fn paragraph ->
          Enum.map_join(paragraph, "", fn [text, _attributes] -> text end)
        end)

      {:ok, text}
    else
      _ -> :error
    end
  end

  defp to_plain_text(_json), do: :error

  defp valid_paragraph?(paragraph) when is_list(paragraph),
    do: Enum.all?(paragraph, &valid_run?/1)

  defp valid_paragraph?(_paragraph), do: false

  defp valid_run?([text, attributes]) when is_binary(text) and is_map(attributes) do
    not String.contains?(text, <<0>>) and
      Enum.all?(attributes, fn
        {"fontFamily", font} -> font in @font_families
        {"fontSize", size} -> size in @font_sizes
        {style, true} -> style in ~w(bold italic underline strikethrough)
        _ -> false
      end)
  end

  defp valid_run?(_run), do: false
end
