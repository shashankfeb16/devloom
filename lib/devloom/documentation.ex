defmodule Devloom.Documentation do
  @moduledoc "Workspace documentation, organized into named sections."
  import Ecto.Query
  alias Devloom.Documentation.Page
  alias Devloom.Repo
  alias Devloom.Workspaces.Membership

  def list_pages(scope) do
    Repo.all(
      from p in pages(scope),
        order_by: [p.section, p.title, p.id],
        select: %{
          id: p.id,
          title: p.title,
          section: p.section,
          kind: p.kind,
          inserted_at: p.inserted_at,
          updated_at: p.updated_at
        }
    )
  end

  def get_page(scope, id) do
    case Ecto.Type.cast(:id, id) do
      {:ok, id} when is_integer(id) and id > 0 and id <= 9_223_372_036_854_775_807 ->
        Repo.one(from p in pages(scope), where: p.id == ^id)

      _ ->
        nil
    end
  end

  defp pages(scope) do
    from p in Page,
      join: m in Membership,
      on: m.workspace_id == p.workspace_id,
      where: p.workspace_id == ^scope.workspace.id and m.user_id == ^scope.user.id
  end

  def set_public_link(scope, %Page{} = page, enabled?) do
    token = if enabled?, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

    query =
      from [p, m] in pages(scope),
        where: p.id == ^page.id and m.role in [:owner, :admin]

    query =
      if enabled? do
        from p in query, where: is_nil(p.public_token)
      else
        from p in query, where: p.public_token == ^(page.public_token || "")
      end

    case Repo.update_all(query, set: [public_token: token]) do
      {1, _} ->
        Phoenix.PubSub.broadcast(Devloom.PubSub, topic(scope), :documentation_updated)
        {:ok, token}

      {0, _} ->
        {:error, :unavailable}
    end
  end

  def get_public_page(token), do: Repo.get_by(Page, public_token: token)

  def list_public_images(token) do
    Repo.all(
      from p in Page,
        join: i in "documentation_images",
        on: i.page_id == p.id,
        where: p.public_token == ^token,
        order_by: i.id,
        select: %{id: i.id, name: i.name, header: i.header, inline_key: i.inline_key}
    )
  end

  def get_public_image(token, id) do
    with {:ok, id} when id > 0 and id <= 9_223_372_036_854_775_807 <- Ecto.Type.cast(:id, id) do
      Repo.one(
        from p in Page,
          join: i in "documentation_images",
          on: i.page_id == p.id,
          where: p.public_token == ^token and i.id == ^id,
          select: {i.mime, i.bytes}
      )
    else
      _ -> nil
    end
  end

  def list_images(scope, page_id) do
    Repo.all(
      from p in pages(scope),
        join: i in "documentation_images",
        on: i.page_id == p.id,
        where: p.id == ^page_id,
        order_by: i.id,
        select: %{id: i.id, name: i.name, header: i.header, inline_key: i.inline_key}
    )
  end

  def get_image(scope, id) do
    with {:ok, id} when id > 0 and id <= 9_223_372_036_854_775_807 <- Ecto.Type.cast(:id, id) do
      Repo.one(
        from p in pages(scope),
          join: i in "documentation_images",
          on: i.page_id == p.id,
          where: i.id == ^id,
          select: {i.mime, i.bytes}
      )
    else
      _ -> nil
    end
  end

  def inline_image_keys(body) do
    Regex.scan(~r/^\[\[image:([a-f0-9]{32})\]\]\r?$/m, body || "", capture: :all_but_first)
    |> List.flatten()
  end

  def save(scope, %Page{} = page, attrs, images \\ [], removed \\ []) do
    result =
      Repo.transaction(fn ->
        member =
          Repo.one(
            from m in Membership,
              where: m.workspace_id == ^scope.workspace.id and m.user_id == ^scope.user.id,
              lock: "FOR SHARE"
          )

        if is_nil(member), do: Repo.rollback(:forbidden)

        changeset =
          if page.id do
            current = get_page(scope, page.id) || Repo.rollback(:forbidden)
            if current.revision != page.revision, do: Repo.rollback(:stale)
            current |> Page.changeset(attrs) |> Ecto.Changeset.optimistic_lock(:revision)
          else
            Page.changeset(%Page{workspace_id: scope.workspace.id}, attrs)
          end

        case Repo.insert_or_update(changeset, stale_error_field: :revision) do
          {:ok, saved} ->
            inline_keys = inline_image_keys(saved.body)

            Repo.delete_all(
              from i in "documentation_images",
                where:
                  i.page_id == ^saved.id and not is_nil(i.inline_key) and
                    i.inline_key not in ^inline_keys
            )

            images =
              Enum.filter(images, &(is_nil(&1[:inline_key]) or &1[:inline_key] in inline_keys))

            if removed != [] do
              Repo.delete_all(
                from i in "documentation_images",
                  where: i.page_id == ^saved.id and i.id in ^removed
              )
            end

            if Enum.any?(images, & &1[:header]) do
              Repo.delete_all(
                from i in "documentation_images", where: i.page_id == ^saved.id and i.header
              )
            end

            if images != [] do
              attachments = Enum.count(list_images(scope, saved.id), &(!&1.header))

              if attachments + Enum.count(images, &(!&1[:header])) > 8 do
                Repo.rollback(
                  Ecto.Changeset.add_error(
                    changeset,
                    :body,
                    "A page can contain up to eight attachments."
                  )
                )
              end

              Repo.insert_all(
                "documentation_images",
                Enum.map(
                  images,
                  &(&1
                    |> Map.put(:page_id, saved.id)
                    |> Map.put_new(:header, false)
                    |> Map.put_new(:inline_key, nil))
                )
              )
            end

            queue_mentions(scope, saved, changeset.data.body)
            saved

          {:error, changeset} ->
            if changeset.errors[:revision], do: Repo.rollback(:stale)
            Repo.rollback(changeset)
        end
      end)

    if match?({:ok, _}, result) do
      Phoenix.PubSub.broadcast(Devloom.PubSub, topic(scope), :documentation_updated)
    end

    result
  end

  def delete(scope, %Page{id: id, revision: revision}) when is_integer(id) do
    query = from p in pages(scope), where: p.id == ^id and p.revision == ^revision

    case Repo.delete_all(query) do
      {1, _} ->
        Phoenix.PubSub.broadcast(Devloom.PubSub, topic(scope), :documentation_updated)
        :ok

      {0, _} ->
        {:error, :unavailable}
    end
  end

  def topic(scope), do: "workspace:#{scope.workspace.id}:documentation"

  defp mentions(body) do
    Regex.scan(~r/@\{([^{}\s]+@[^{}\s]+)\}/u, body || "", capture: :all_but_first)
    |> MapSet.new(fn [email] -> String.downcase(email) end)
  end

  defp queue_mentions(scope, page, previous_body) do
    added = MapSet.difference(mentions(page.body), mentions(previous_body))

    if MapSet.size(added) > 0 do
      now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

      rows =
        for member <- Devloom.Workspaces.list_members(scope),
            member.user_id != scope.user.id,
            member.user.email in added do
          %{user_id: member.user_id, page_id: page.id, revision: page.revision, available_at: now}
        end

      Repo.insert_all("documentation_mention_emails", rows)
    end
  end
end
