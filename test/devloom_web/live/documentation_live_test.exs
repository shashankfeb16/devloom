defmodule DevloomWeb.DocumentationLiveTest do
  use DevloomWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Devloom.Documentation
  alias Devloom.Documentation.Page

  setup %{conn: conn}, do: setup_workspace(conn)

  test "SVG and GIF uploads larger than the old limit survive publishing", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _} = live(conn, "/workspaces/#{scope.workspace.id}/docs/new")

    svg =
      "<?xml version=\"1.0\"?><svg xmlns=\"http://www.w3.org/2000/svg\"><!--" <>
        String.duplicate(" ", 2_000_000) <> "--><rect width=\"10\" height=\"10\"/></svg>"

    gif = Base.decode64!("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")

    view
    |> file_input("#doc-editor", :header_image, [
      %{name: "cover.svg", content: svg, type: "image/svg+xml"}
    ])
    |> render_upload("cover.svg")

    view
    |> file_input("#doc-editor", :images, [
      %{name: "animation.gif", content: gif, type: "image/gif"}
    ])
    |> render_upload("animation.gif")

    view |> form("#doc-editor", page: %{title: "More image formats"}) |> render_submit()
    [page] = Documentation.list_pages(scope)
    images = Documentation.list_images(scope, page.id)
    assert length(images) == 2

    for {name, mime, bytes} <- [
          {"cover.svg", "image/svg+xml", svg},
          {"animation.gif", "image/gif", gif}
        ] do
      image = Enum.find(images, &(&1.name == name))
      src = "/workspaces/#{scope.workspace.id}/doc-images/#{image.id}"
      assert has_element?(view, "#doc-reader img[src='#{src}']")
      response = get(conn, src)
      assert response(response, 200) == bytes
      assert get_resp_header(response, "content-type") == [mime]

      assert get_resp_header(response, "content-security-policy") ==
               ["sandbox; default-src 'none'; style-src 'unsafe-inline'; img-src data:"]
    end

    view |> element("#edit-doc") |> render_click()
    assert has_element?(view, ".dl-draft-preview img[alt='cover.svg']")
    assert has_element?(view, ".dl-draft-preview img[alt='animation.gif']")
  end

  test "gallery previews and applies templates, remembers stars, and manages workspace blocks", %{
    conn: conn,
    scope: scope
  } do
    root = "/workspaces/#{scope.workspace.id}/docs"
    {:ok, view, _} = live(conn, root <> "/templates")
    view |> element("#template-project-plan .dl-star") |> render_click()
    view |> element("#template-meeting-notes .dl-card-title") |> render_click()
    assert has_element?(view, "[role=dialog] h3", "Agenda")
    view |> element("[role=dialog] a", "Use template") |> render_click()

    assert has_element?(
             view,
             "#doc-editor input[type=hidden][name='page[body]'][value*='## Agenda']"
           )

    view |> form("#doc-editor", page: %{title: "Team sync"}) |> render_submit()
    assert has_element?(view, "#doc-reader h3", "Action items")
    {:ok, gallery, _} = live(conn, root <> "/templates?filter=starred")
    assert has_element?(gallery, "#template-project-plan")
    refute has_element?(gallery, "#template-meeting-notes")
    gallery |> element("button", "Manage templates") |> render_click()

    gallery
    |> form("#template-create", name: "Daily check", body: "## Check-in", type: "block")
    |> render_submit()

    assert has_element?(gallery, ".dl-card-title", "Daily check")
    other = setup_workspace(build_conn())

    refute Enum.any?(
             Devloom.Documentation.Templates.list(other.scope),
             &(&1.name == "Daily check")
           )

    gallery |> element("button", "Manage templates") |> render_click()
    gallery |> element(".dl-manage-row button", "Delete") |> render_click()
    refute has_element?(gallery, ".dl-card-title", "Daily check")
  end

  test "publishing a page previews and stores its image and emails each newly mentioned teammate once",
       %{scope: scope, conn: conn} do
    member = Devloom.AccountsFixtures.user_fixture(%{name: "Taylor"})

    Devloom.Repo.insert!(%Devloom.Workspaces.Membership{
      workspace_id: scope.workspace.id,
      user_id: member.id
    })

    outsider = setup_workspace(build_conn())
    path = "/workspaces/#{scope.workspace.id}/docs"
    {:ok, view, _} = live(conn, path)
    refute has_element?(view, ".dl-create a", "Whiteboard")
    refute has_element?(view, ".dl-create a", "Blog post")
    view |> element("#new-doc") |> render_click()
    assert has_element?(view, ".dl-upload[phx-drop-target]")

    png =
      Base.decode64!(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jhmQAAAAASUVORK5CYII="
      )

    upload =
      file_input(view, "#doc-editor", :images, [
        %{name: "result.png", content: png, type: "image/png"}
      ])

    assert render_upload(upload, "result.png") =~ "result.png"
    assert has_element?(view, ".dl-draft-preview img[alt='result.png']")
    view |> form("#doc-editor", page: %{title: ""}) |> render_submit()
    assert has_element?(view, ".dl-draft-preview img[src^='data:image/png;base64,']")
    body = "Thanks @{#{member.email}} and @{#{member.email}}. @{#{outsider.user.email}}"

    view
    |> form("#doc-editor", page: %{title: "Release"})
    |> render_submit(%{page: %{body: body}})

    refute has_element?(view, "#doc-reader meter")
    assert has_element?(view, "#doc-reader strong", "@Taylor")
    [page] = Documentation.list_pages(scope)
    assert page.kind == "page"
    [image] = Documentation.list_images(scope, page.id)
    src = "/workspaces/#{scope.workspace.id}/doc-images/#{image.id}"
    assert has_element?(view, "img[src='#{src}']")
    assert response(get(conn, src), 200) == png
    assert response(get(outsider.conn, src), 404)
    view |> element("#edit-doc") |> render_click()
    assert has_element?(view, ".dl-draft-preview img[src='#{src}']")
    view |> form("#doc-editor", page: %{title: "Release notes"}) |> render_submit()

    plug = fn req ->
      {:ok, payload, req} = Plug.Conn.read_body(req)
      assert %{"to" => [recipient], "text" => text} = Jason.decode!(payload)
      assert recipient == member.email
      assert text =~ "#{path}/#{page.id}"
      Req.Test.json(req, %{id: "accepted"})
    end

    # The sandbox transaction's now() can precede the application's enqueue time.
    %{num_rows: 1} =
      Devloom.Repo.query!(
        "UPDATE documentation_mention_emails SET available_at = timezone('UTC', now()) - interval '1 minute' WHERE page_id = $1",
        [page.id]
      )

    assert {:ok, :processed} =
             Devloom.Documentation.MentionMailer.deliver_one("test", "sender@example.test",
               plug: plug
             )

    assert {:ok, :empty} =
             Devloom.Documentation.MentionMailer.deliver_one("test", "sender@example.test",
               plug: plug
             )
  end

  test "members create, find and edit a page through workspace navigation", %{
    conn: conn,
    workspace: workspace
  } do
    {:ok, board, _} = live(conn, board_path(conn))

    assert has_element?(
             board,
             ".workspace-topbar .breadcrumb [aria-current='page']",
             "Team board"
           )

    {:ok, directory, _} = board |> element("#nav-docs") |> render_click() |> follow_redirect(conn)
    assert has_element?(directory, ".workspace-topbar .brand", "devloom")

    assert has_element?(
             directory,
             ".workspace-topbar .breadcrumb [aria-current='page']",
             "Documentation"
           )

    assert has_element?(directory, ".workspace-topbar #board-live-status", "Live sync")
    assert has_element?(directory, ".workspace-topbar #sign-out", "Sign out")

    assert has_element?(
             directory,
             ".workspace-topbar #sidebar-toggle[aria-controls='docs-sidebar']"
           )

    assert has_element?(directory, ".dl-actions #doc-search")
    assert has_element?(directory, ".dl-actions #new-doc")
    refute has_element?(directory, ".workspace-topbar #doc-search, .workspace-topbar #new-doc")
    directory |> element("#new-doc") |> render_click()
    assert has_element?(directory, ".workspace-topbar .breadcrumb", "Documentation")

    directory
    |> form("#doc-editor", page: %{title: "Deploy"})
    |> render_submit(%{
      page: %{
        body:
          "## Checklist\n- Review\n  - Verify\n\n| A | B | C |\n| <s>Old</s> | <code>x</code> | <sup>2</sup> |\n| <sub>1</sub> | A &#124; B |  |"
      }
    })

    assert has_element?(directory, "#doc-reader h3", "Checklist")
    assert has_element?(directory, "#doc-reader li", "Review")
    assert has_element?(directory, "#doc-reader li.dl-indent-1", "Verify")
    assert has_element?(directory, "#doc-reader tr:nth-child(3) td:nth-child(3)")
    assert has_element?(directory, "#doc-reader td s", "Old")
    assert has_element?(directory, "#doc-reader td code", "x")
    assert has_element?(directory, "#doc-reader td sup", "2")
    assert has_element?(directory, "#doc-reader td sub", "1")
    assert has_element?(directory, "#doc-reader td", "A | B")
    [page] = Documentation.list_pages(conn.assigns.test_scope)
    assert page.section == "General"
    {:ok, view, _} = live(conn, "/workspaces/#{workspace.id}/docs/#{page.id}")
    view |> element("#edit-doc") |> render_click()
    view |> form("#doc-editor", page: %{title: "Release guide"}) |> render_submit()
    assert has_element?(view, "#doc-reader h2", "Release guide")
    view |> form("#doc-search", q: "unmatched") |> render_change()
    assert has_element?(view, "nav", "No matching pages.")
  end

  test "images and formatted content keep their order through preview, publish, and edit", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _} = live(conn, "/workspaces/#{scope.workspace.id}/docs/new")
    key = String.duplicate("a", 32)

    png =
      Base.decode64!(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jhmQAAAAASUVORK5CYII="
      )

    body =
      "# Getting started\n**Before**\n[[image:#{key}]]\nAfter\n| Header | Value |\n| --- | --- |\n| Count | 2 |\n```jsx\n  <Example />\n  next()\n```\n![Diagram](https://example.test/diagram.png)\n<code>npm install</code>\nRun <code>npm test</code> next\n1. First\n2. Second\n\n- \n**Recovered bullet**\n- [React guide](https://example.test/guide)\n- <a href=\"https%3A%2F%2Fexample.test%2Fapi\">**API docs**</a>\n---\nFooter"

    view |> form("#doc-editor") |> render_change(%{page: %{body: body}})

    view
    |> file_input("#doc-editor", :images, [
      %{name: "devloom-inline-#{key}--screenshot.png", content: png, type: "image/png"}
    ])
    |> render_upload("devloom-inline-#{key}--screenshot.png")

    assert has_element?(
             view,
             ".dl-draft-preview .dl-written-body p + figure img[alt='screenshot.png']"
           )

    assert has_element?(view, ".dl-byline .dl-read-time", "1 min read")

    view |> form("#doc-editor", page: %{title: "Getting started"}) |> render_submit()
    assert has_element?(view, "#doc-reader .dl-written-body h2", "Getting started")
    assert has_element?(view, "#doc-reader .dl-written-body p + figure + p", "After")
    assert has_element?(view, "#doc-reader .dl-written-body pre code", "<Example />")

    assert has_element?(
             view,
             "#doc-reader .dl-numbered-code + figure img[src='https://example.test/diagram.png'][alt='Diagram'][referrerpolicy='no-referrer']"
           )

    assert has_element?(view, "#doc-reader .dl-written-body ol li:nth-child(2)", "Second")
    assert has_element?(view, "#doc-reader .dl-written-body ul li strong", "Recovered bullet")
    assert has_element?(view, "#doc-reader .dl-code-numbers", "2")
    assert has_element?(view, "#doc-reader figure + .dl-numbered-code pre code", "npm install")
    assert has_element?(view, "#doc-reader p code", "npm test")

    assert has_element?(
             view,
             "#doc-reader li a[href='https://example.test/guide']",
             "React guide"
           )

    assert has_element?(
             view,
             "#doc-reader li a[href='https://example.test/api'] strong",
             "API docs"
           )

    assert has_element?(view, "#doc-reader hr.dl-doc-divider + p", "Footer")
    refute has_element?(view, "#doc-reader > figure")
    [page] = Documentation.list_pages(scope)
    [image] = Documentation.list_images(scope, page.id)
    assert image.inline_key == key

    view |> element("#edit-doc") |> render_click()
    view |> form("#doc-editor") |> render_submit(%{page: %{body: "Before\nAfter"}})
    assert Documentation.list_images(scope, page.id) == []
  end

  test "title details and a header image appear in the draft and on the published page", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _} = live(conn, "/workspaces/#{scope.workspace.id}/docs/new")
    assert has_element?(view, "[data-members] option[value='#{scope.user.email}']")
    assert has_element?(view, "[data-members][data-current-email='#{scope.user.email}']")
    assert has_element?(view, "summary[aria-label='List options']")
    assert has_element?(view, "button[data-listen]")
    assert has_element?(view, "#doc-block-controls button[aria-label='Insert elements in page']")
    assert has_element?(view, "#doc-block-controls button[aria-label='Block actions']")
    assert has_element?(view, "#doc-block-menu[hidden] button[data-block-action='delete']")
    assert has_element?(view, ".dl-writing-area[phx-drop-target]")
    assert has_element?(view, ".dl-upload[data-empty]")
    refute has_element?(view, "#doc-editor textarea")
    refute has_element?(view, ".dl-location")
    refute has_element?(view, "#doc-editor label", "Content")

    png =
      Base.decode64!(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jhmQAAAAASUVORK5CYII="
      )

    upload =
      file_input(view, "#doc-editor", :header_image, [
        %{name: "cover.png", content: png, type: "image/png"}
      ])

    render_upload(upload, "cover.png")
    assert has_element?(view, ".dl-draft-preview img.dl-cover[alt='cover.png']")

    view
    |> form("#doc-editor", page: %{title: "Release"})
    |> render_submit(%{page: %{emoji: "🚀", status: "In review", cover_preset: "tide"}})

    assert has_element?(view, "#doc-reader h2", "🚀 Release")
    assert has_element?(view, "#doc-reader .dl-status", "In review")
    assert has_element?(view, "#doc-reader > img.dl-cover[alt='cover.png']")
    refute has_element?(view, "#doc-reader [data-cover-preset]")

    view |> element("#edit-doc") |> render_click()
    view |> element("button", "Remove header image") |> render_click()
    view |> form("#doc-editor") |> render_submit(%{page: %{emoji: "", status: ""}})
    refute has_element?(view, "#doc-reader .dl-cover")
    refute has_element?(view, "#doc-reader .dl-status")

    view |> element("#edit-doc") |> render_click()

    appearance = %{
      status: "Waiting for design",
      title_alignment: "center",
      page_width: "wide",
      cover_preset: "dusk"
    }

    view |> form("#doc-editor") |> render_change(%{page: appearance})
    assert has_element?(view, "#doc-editor[data-page-width='wide'][data-title-align='center']")
    assert has_element?(view, ".dl-draft-preview [data-cover-preset='dusk']")
    view |> form("#doc-editor") |> render_submit()
    assert has_element?(view, "#doc-reader[data-page-width='wide'][data-title-align='center']")
    assert has_element?(view, "#doc-reader [data-cover-preset='dusk']")
    assert has_element?(view, "#doc-reader .dl-status", "Waiting for design")
  end

  test "a stale editor keeps its draft and must review before replacing a newer page", %{
    conn: conn,
    scope: scope
  } do
    {:ok, page} = Documentation.save(scope, %Page{}, %{title: "Notes", body: "First"})
    {:ok, view, _} = live(conn, "/workspaces/#{scope.workspace.id}/docs/#{page.id}")
    view |> element("#edit-doc") |> render_click()
    {:ok, _} = Documentation.save(scope, page, %{body: "Another change"})
    view |> form("#doc-editor") |> render_submit(%{page: %{body: "My draft"}})
    assert has_element?(view, "[role=alert] details", "Another change")

    assert has_element?(
             view,
             "#doc-editor input[type=hidden][name='page[body]'][value='My draft']"
           )

    assert Documentation.get_page(scope, page.id).body == "Another change"
  end

  test "published pages link plain web URLs and preserve code examples", %{
    conn: conn,
    scope: scope
  } do
    body = """
    Open http://localhost:4000/workspaces/1/docs/7.
    Read (https://example.org/Topic_(guide)?a=1&b=2).
    [Guide](https://example.org/guide)
    <code>https://example.org/code</code>
    https://name:secret@example.org/private
    """

    {:ok, page} = Documentation.save(scope, %Page{}, %{title: "Links", body: body})
    {:ok, view, _} = live(conn, "/workspaces/#{scope.workspace.id}/docs/#{page.id}")

    for href <- [
          "http://localhost:4000/workspaces/1/docs/7",
          "https://example.org/Topic_(guide)?a=1&b=2",
          "https://example.org/guide"
        ] do
      assert has_element?(
               view,
               ~s(#doc-reader a[href="#{href}"][target="_blank"][rel="noopener noreferrer"])
             )
    end

    assert has_element?(view, "#doc-reader code", "https://example.org/code")
    refute has_element?(view, "#doc-reader code a")
    refute has_element?(view, ~s(#doc-reader a[href*="secret"]))
  end

  test "pasted metadata and internal contents links survive publication", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _} = live(conn, "/workspaces/#{scope.workspace.id}/docs/new")

    body = """
    # React.js Developer Documentation
    **Version:** 1.0.0<br>__Author:__ Development Team<br>**Status:** Published ✅
    ---
    ## Table of Contents
    1. [Introduction](#introduction)
    1. [Key Features](#key-features)
    ## Introduction
    Learn how the app fits together.
    ## Key Features
    Explore the editor. 📅
    """

    editor = form(view, "#doc-editor", page: %{title: "React.js Developer Documentation"})
    render_change(editor, %{"page" => %{"body" => body}})
    assert has_element?(view, ".dl-draft-preview p", "Published ✅")
    assert has_element?(view, ".dl-draft-preview p", "Explore the editor. 📅")
    render_submit(editor, %{"page" => %{"body" => body}})

    assert has_element?(view, "#doc-reader h2", "React.js Developer Documentation")
    assert has_element?(view, "#doc-reader p strong", "Version:")
    assert has_element?(view, "#doc-reader p strong", "Author:")
    assert has_element?(view, "#doc-reader p br")
    assert has_element?(view, "#doc-reader p", "Published ✅")
    assert has_element?(view, "#doc-reader p", "Explore the editor. 📅")
    assert has_element?(view, "#doc-reader hr")

    assert has_element?(
             view,
             "#doc-reader ol li:nth-child(2) a[href='#doc-section-key-features']:not([target])"
           )

    assert has_element?(view, "#doc-reader h3 #doc-section-key-features")
  end

  test "public sharing opens only the chosen page and its link can be revoked", %{
    conn: conn,
    scope: scope
  } do
    {:ok, page} =
      Documentation.save(scope, %Page{}, %{title: "Shareable guide", body: "Public text"})

    workspace_path = "/workspaces/#{scope.workspace.id}/docs/#{page.id}"
    {:ok, view, _} = live(conn, workspace_path)
    assert has_element?(view, "#share-doc[aria-haspopup=dialog]")
    assert has_element?(view, "#doc-share-dialog [data-doc-slack][target=_blank]")
    assert has_element?(view, "#doc-workspace-url[value$='#{workspace_path}']")
    refute has_element?(view, "#doc-public-url")

    view |> element("#toggle-public-doc-link") |> render_click()
    token = Documentation.get_page(scope, page.id).public_token
    public_path = "/shared/docs/#{token}"
    assert has_element?(view, "#doc-public-url[value$='#{public_path}']")
    assert html_response(get(build_conn(), public_path), 200) =~ "Public text"

    other = setup_workspace(build_conn())
    assert {:error, :unavailable} = Documentation.set_public_link(other.scope, page, true)
    view |> element("#toggle-public-doc-link") |> render_click()
    assert response(get(build_conn(), public_path), 404) =~ "unavailable"
  end

  test "members receive a private chat link and cannot enable public access", %{
    conn: conn,
    scope: scope
  } do
    teammate = Devloom.AccountsFixtures.user_fixture()
    {:ok, _, token} = Devloom.Workspaces.create_invitation(scope, %{email: teammate.email})
    user_scope = Devloom.Accounts.Scope.for_user(teammate)
    {:ok, _} = Devloom.Workspaces.accept_invitation(user_scope, token)

    {:ok, page} = Documentation.save(scope, %Page{}, %{title: "Team guide"})
    workspace_path = "/workspaces/#{scope.workspace.id}"
    page_path = "#{workspace_path}/docs/#{page.id}"
    {:ok, view, _} = live(conn, page_path)
    view |> form("#doc-share-member", member: teammate.email) |> render_submit()
    assert has_element?(view, "#doc-share-dialog [role=status]", "Link sent")

    teammate_conn = log_in_user(build_conn(), teammate)
    {:ok, chat, _} = live(teammate_conn, "#{workspace_path}/chat/direct/#{scope.user.id}")
    assert has_element?(chat, "a[href='#{page_path}']", "Open shared documentation page")

    {:ok, reader, _} = live(teammate_conn, page_path)
    refute has_element?(reader, "#toggle-public-doc-link")
    assert render_click(reader, "public_link", %{"enabled" => "true"}) =~ "could not be updated"
    assert is_nil(Documentation.get_page(scope, page.id).public_token)
  end

  test "a page link cannot be read or edited from another workspace", %{conn: conn, scope: scope} do
    other = setup_workspace(build_conn())
    {:ok, page} = Documentation.save(other.scope, %Page{}, %{title: "Private notes"})
    assert Documentation.get_page(scope, page.id) == nil
    assert {:error, :unavailable} = Documentation.delete(scope, page)
    assert {:error, :forbidden} = Documentation.save(scope, page, %{body: "Changed"})

    assert {:error, {:live_redirect, %{to: "/workspaces"}}} =
             live(conn, "/workspaces/#{other.workspace.id}/docs/#{page.id}")
  end

  test "deleting a confirmed page returns its readers to the directory", %{
    conn: conn,
    scope: scope
  } do
    {:ok, page} = Documentation.save(scope, %Page{}, %{title: "Disposable"})
    {:ok, keep} = Documentation.save(scope, %Page{}, %{title: "Keep"})
    directory = "/workspaces/#{scope.workspace.id}/docs"
    {:ok, view, _} = live(conn, "#{directory}/#{page.id}")
    {:ok, reader, _} = live(second_conn(conn), "#{directory}/#{page.id}")
    assert has_element?(view, "#delete-doc[data-confirm*='Disposable']")
    view |> element("#delete-doc") |> render_click()
    assert_patch(view, directory)
    assert_patch(reader, directory)
    assert Documentation.get_page(scope, page.id) == nil
    assert Documentation.get_page(scope, keep.id) == keep
  end
end
