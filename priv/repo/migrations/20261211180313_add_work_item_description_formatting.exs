defmodule Devloom.Repo.Migrations.AddWorkItemDescriptionFormatting do
  use Ecto.Migration

  def change do
    alter table(:work_items) do
      add :description_formatting, :text
    end
  end
end
