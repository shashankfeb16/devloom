defmodule Devloom.Repo.Migrations.AddBlogFeatures do
  use Ecto.Migration

  def change do
    alter table(:documentation_pages) do
      add :kind, :string, default: "page", null: false
      add :chart, :text
    end

    create table(:documentation_images) do
      add :page_id, references(:documentation_pages, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :mime, :string, null: false
      add :bytes, :binary, null: false
    end

    create index(:documentation_images, [:page_id])

    create table(:documentation_mention_emails) do
      add :page_id, references(:documentation_pages, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :revision, :integer, null: false
      add :available_at, :utc_datetime, null: false
    end

    create index(:documentation_mention_emails, [:available_at])
  end
end
