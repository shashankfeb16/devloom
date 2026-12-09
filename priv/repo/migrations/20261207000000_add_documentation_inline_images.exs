defmodule Devloom.Repo.Migrations.AddDocumentationInlineImages do
  use Ecto.Migration

  def change do
    alter table(:documentation_images) do
      add :inline_key, :string
    end

    create unique_index(:documentation_images, [:page_id, :inline_key])
  end
end
