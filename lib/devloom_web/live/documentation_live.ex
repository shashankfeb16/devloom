defmodule DevloomWeb.DocumentationLive do
  use DevloomWeb, :live_view

  alias Devloom.Documentation
  alias Devloom.Documentation.{Page, Templates}
  alias DevloomWeb.DocumentationGallery

  defp status_tone("Rough draft"), do: "amber"
  defp status_tone(status) when status in ["Ready for review", "In review"], do: "green"
  defp status_tone(status) when status in ["Verified", "Complete"], do: "verified"
  defp status_tone(_), do: "blue"

  defp appearance_emoji do
    [
      {"faces", "Faces", "hero-face-smile",
       [
         {"😀", "Grinning face"},
         {"😃", "Happy face"},
         {"😄", "Big smile"},
         {"😁", "Beaming face"},
         {"😆", "Laughing face"},
         {"😂", "Tears of joy"},
         {"🙂", "Slight smile"},
         {"🙃", "Upside-down face"},
         {"😊", "Blushing smile"},
         {"😉", "Wink"},
         {"😇", "Halo"},
         {"😍", "Heart eyes"},
         {"🥰", "Smiling face with hearts"},
         {"😘", "Blowing a kiss"},
         {"😎", "Sunglasses"},
         {"🤩", "Star eyes"},
         {"🥳", "Party face"},
         {"🤔", "Thinking"},
         {"🤗", "Hug"},
         {"🫡", "Salute"},
         {"😮", "Surprise"},
         {"😬", "Grimace"},
         {"🥺", "Pleading face"},
         {"😢", "Crying face"},
         {"😭", "Sobbing"},
         {"😴", "Sleeping face"},
         {"😅", "Nervous laugh"},
         {"🤯", "Mind blown"},
         {"👍", "Thumbs up"},
         {"👋", "Waving hand"},
         {"👏", "Clapping"},
         {"🙌", "Raised hands"}
       ]},
      {"nature", "Nature", "hero-sun",
       [
         {"🌱", "Seedling"},
         {"🌿", "Herb"},
         {"🌻", "Sunflower"},
         {"🌲", "Tree"},
         {"🌈", "Rainbow"},
         {"☀️", "Sun"},
         {"🌙", "Moon"},
         {"⭐", "Star"},
         {"🐝", "Bee"},
         {"🦋", "Butterfly"}
       ]},
      {"activity", "Activities", "hero-trophy",
       [
         {"🎉", "Celebration"},
         {"🎯", "Target"},
         {"🏆", "Trophy"},
         {"🎨", "Palette"},
         {"🎵", "Music note"},
         {"⚽", "Soccer ball"},
         {"🚀", "Rocket"},
         {"✨", "Sparkles"}
       ]},
      {"objects", "Objects", "hero-light-bulb",
       [
         {"💡", "Idea light bulb"},
         {"📄", "Document"},
         {"📌", "Pin"},
         {"📎", "Paper clip"},
         {"📅", "Calendar"},
         {"📚", "Books"},
         {"🛠️", "Tools"},
         {"🔑", "Key"},
         {"💻", "Laptop"}
       ]},
      {"symbols", "Symbols", "hero-heart",
       [
         {"❤️", "Red heart"},
         {"💙", "Blue heart"},
         {"✅", "Check mark"},
         {"❌", "Cross"},
         {"⚠️", "Warning"},
         {"❓", "Question"},
         {"➕", "Plus"},
         {"♻️", "Recycle"}
       ]}
    ]
  end

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    if connected?(socket),
      do: Phoenix.PubSub.subscribe(Devloom.PubSub, Documentation.topic(scope))

    {:ok,
     socket
     |> assign(
       pages: Documentation.list_pages(scope),
       spaces: Devloom.Workspaces.list_workspaces(scope),
       catalog: Templates.list(scope),
       stars: Templates.stars(scope),
       tab: "page",
       category: "All",
       term: "",
       sort: "Recommended",
       preview: nil,
       manage: false,
       editing_template: nil,
       query: "",
       members: Devloom.Workspaces.list_members(scope)
     )
     |> allow_upload(:images,
       accept: ~w(.jpg .jpeg .png .webp),
       max_entries: 8,
       max_file_size: 2_000_000
     )
     |> allow_upload(:header_image,
       accept: ~w(.jpg .jpeg .png .webp),
       max_entries: 1,
       max_file_size: 2_000_000
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    scope = socket.assigns.current_scope
    page = if params["page_id"], do: Documentation.get_page(scope, params["page_id"])

    socket =
      Enum.reduce(
        if(socket.assigns[:form], do: [:images, :header_image], else: []),
        socket,
        fn name, socket ->
          Enum.reduce(socket.assigns.uploads[name].entries, socket, fn entry, socket ->
            cancel_upload(socket, name, entry.ref)
          end)
        end
      )

    socket =
      assign(socket,
        page: page,
        form: nil,
        editor_key: System.unique_integer([:positive]),
        conflict: nil,
        staged: [],
        removed: [],
        images: if(page, do: Documentation.list_images(scope, page.id), else: []),
        query: "",
        preview: nil,
        page_title:
          if(socket.assigns.live_action == :templates, do: "Templates", else: "Documentation")
      )

    cond do
      params["page_id"] && is_nil(page) ->
        {:noreply,
         socket
         |> put_flash(:error, "Page unavailable.")
         |> push_patch(to: ~p"/workspaces/#{scope.workspace.id}/docs")}

      socket.assigns.live_action == :new ->
        page = %Page{}
        template = Enum.find(socket.assigns.catalog, &(&1.key == params["template"]))
        attrs = if template, do: %{title: template.name, body: template.body}, else: %{}
        {:noreply, assign(socket, page: page, form: to_form(Page.changeset(page, attrs)))}

      socket.assigns.live_action == :templates ->
        {:noreply,
         assign(socket,
           catalog: Templates.list(scope),
           category: if(params["filter"] == "starred", do: "Starred", else: "All")
         )}

      true ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("search", %{"q" => query}, socket),
    do: {:noreply, assign(socket, query: query)}

  def handle_event("gallery-tab", %{"tab" => tab}, socket) when tab in ["page", "block"],
    do: {:noreply, assign(socket, tab: tab, category: "All", term: "")}

  def handle_event("gallery-category", %{"category" => category}, socket),
    do:
      {:noreply,
       assign(socket,
         category: if(socket.assigns.category == category, do: "All", else: category)
       )}

  def handle_event("filter-templates", %{"q" => q}, socket),
    do: {:noreply, assign(socket, term: q)}

  def handle_event("gallery-sort", %{"sort" => sort}, socket),
    do: {:noreply, assign(socket, sort: sort)}

  def handle_event("preview-template", %{"key" => key}, socket),
    do: {:noreply, assign(socket, preview: Enum.find(socket.assigns.catalog, &(&1.key == key)))}

  def handle_event("close-preview", _, socket), do: {:noreply, assign(socket, preview: nil)}

  def handle_event("manage-templates", _, socket),
    do: {:noreply, assign(socket, manage: !socket.assigns.manage, editing_template: nil)}

  def handle_event("star-template", %{"key" => key}, socket) do
    scope = socket.assigns.current_scope

    if Enum.any?(socket.assigns.catalog, &(&1.key == key)),
      do: Templates.set_star(scope, key, key not in socket.assigns.stars)

    {:noreply, assign(socket, stars: Templates.stars(scope))}
  end

  def handle_event("edit-template", %{"key" => key}, socket) do
    own =
      Enum.find(
        socket.assigns.catalog,
        &(&1.key == key and &1[:user_id] == socket.assigns.current_scope.user.id)
      )

    {:noreply, assign(socket, editing_template: own)}
  end

  def handle_event("create-template", attrs, socket) do
    scope = socket.assigns.current_scope

    case Templates.save(scope, attrs, socket.assigns.editing_template) do
      :ok ->
        {:noreply,
         assign(socket,
           catalog: Templates.list(scope),
           tab: attrs["type"],
           category: "My Templates",
           term: "",
           manage: false
         )}

      :invalid ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Enter a template name and up to 20,000 characters of content."
         )}
    end
  end

  def handle_event("delete-template", %{"key" => key}, socket) do
    scope = socket.assigns.current_scope
    Templates.delete(scope, Enum.find(socket.assigns.catalog, &(&1.key == key)))
    {:noreply, assign(socket, catalog: Templates.list(scope), stars: Templates.stars(scope))}
  end

  def handle_event("edit", _, %{assigns: %{page: %Page{} = page}} = socket) do
    {:noreply, assign(socket, form: to_form(Page.changeset(page, %{})))}
  end

  def handle_event("delete", params, socket) do
    %{page: page, current_scope: scope} = socket.assigns

    with %Page{id: id} when is_integer(id) <- page,
         true <- params["id"] == to_string(id) and params["revision"] == to_string(page.revision),
         :ok <- Documentation.delete(scope, page) do
      {:noreply,
       socket
       |> put_flash(:info, "Page deleted.")
       |> push_patch(to: ~p"/workspaces/#{scope.workspace.id}/docs")}
    else
      _ -> {:noreply, put_flash(socket, :error, "The page changed or is no longer available.")}
    end
  end

  def handle_event("draft", %{"page" => attrs}, socket) do
    {:noreply, assign(socket, form: to_form(Page.changeset(socket.assigns.page, attrs)))}
  end

  def handle_event("save", %{"page" => attrs}, %{assigns: %{form: form}} = socket)
      when not is_nil(form) do
    %{current_scope: scope, page: page} = socket.assigns

    uploaded = consume_images(socket, :images)
    header = consume_images(socket, :header_image)

    {old_header, attachments} = Enum.split_with(socket.assigns.staged, & &1.header)
    attachments = attachments ++ Enum.reject(uploaded, &is_nil/1)
    header_images = if match?([%{}], header), do: header, else: old_header
    attrs = if header_images != [], do: Map.put(attrs, "cover_preset", ""), else: attrs

    socket =
      assign(socket,
        staged: header_images ++ Enum.take(attachments, 8),
        form: to_form(Page.changeset(page, attrs))
      )

    cond do
      length(attachments) > 8 ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Only the first eight images were kept. Review them before saving."
         )}

      nil in uploaded or nil in header ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "An image could not be read. Choose a PNG, JPEG, or WebP file."
         )}

      true ->
        save_page(socket, scope, page, attrs)
    end
  end

  def handle_event("cancel-image", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :images, ref)}

  def handle_event("cancel-header", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :header_image, ref)}

  def handle_event("remove-staged", %{"index" => index}, socket),
    do:
      {:noreply,
       assign(socket, staged: List.delete_at(socket.assigns.staged, String.to_integer(index)))}

  def handle_event("remove-image", %{"id" => id}, socket),
    do: {:noreply, assign(socket, removed: [String.to_integer(id) | socket.assigns.removed])}

  def handle_event("reviewed", _, %{assigns: %{conflict: %Page{} = latest}} = socket) do
    {:noreply,
     assign(socket,
       page: latest,
       images: Documentation.list_images(socket.assigns.current_scope, latest.id),
       conflict: nil
     )}
  end

  defp consume_images(socket, upload) do
    consume_uploaded_entries(socket, upload, fn %{path: path}, entry ->
      bytes = File.read!(path)
      mime = image_type(bytes)

      {:ok,
       if mime do
         %{
           name: String.slice(entry.client_name, 0, 200),
           bytes: bytes,
           mime: mime,
           header: upload == :header_image
         }
       end}
    end)
  end

  defp image_type(<<137, 80, 78, 71, 13, 10, 26, 10, _::binary>>), do: "image/png"
  defp image_type(<<255, 216, 255, _::binary>>), do: "image/jpeg"
  defp image_type(<<"RIFF", _::32, "WEBP", _::binary>>), do: "image/webp"
  defp image_type(_), do: nil

  defp upload_message(:too_large), do: "This image exceeds 2 MB."
  defp upload_message(:too_many_files), do: "Select up to eight images."
  defp upload_message(_), do: "Choose a PNG, JPEG, or WebP file."

  defp save_page(socket, scope, page, attrs) do
    case Documentation.save(
           scope,
           page,
           Map.put(attrs, "kind", page.kind),
           socket.assigns.staged,
           socket.assigns.removed
         ) do
      {:ok, saved} ->
        {:noreply,
         socket
         |> assign(form: nil)
         |> put_flash(
           :info,
           if(saved.kind == "blog", do: "Blog post published.", else: "Page saved.")
         )
         |> push_patch(to: ~p"/workspaces/#{scope.workspace.id}/docs/#{saved.id}")}

      {:error, :stale} ->
        {:noreply,
         assign(socket,
           conflict: Documentation.get_page(scope, page.id),
           form: to_form(Page.changeset(page, attrs))
         )}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :forbidden} ->
        {:noreply,
         put_flash(socket, :error, "Page unavailable. Copy any draft text you want to keep.")}
    end
  end

  @impl true
  def handle_info(:documentation_updated, socket) do
    %{current_scope: scope, page: page, form: form} = socket.assigns
    socket = assign(socket, pages: Documentation.list_pages(scope))
    deleted? = page && page.id && !Enum.any?(socket.assigns.pages, &(&1.id == page.id))

    cond do
      deleted? && form ->
        {:noreply,
         put_flash(socket, :error, "This page was deleted. Copy any draft text you want to keep.")}

      deleted? ->
        {:noreply,
         socket
         |> put_flash(:info, "Page deleted.")
         |> push_patch(to: ~p"/workspaces/#{scope.workspace.id}/docs")}

      page && page.id && is_nil(form) ->
        {:noreply,
         assign(socket,
           page: Documentation.get_page(scope, page.id),
           images: Documentation.list_images(scope, page.id)
         )}

      true ->
        {:noreply, socket}
    end
  end

  def handle_info({:workspace_access_changed, _}, socket),
    do:
      {:noreply,
       assign(socket, members: Devloom.Workspaces.list_members(socket.assigns.current_scope))}

  defp written_body(assigns) do
    groups = blocks(assigns.body)

    headings =
      for {group, group_index} <- Enum.with_index(groups),
          {{:heading, title}, index} <- Enum.with_index(group),
          do: {"doc-heading-#{group_index}-#{index}", title}

    assigns = assign(assigns, groups: groups, headings: headings)

    ~H"""
    <div class="mt-6 border-t border-slate-200 pt-3 leading-7">
      <%= for {group, group_index} <- Enum.with_index(@groups) do %>
        <%= case elem(hd(group), 0) do %>
          <% :heading -> %>
            <h3
              :for={{{_, line}, index} <- Enum.with_index(group)}
              id={"doc-heading-#{group_index}-#{index}"}
              class="mt-5 text-xl font-semibold"
            >
              <.mention_text text={line} members={@members} />
            </h3>
          <% :table -> %>
            <div class="overflow-x-auto">
              <table class="dl-body-table">
                <tbody>
                  <tr :for={{_, line} <- group}>
                    <td :for={cell <- String.split(String.slice(line, 1..-2//1), "|")}>
                      <.mention_text
                        text={cell |> String.trim() |> String.replace("&#124;", "|")}
                        members={@members}
                      />
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          <% :info -> %>
            <aside class="dl-info-panel">
              <p :for={{_, line} <- group}><.mention_text text={line} members={@members} /></p>
            </aside>
          <% :contents -> %>
            <nav aria-label="Table of contents" class="dl-contents">
              <strong>Table of contents</strong>
              <small :if={@headings == []}>Add a heading to list it here.</small>
              <a :for={{id, title} <- @headings} href={"#" <> id}><.mention_text
                text={title}
                members={@members}
              /></a>
            </nav>
          <% :item -> %>
            <ul class="my-2 list-disc pl-6">
              <li :for={{_, {line, indent}} <- group} class={"dl-indent-#{indent}"}>
                <.mention_text text={line} members={@members} />
              </li>
            </ul>
          <% :numbered -> %>
            <ol class="my-2 list-decimal pl-6">
              <li :for={{_, {line, indent}} <- group} class={"dl-indent-#{indent}"}>
                <.mention_text text={line} members={@members} />
              </li>
            </ol>
          <% :task -> %>
            <ul class="my-2 dl-task-list">
              <li :for={{_, {line, indent}} <- group} class={"dl-indent-#{indent}"}>
                <.icon name="hero-stop" /> <.mention_text text={line} members={@members} />
              </li>
            </ul>
          <% :text -> %>
            <p class="my-3 whitespace-pre-wrap">
              <.mention_text
                text={Enum.map_join(group, "\n", &elem(&1, 1))}
                members={@members}
              />
            </p>
          <% :break -> %>
        <% end %>
      <% end %>
    </div>
    """
  end

  @inline_tags ~w(em u s code sub sup)
  @inline_format Regex.compile!(
                   Enum.join(
                     [~S(\*\*[^*\n]+\*\*) | Enum.map(@inline_tags, &"<#{&1}>.*?</#{&1}>")],
                     "|"
                   ),
                   "u"
                 )

  defp mention_text(assigns) do
    parts =
      Regex.split(@inline_format, assigns.text, include_captures: true)

    assigns =
      assign(
        assigns,
        :parts,
        Enum.map(parts, fn part ->
          tag =
            Enum.find(
              @inline_tags,
              &(String.starts_with?(part, "<#{&1}>") and String.ends_with?(part, "</#{&1}>"))
            )

          {tag, part}
        end)
      )

    ~H"""
    <%= for {tag, part} <- @parts do %>
      <%= cond do %>
        <% String.length(part) > 4 and String.starts_with?(part,"**") and String.ends_with?(part,"**") -> %>
          <strong><.mention_text text={String.slice(part, 2..-3//1)} members={@members} /></strong>
        <% tag -> %>
          <.dynamic_tag tag_name={tag}>
            <.mention_text
              text={String.slice(part, (String.length(tag) + 2)..(-String.length(tag) - 4)//1)}
              members={@members}
            />
          </.dynamic_tag>
        <% true -> %>
          <.mentions text={part} members={@members} />
      <% end %>
    <% end %>
    """
  end

  defp mentions(assigns) do
    names = Map.new(assigns.members, &{&1.user.email, &1.user.name})
    parts = Regex.split(~r/@\{[^{}\s]+@[^{}\s]+\}/u, assigns.text, include_captures: true)

    assigns =
      assign(assigns,
        parts:
          Enum.map(parts, fn part ->
            email = part |> String.trim_leading("@{") |> String.trim_trailing("}")
            {part, if(String.starts_with?(part, "@{"), do: names[String.downcase(email)])}
          end)
      )

    ~H"""
    <%= for {part, name} <- @parts do %>
      <%= if name do %>
        <strong class="rounded bg-blue-50 px-1 text-blue-800">@{name}</strong>
      <% else %>
        {part}
      <% end %>
    <% end %>
    """
  end

  defp sections(pages, query) do
    query = query |> String.trim() |> String.downcase()

    pages
    |> Enum.filter(&String.contains?(String.downcase(&1.title <> " " <> &1.section), query))
    |> Enum.chunk_by(& &1.section)
  end

  defp blocks(body) do
    body
    |> String.split(~r/\R/)
    |> Enum.map(fn line ->
      list = Regex.run(~r/^( {0,8})(- \[ \] |- |1\. )(.*)$/u, line)

      cond do
        list ->
          [_, spaces, prefix, text] = list
          kind = %{"- [ ] " => :task, "- " => :item, "1. " => :numbered}[prefix]
          {kind, {text, div(byte_size(spaces), 2)}}

        line == "[[Table of contents]]" ->
          {:contents, ""}

        String.starts_with?(line, "> ") ->
          {:info, String.slice(line, 2..-1//1)}

        String.starts_with?(line, "|") and String.ends_with?(line, "|") ->
          {:table, line}

        String.starts_with?(line, "## ") ->
          {:heading, String.slice(line, 3..-1//1)}

        String.trim(line) == "" ->
          {:break, ""}

        true ->
          {:text, line}
      end
    end)
    |> Enum.chunk_by(fn {kind, _} -> kind end)
  end
end
