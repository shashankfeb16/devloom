defmodule Devloom.Repo.Migrations.CreateDocumentationPages do
  use Ecto.Migration

  def change do
    create table(:documentation_pages) do
      add :workspace_id, references(:workspaces, on_delete: :delete_all), null: false
      add :title, :string, null: false
      add :section, :string, null: false
      add :body, :text, null: false, default: ""
      add :revision, :integer, null: false, default: 1
      timestamps(type: :utc_datetime)
    end

    create index(:documentation_pages, [:workspace_id, :section, :title])
  end
end
