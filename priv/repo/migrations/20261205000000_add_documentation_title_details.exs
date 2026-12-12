defmodule Devloom.Repo.Migrations.AddDocumentationTitleDetails do
  use Ecto.Migration

  def change do
    alter table(:documentation_pages) do
      add :emoji, :string
      add :status, :string
    end

    alter table(:documentation_images) do
      add :header, :boolean, default: false, null: false
    end

    create unique_index(:documentation_images, [:page_id],
             name: :documentation_images_one_header_per_page,
             where: "header"
           )
  end
end
