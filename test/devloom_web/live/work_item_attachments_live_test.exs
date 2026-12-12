defmodule DevloomWeb.WorkItemAttachmentsLiveTest do
  use DevloomWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Devloom.AccountsFixtures
  alias Devloom.Boards
  alias Devloom.Boards.WorkItemAttachment
  alias Devloom.Repo

  setup %{conn: conn}, do: setup_workspace(conn)

  test "uploads survive ticket validation and can be downloaded from the saved ticket", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, board_path(conn))
    view |> element("#new-work-item") |> render_click()
    assert has_element?(view, "#work-item-attachments input[type='file'][multiple]")
    assert has_element?(view, ~s(#work-item-attachments[aria-label="Attachments"]))
    assert has_element?(view, "#work-item-attachment-dropzone label[for]", "Upload a File")

    contents = <<0, 1, 2, 255>>

    upload =
      file_input(view, "#work-item-form", :attachments, [
        file("recording.bin", contents),
        file("notes.txt", "More details")
      ])

    render_upload(upload, "recording.bin", 50)
    assert has_element?(view, "#pending-item-attachments progress[value='50']")

    render_upload(upload, "recording.bin", 50)
    render_upload(upload, "notes.txt")
    assert has_element?(view, "#pending-item-attachments li:first-child", "Ready")
    view |> form("#work-item-form", work_item: %{title: ""}) |> render_submit()

    assert has_element?(view, "#pending-item-attachments li:nth-child(2)")
    assert Boards.list_work_items(scope) == []

    view |> form("#work-item-form", work_item: %{title: "Ticket with files"}) |> render_submit()

    [item] = Boards.list_work_items(scope)
    [recording, notes] = Boards.list_work_item_attachments(scope, item)
    view |> element("#edit-item-#{item.id}") |> render_click()

    path = attachment_path(conn, item.id, recording.id)
    assert has_element?(view, ~s(#saved-item-attachments a[href="#{path}"]), "recording.bin")
    assert has_element?(view, "#saved-item-attachments a", "notes.txt")
    assert notes.filename == "notes.txt"

    response = get(second_conn(conn), path)
    assert response(response, 200) == contents

    assert get_resp_header(response, "content-disposition") == [
             "attachment; filename=\"recording.bin\""
           ]

    assert get_resp_header(response, "content-type") == ["application/octet-stream"]

    outsider = log_in_user(build_conn(), AccountsFixtures.user_fixture())
    assert response(get(outsider, path), 404)
    assert response(get(second_conn(conn), attachment_path(conn, item.id + 1, recording.id)), 404)

    view |> element("#delete-work-item") |> render_click()
    view |> element("#confirm-delete-work-item") |> render_click()
    refute Repo.get(WorkItemAttachment, recording.id)
    assert response(get(second_conn(conn), path), 404)
  end

  test "removing a file and closing the drawer discard pending attachments", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, board_path(conn))
    view |> element("#new-work-item") |> render_click()

    upload =
      file_input(view, "#work-item-form", :attachments, [
        file("remove.txt", "Remove this file"),
        file("cancel.txt", "Discard this draft")
      ])

    render_upload(upload, "remove.txt")
    render_upload(upload, "cancel.txt")

    view
    |> element(~s(#pending-item-attachments button[aria-label="Remove remove.txt"]))
    |> render_click()

    refute has_element?(view, "#pending-item-attachments", "remove.txt")
    assert has_element?(view, "#pending-item-attachments", "cancel.txt")

    view |> element("#close-work-item") |> render_click()
    view |> element("#new-work-item") |> render_click()
    refute has_element?(view, "#pending-item-attachments")

    view |> form("#work-item-form", work_item: %{title: "Fresh ticket"}) |> render_submit()
    [item] = Boards.list_work_items(scope)
    assert Boards.list_work_item_attachments(scope, item) == []
  end

  test "an oversized file is reported and the draft can be saved after removing it", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, board_path(conn))
    view |> element("#new-work-item") |> render_click()

    oversized = file("large.bin", :binary.copy("x", WorkItemAttachment.max_file_size() + 1))
    upload = file_input(view, "#work-item-form", :attachments, [oversized])

    assert {:error, [[_ref, :too_large]]} = render_upload(upload, "large.bin")
    assert has_element?(view, "#pending-item-attachments [role='alert']", "larger than")

    view
    |> form("#work-item-form", work_item: %{title: "Ticket with an oversized file"})
    |> render_submit()

    assert Boards.list_work_items(scope) == []

    view
    |> element(~s(#pending-item-attachments button[aria-label="Remove large.bin"]))
    |> render_click()

    view
    |> form("#work-item-form", work_item: %{title: "Ticket with an oversized file"})
    |> render_submit()

    assert [%{title: "Ticket with an oversized file"}] = Boards.list_work_items(scope)
  end

  defp file(name, contents) do
    %{name: name, content: contents, type: "application/octet-stream", last_modified: 0}
  end

  defp attachment_path(conn, item_id, attachment_id) do
    "#{board_path(conn)}/items/#{item_id}/attachments/#{attachment_id}"
  end
end
