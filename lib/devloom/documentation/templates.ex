defmodule Devloom.Documentation.Templates do
  @moduledoc "Built-in and workspace-authored page and block templates."
  import Ecto.Query
  alias Devloom.Repo

  @external_resource Path.expand("../../../priv/documentation_templates.json", __DIR__)
  @catalog @external_resource |> File.read!() |> Jason.decode!(keys: :atoms)

  def list(scope) do
    custom =
      Repo.all(
        from t in "documentation_templates",
          where: t.workspace_id == ^scope.workspace.id,
          order_by: [t.name, t.id],
          select: %{id: t.id, name: t.name, body: t.body, type: t.type, user_id: t.user_id}
      )

    @catalog ++
      Enum.map(custom, fn t ->
        Map.merge(t, %{
          key: "custom-#{t.id}",
          category: "Workspace",
          icon: "hero-document-text",
          color: "purple",
          featured: false,
          kind: "page"
        })
      end)
  end

  def stars(scope), do: Repo.all(from s in star_query(scope), select: s.key) |> MapSet.new()

  def set_star(scope, key, true),
    do:
      Repo.insert_all(
        "documentation_template_stars",
        [%{workspace_id: scope.workspace.id, user_id: scope.user.id, key: key}],
        on_conflict: :nothing
      )

  def set_star(scope, key, false),
    do: Repo.delete_all(from s in star_query(scope), where: s.key == ^key)

  defp star_query(scope),
    do:
      from(s in "documentation_template_stars",
        where: s.user_id == ^scope.user.id and s.workspace_id == ^scope.workspace.id
      )

  def save(scope, attrs, existing \\ nil) do
    with %{"name" => name, "body" => body, "type" => type}
         when is_binary(name) and is_binary(body) and type in ["page", "block"] <- attrs,
         true <-
           String.length(String.trim(name)) in 1..100 and
             String.length(String.trim(body)) in 1..20_000 do
      values = %{name: String.trim(name), body: body, type: type}

      case existing do
        nil ->
          Repo.insert_all("documentation_templates", [
            Map.merge(values, %{workspace_id: scope.workspace.id, user_id: scope.user.id})
          ])

          :ok

        %{id: id} ->
          query =
            from t in "documentation_templates",
              where:
                t.id == ^id and t.workspace_id == ^scope.workspace.id and
                  t.user_id == ^scope.user.id

          case Repo.update_all(query, set: Map.to_list(values)) do
            {1, _} -> :ok
            _ -> :invalid
          end
      end
    else
      _ -> :invalid
    end
  end

  def delete(scope, %{id: id, user_id: owner, key: key}) when owner == scope.user.id do
    Repo.transaction(fn ->
      Repo.delete_all(
        from t in "documentation_templates",
          where: t.workspace_id == ^scope.workspace.id and t.user_id == ^owner and t.id == ^id
      )

      Repo.delete_all(
        from s in "documentation_template_stars",
          where: s.workspace_id == ^scope.workspace.id and s.key == ^key
      )
    end)
  end

  def delete(_, _), do: :forbidden

  def visible(catalog, tab, category, query, sort, stars, user_id) do
    matches =
      Enum.filter(catalog, fn t ->
        t.type == tab and
          String.contains?(
            String.downcase(t.name <> " " <> t.category),
            String.downcase(String.trim(query))
          ) and
          case category do
            "All" -> true
            "My Templates" -> t[:user_id] == user_id
            "Starred" -> t.key in stars
            "Featured" -> t.featured
            other -> t.category == other
          end
      end)

    if sort == "Name", do: Enum.sort_by(matches, &String.downcase(&1.name)), else: matches
  end
end
