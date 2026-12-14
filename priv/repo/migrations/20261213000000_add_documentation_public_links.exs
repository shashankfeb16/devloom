defmodule Devloom.Repo.Migrations.AddDocumentationPublicLinks do
  use Ecto.Migration

  def change do
    alter table(:documentation_pages) do
      add :public_token, :string
    end

    create unique_index(:documentation_pages, [:public_token])
  end
end
