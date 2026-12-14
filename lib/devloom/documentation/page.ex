defmodule Devloom.Documentation.Page do
  use Ecto.Schema
  import Ecto.Changeset

  schema "documentation_pages" do
    belongs_to :workspace, Devloom.Workspaces.Workspace
    field :title, :string
    field :kind, :string, default: "page"
    field :chart, :string
    field :section, :string, default: "General"
    field :body, :string, default: ""
    field :emoji, :string
    field :status, :string
    field :title_alignment, :string, default: "left"
    field :page_width, :string, default: "narrow"
    field :cover_preset, :string
    field :revision, :integer, default: 1
    field :public_token, :string, redact: true
    timestamps(type: :utc_datetime)
  end

  def changeset(page, attrs) do
    page
    |> cast(attrs, [
      :title,
      :section,
      :body,
      :kind,
      :chart,
      :emoji,
      :status,
      :title_alignment,
      :page_width,
      :cover_preset
    ])
    |> validate_length(:emoji, max: 8)
    |> validate_length(:status, max: 32)
    |> validate_inclusion(:title_alignment, ~w(left center))
    |> validate_inclusion(:page_width, ~w(narrow wide max))
    |> validate_inclusion(:cover_preset, ~w(spectrum tide dusk citrus bloom))
    |> validate_inclusion(:kind, ["page", "blog"])
    |> validate_length(:chart, max: 2000)
    |> validate_change(:chart, fn :chart, value ->
      if chart_rows(value) == :invalid,
        do: [
          chart:
            "Use up to 20 lines with a label and a nonnegative whole number, such as Design, 12."
        ],
        else: []
    end)
    |> validate_required([:title, :section])
    |> validate_length(:title, max: 160)
    |> validate_length(:section, max: 80)
    |> validate_length(:body, max: 100_000)
  end

  def chart_rows(nil), do: []

  def chart_rows(value) do
    rows =
      for line <- String.split(value, ~r/\R/, trim: true) do
        case Regex.run(~r/^\s*([^,]{1,80}),\s*(\d{1,9})\s*$/u, line) do
          [_, label, number] -> {String.trim(label), String.to_integer(number)}
          _ -> :invalid
        end
      end

    if length(rows) <= 20 && Enum.all?(rows, &match?({label, _} when label != "", &1)),
      do: rows,
      else: :invalid
  end
end
