defmodule Devloom.Repo.Migrations.AddWorkItemAssigneeMembership do
  use Ecto.Migration

  def change do
    alter table(:work_items) do
      add :assignee_membership_id, references(:workspace_memberships, on_delete: :nilify_all)
    end

    create index(:work_items, [:assignee_membership_id])
  end
end
