defmodule Devloom.Repo.Migrations.CreateWorkItemAttachments do
  use Ecto.Migration

  def change do
    create table(:work_item_attachments) do
      add :work_item_id, references(:work_items, on_delete: :delete_all), null: false
      add :filename, :string, null: false
      add :content, :binary, null: false
    end

    create index(:work_item_attachments, [:work_item_id])
  end
end
