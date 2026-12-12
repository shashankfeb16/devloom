defmodule DevloomWeb.WorkItemAttachmentController do
  use DevloomWeb, :controller

  alias Devloom.{Boards, Workspaces}

  def show(conn, %{"workspace_id" => workspace_id, "item_id" => item_id, "id" => id}) do
    with {:ok, scope} <- Workspaces.fetch_scope(conn.assigns.current_scope, workspace_id),
         %{filename: filename, content: content} <-
           Boards.get_work_item_attachment(scope, item_id, id) do
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> send_download({:binary, content},
        filename: filename,
        content_type: "application/octet-stream"
      )
    else
      _ -> send_resp(conn, :not_found, "Attachment not found")
    end
  end
end
