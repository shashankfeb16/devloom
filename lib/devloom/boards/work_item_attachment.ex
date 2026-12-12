defmodule Devloom.Boards.WorkItemAttachment do
  @moduledoc "A file uploaded when a work item is created."
  use Ecto.Schema

  schema "work_item_attachments" do
    field :filename, :string
    field :content, :binary, load_in_query: false

    belongs_to :work_item, Devloom.Boards.WorkItem
  end

  def max_entries, do: 5
  def max_file_size, do: 10 * 1024 * 1024

  def safe_filename(name) do
    name =
      name
      |> String.replace("\\", "/")
      |> Path.basename()
      |> String.replace(~r/[\x00-\x1F\x7F]/u, "")
      |> String.trim()
      |> String.codepoints()
      |> Enum.take(255)
      |> IO.iodata_to_binary()

    if name in ["", "/", ".", ".."], do: "attachment", else: name
  end
end
