defmodule DevloomWeb.DocumentationLive do
  use DevloomWeb, :live_view

  alias Devloom.Documentation
  alias Devloom.DirectMessages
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
       accept: ~w(.jpg .jpeg .png .webp .svg .gif),
       max_entries: 8,
       max_file_size: 10_000_000
     )
     |> allow_upload(:header_image,
       accept: ~w(.jpg .jpeg .png .webp .svg .gif),
       max_entries: 1,
       max_file_size: 10_000_000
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
        share_feedback: nil,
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
  def handle_event("share_with_member", %{"member" => recipient}, socket) do
    %{current_scope: scope, page: page, members: members} = socket.assigns
    recipient = String.trim(recipient)

    member =
      Enum.find(members, fn member ->
        member.user.id != scope.user.id and
          String.downcase(member.user.email) == String.downcase(recipient)
      end)

    with %Page{id: id} when is_integer(id) <- page,
         %Page{} <- Documentation.get_page(scope, id),
         %{user: user} <- member,
         {:ok, conversation} <- DirectMessages.open_conversation(scope, user.id),
         {:ok, _} <-
           DirectMessages.create_message(scope, conversation, %{
             body:
               "Shared a documentation page: #{~p"/workspaces/#{scope.workspace.id}/docs/#{id}"}",
             client_ref: Ecto.UUID.generate()
           }) do
      {:noreply, assign(socket, share_feedback: "Link sent to #{user.name} in Devloom chat.")}
    else
      _ ->
        {:noreply,
         assign(socket, share_feedback: "Choose a workspace member by email to send the link.")}
    end
  end

  def handle_event("public_link", %{"enabled" => enabled}, socket)
      when enabled in ["true", "false"] do
    %{current_scope: scope, page: page} = socket.assigns

    with %Page{id: id} when is_integer(id) <- page,
         {:ok, token} <- Documentation.set_public_link(scope, page, enabled == "true") do
      feedback = if token, do: "Public link enabled.", else: "Public link revoked."
      {:noreply, assign(socket, page: %{page | public_token: token}, share_feedback: feedback)}
    else
      _ -> {:noreply, assign(socket, share_feedback: "Public link could not be updated.")}
    end
  end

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
    inline_keys = Documentation.inline_image_keys(attrs["body"])

    attachments =
      Enum.filter(
        attachments ++ Enum.reject(uploaded, &is_nil/1),
        &(is_nil(&1.inline_key) or &1.inline_key in inline_keys)
      )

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
      {key, name} = inline_image_name(entry.client_name, upload)

      {:ok,
       if mime do
         %{
           name: String.slice(name, 0, 200),
           bytes: bytes,
           mime: mime,
           header: upload == :header_image,
           inline_key: key
         }
       end}
    end)
  end

  defp inline_image_name(filename, :images) do
    case Regex.run(~r/\Adevloom-inline-([a-f0-9]{32})--(.+)\z/s, filename) do
      [_, key, name] -> {key, name}
      _ -> {nil, filename}
    end
  end

  defp inline_image_name(filename, _upload), do: {nil, filename}

  defp image_type(<<137, 80, 78, 71, 13, 10, 26, 10, _::binary>>), do: "image/png"
  defp image_type(<<255, 216, 255, _::binary>>), do: "image/jpeg"
  defp image_type(<<"RIFF", _::32, "WEBP", _::binary>>), do: "image/webp"
  defp image_type(<<"GIF87a", _::binary>>), do: "image/gif"
  defp image_type(<<"GIF89a", _::binary>>), do: "image/gif"

  defp image_type(bytes) do
    if String.valid?(bytes) &&
         Regex.match?(
           ~r/\A\x{FEFF}?\s*(?:<\?xml\s[^?]*\?>\s*)?(?:<!--.*?-->\s*)*<svg(?:\s|>)/su,
           bytes
         ),
       do: "image/svg+xml",
       else: nil
  end

  defp upload_message(:too_large), do: "This image exceeds 10 MB."
  defp upload_message(:too_many_files), do: "Select up to eight images."
  defp upload_message(_), do: "Choose a PNG, JPEG, WebP, SVG, or GIF file."

  defp save_page(socket, scope, page, attrs) do
    case Documentation.save(
           scope,
           page,
           Map.put(attrs, "kind", page.kind),
           socket.assigns.staged,
           socket.assigns.removed
         ) do
      {:ok, saved} ->
        message = if(saved.kind == "blog", do: "Blog post published.", else: "Page saved.")
        notification = make_ref()
        Process.send_after(self(), {:dismiss_saved_notification, notification, message}, 3_000)

        {:noreply,
         socket
         |> assign(form: nil, saved_notification: notification)
         |> put_flash(:info, message)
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
  def handle_info({:dismiss_saved_notification, notification, message}, socket) do
    if socket.assigns[:saved_notification] == notification &&
         Phoenix.Flash.get(socket.assigns.flash, :info) == message do
      {:noreply, socket |> clear_flash(:info) |> assign(saved_notification: nil)}
    else
      {:noreply, socket}
    end
  end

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

      page && page.id ->
        current = Documentation.get_page(scope, page.id)
        {:noreply, assign(socket, page: %{page | public_token: current && current.public_token})}

      true ->
        {:noreply, socket}
    end
  end

  def handle_info({:workspace_access_changed, _}, socket),
    do:
      {:noreply,
       assign(socket, members: Devloom.Workspaces.list_members(socket.assigns.current_scope))}

  def written_body(assigns) do
    groups = blocks(assigns.body)

    headings =
      for {group, group_index} <- Enum.with_index(groups),
          {{:heading, {_, title}}, index} <- Enum.with_index(group),
          do: {"doc-heading-#{group_index}-#{index}", title}

    heading_anchors =
      headings
      |> Enum.reduce(%{}, fn {id, title}, anchors ->
        slug =
          title
          |> String.replace(~r/<[^>]*>/u, "")
          |> String.downcase()
          |> String.replace(~r/[^\p{L}\p{N}]+/u, "-")
          |> String.trim("-")

        if slug == "", do: anchors, else: Map.put_new(anchors, slug, id)
      end)
      |> Map.new(fn {slug, id} -> {id, "doc-section-" <> slug} end)

    assigns =
      assigns
      |> assign(groups: groups, headings: headings, heading_anchors: heading_anchors)
      |> assign_new(:inline_images, fn -> %{} end)

    ~H"""
    <div class="dl-written-body">
      <%= for {group, group_index} <- Enum.with_index(@groups) do %>
        <%= case elem(hd(group), 0) do %>
          <% :heading -> %>
            <.dynamic_tag
              :for={{{_, {level, line}}, index} <- Enum.with_index(group)}
              tag_name={"h#{level}"}
              id={"doc-heading-#{group_index}-#{index}"}
            >
              <% anchor = @heading_anchors["doc-heading-#{group_index}-#{index}"] %>
              <span
                :if={anchor}
                id={anchor}
                class="dl-heading-anchor"
                aria-hidden="true"
              ></span>
              <.mention_text text={line} members={@members} />
            </.dynamic_tag>
          <% :code -> %>
            <div :for={{_, code} <- group} class="dl-numbered-code">
              <pre class="dl-code-numbers" aria-hidden="true">{Enum.join(1..length(String.split(code, "\n")), "\n")}</pre>
              <pre class="dl-code-block"><code>{code}</code></pre>
              <button
                type="button"
                class="dl-code-copy"
                data-copy-code
                aria-label="Copy code"
                title="Copy code"
              >
                <.icon name="hero-document-duplicate" />
              </button>
            </div>
          <% :divider -> %>
            <hr :for={_ <- group} class="dl-doc-divider" />
          <% :image -> %>
            <%= for {{:image, key}, index} <- Enum.with_index(group), image = body_image(@inline_images, key), image do %>
              <figure class="dl-inline-image">
                <%= if image[:entry] do %>
                  <.live_img_preview
                    id={"inline-preview-#{image.entry.ref}-#{group_index}-#{index}"}
                    entry={image.entry}
                    alt={image.name}
                  />
                <% else %>
                  <img src={image.src} alt={image.name} loading="lazy" referrerpolicy="no-referrer" />
                <% end %>
              </figure>
            <% end %>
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
                allow_links={false}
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
            <p :for={{_, line} <- group}><.mention_text text={line} members={@members} /></p>
          <% :break -> %>
        <% end %>
      <% end %>
    </div>
    """
  end

  @inline_tags ~w(em u s code sub sup)
  @bare_url String.trim(~S"""
            (?<![\w@])https?://(?:[^\s<>"'\x60*()[\]{}]|\([^()\s<>"'\x60*]+\))+(?<![.,;:!?])
            """)
  @inline_format Regex.compile!(
                   Enum.join(
                     [
                       ~S|<a href="[^"\n]+">[^\n]*?</a>|,
                       ~S'(?<!!)\[[^\]\n]+\]\((?:https?://|\x23)[^\s)]+\)',
                       "<br>",
                       ~S(\*\*[^*\n]+\*\*),
                       ~S|(?<!\w)__[^_\n]+__(?!\w)|,
                       ~S|(?<!\*)\*[^*\n]+\*(?!\*)|,
                       ~S(\x60[^\x60\n]+\x60)
                       | Enum.map(@inline_tags, &"<#{&1}>.*?</#{&1}>") ++ [@bare_url]
                     ],
                     "|"
                   ),
                   "u"
                 )

  defp mention_text(assigns) do
    assigns = assign_new(assigns, :allow_links, fn -> true end)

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

          {tag, part, inline_link(part, assigns.allow_links)}
        end)
      )

    ~H"""
    <%= for {tag, part, link} <- @parts do %>
      <%= cond do %>
        <% link && @allow_links -> %>
          <a href={link.href} target={link.target} rel={link.target && "noopener noreferrer"}><.mention_text
            text={link.label}
            members={@members}
            allow_links={false}
          /></a>
        <% link -> %>
          <.mention_text text={link.label} members={@members} allow_links={false} />
        <% part == "<br>" -> %>
          <br />
        <% Regex.match?(~r/^(?:\*\*[^*\n]+\*\*|__[^_\n]+__)$/, part) -> %>
          <strong><.mention_text
            text={String.slice(part, 2..-3//1)}
            members={@members}
            allow_links={@allow_links}
          /></strong>
        <% Regex.match?(~r/^\*[^*\n]+\*$/, part) -> %>
          <em><.mention_text
            text={String.slice(part, 1..-2//1)}
            members={@members}
            allow_links={@allow_links}
          /></em>
        <% Regex.match?(~r/^\x60[^\x60\n]+\x60$/, part) -> %>
          <code>{String.slice(part, 1..-2//1)}</code>
        <% tag == "code" -> %>
          <code>{String.slice(part, 6..-8//1)}</code>
        <% tag -> %>
          <.dynamic_tag tag_name={tag}>
            <.mention_text
              text={String.slice(part, (String.length(tag) + 2)..(-String.length(tag) - 4)//1)}
              members={@members}
              allow_links={@allow_links}
            />
          </.dynamic_tag>
        <% true -> %>
          <.mentions text={part} members={@members} />
      <% end %>
    <% end %>
    """
  end

  defp inline_link(part, allow_links) do
    case Regex.run(~r/^<a href="([^"\n]+)">([^\n]*?)<\/a>$/, part) do
      [_, href, label] ->
        link_target(URI.decode(href), label)

      _ ->
        case Regex.run(~r/^\[([^\]\n]+)\]\(((?:https?:\/\/|\x23)[^\s)]+)\)$/, part) do
          [_, label, href] ->
            link_target(href, label)

          _ ->
            if allow_links and String.starts_with?(part, ["http://", "https://"]),
              do: link_target(part, part)
        end
    end
  end

  defp link_target("#" <> fragment, label) do
    if Regex.match?(~r/\A[\p{L}\p{N}_-]{1,200}\z/u, fragment) do
      slug = fragment |> String.downcase() |> String.replace(~r/[_-]+/, "-") |> String.trim("-")
      %{href: "#doc-section-" <> slug, label: label, target: nil}
    end
  end

  defp link_target(href, label) do
    with true <- byte_size(href) <= 2048 and String.valid?(href),
         {:ok, %URI{scheme: scheme, host: host, userinfo: nil}}
         when scheme in ["http", "https"] and host not in [nil, ""] <- URI.new(href) do
      %{href: href, label: label, target: "_blank"}
    else
      _ -> nil
    end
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
    |> String.split(~r/\R/u)
    |> document_lines([])
    |> Enum.reject(&match?({:table_separator, _}, &1))
    |> Enum.chunk_by(fn {kind, _} -> kind end)
  end

  defp document_lines([], lines), do: Enum.reverse(lines)

  defp document_lines([line | rest], lines) do
    if Regex.match?(~r/^\x60{3,}[a-zA-Z0-9_+.-]*\s*$/, line) do
      fence = line |> String.to_charlist() |> Enum.take_while(&(&1 == 96)) |> length()

      {code, remaining} =
        Enum.split_while(rest, &(String.trim(&1) != String.duplicate(<<96>>, fence)))

      case remaining do
        [_closing | next] -> document_lines(next, [{:code, Enum.join(code, "\n")} | lines])
        [] -> document_lines(rest, [document_line(line) | lines])
      end
    else
      case list_continuation(line, rest) do
        {:ok, item, next} -> document_lines(next, [document_line(item) | lines])
        :error -> document_lines(rest, [document_line(line) | lines])
      end
    end
  end

  defp list_continuation(line, [next | rest]) do
    with [_, indent, marker] <- Regex.run(~r/^( {0,8})([-*+•]|\d+[.)])\s*$/u, line),
         true <- String.trim(next) != "",
         false <-
           Regex.match?(
             ~r/^\s*(?:\#{1,6} |[-*+•](?:\s|$)|\d+[.)](?:\s|$)|\||>|\x60{3}|\[\[)/u,
             next
           ) do
      {:ok, indent <> marker <> " " <> String.trim_leading(next), rest}
    else
      _ -> :error
    end
  end

  defp list_continuation(_line, []), do: :error

  defp document_line(line) do
    list = Regex.run(~r/^( {0,8})(- \[ \] |[-*+•] |\d+[.)] )(.*)$/u, line)
    heading = Regex.run(~r/^(\#{1,6}) (.*)$/u, line)
    image = Regex.run(~r/^\[\[image:([a-f0-9]{32})\]\]$/, line)
    remote_image = remote_image(line)
    legacy_code = Regex.run(~r/^<code>((?:(?!<\/code>).)+)<\/code>$/, line)

    cond do
      legacy_code ->
        {:code, Enum.at(legacy_code, 1)}

      list ->
        [_, spaces, prefix, text] = list

        kind =
          case prefix do
            "- [ ] " -> :task
            value when value in ["- ", "* ", "+ ", "• "] -> :item
            _ -> :numbered
          end

        {kind, {text, div(byte_size(spaces), 2)}}

      heading ->
        [_, hashes, title] = heading
        {:heading, {min(byte_size(hashes) + 1, 6), title}}

      image ->
        {:image, Enum.at(image, 1)}

      remote_image ->
        {:image, remote_image}

      Regex.match?(~r/^(?:-{3,}|\*{3,}|_{3,})\s*$/, line) ->
        {:divider, ""}

      line == "[[Table of contents]]" ->
        {:contents, ""}

      String.starts_with?(line, "> ") ->
        {:info, String.slice(line, 2..-1//1)}

      Regex.match?(~r/^\|(?:\s*:?-{3,}:?\s*\|)+\s*$/, line) ->
        {:table_separator, ""}

      String.starts_with?(line, "|") and String.ends_with?(line, "|") ->
        {:table, line}

      String.trim(line) == "" ->
        {:break, ""}

      true ->
        {:text, line}
    end
  end

  defp body_image(_images, %{} = remote), do: remote
  defp body_image(images, key), do: images[key]

  defp remote_image(line) do
    case Regex.run(~r/^\[\[image-url:([^|\]]+)\|([^\]]*)\]\]$/, line) do
      [_, src, alt] ->
        validate_remote_image(URI.decode(src), URI.decode(alt))

      _ ->
        case Regex.run(~r/^!\[([^\]]*)\]\((https:\/\/[^\s]+)\)$/, line) do
          [_, alt, src] -> validate_remote_image(src, alt)
          _ -> nil
        end
    end
  end

  defp validate_remote_image(src, alt) do
    with true <- byte_size(src) <= 2048 and String.valid?(src) and String.valid?(alt),
         {:ok, %URI{scheme: "https", host: host, userinfo: nil}} when host not in [nil, ""] <-
           URI.new(src) do
      %{src: src, name: String.slice(alt, 0, 200)}
    else
      _ -> nil
    end
  end

  defp reading_minutes(body) do
    words =
      body
      |> String.replace(~r/^\[\[image(?:-url)?:[^\n]*\]\]$/m, "")
      |> String.split()
      |> length()

    if words > 0, do: div(words + 219, 220)
  end

  defp inline_images(workspace, images, staged \\ [], entries \\ []) do
    saved =
      for %{inline_key: key} = image <- images, key, into: %{} do
        {key, %{name: image.name, src: ~p"/workspaces/#{workspace.id}/doc-images/#{image.id}"}}
      end

    draft =
      for %{inline_key: key} = image <- staged, key, into: saved do
        {key, %{name: image.name, src: "data:#{image.mime};base64,#{Base.encode64(image.bytes)}"}}
      end

    for entry <- entries,
        entry.valid?,
        {key, name} = inline_image_name(entry.client_name, :images),
        key,
        into: draft do
      {key, %{name: name, entry: entry}}
    end
  end
end
