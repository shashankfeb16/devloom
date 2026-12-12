defmodule Devloom.Repo.Migrations.CreateDocumentationTemplates do
  use Ecto.Migration

  def change do
    create table(:documentation_templates) do
      add :workspace_id, references(:workspaces, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :type, :string, null: false
      add :body, :text, null: false
    end

    create index(:documentation_templates, [:workspace_id])

    create table(:documentation_template_stars) do
      add :workspace_id, references(:workspaces, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :key, :string, null: false
    end

    create unique_index(:documentation_template_stars, [:workspace_id, :user_id, :key])
  end
end
