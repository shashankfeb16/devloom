defmodule Devloom.Repo.Migrations.AddDocumentationAppearance do
  use Ecto.Migration

  def change do
    alter table(:documentation_pages) do
      add :title_alignment, :string, null: false, default: "left"
      add :page_width, :string, null: false, default: "narrow"
      add :cover_preset, :string
    end
  end
end
