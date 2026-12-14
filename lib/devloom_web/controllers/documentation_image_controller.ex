defmodule DevloomWeb.DocumentationImageController do
  use DevloomWeb, :controller
  alias Devloom.{Documentation, Workspaces}

  def show(conn, %{"workspace_id" => workspace, "id" => id}) do
    conn = put_resp_header(conn, "cache-control", "private, no-store")

    with {:ok, scope} <- Workspaces.fetch_scope(conn.assigns.current_scope, workspace),
         {mime, bytes} <- Documentation.get_image(scope, id) do
      serve(conn, mime, bytes)
    else
      _ -> send_resp(conn, 404, "Image unavailable")
    end
  end

  def public_image(conn, %{"token" => token, "id" => id}) do
    conn = put_resp_header(conn, "cache-control", "private, no-store")

    case Documentation.get_public_image(token, id) do
      {mime, bytes} -> serve(conn, mime, bytes)
      nil -> send_resp(conn, 404, "Image unavailable")
    end
  end

  defp serve(conn, mime, bytes) do
    conn
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header(
      "content-security-policy",
      "sandbox; default-src 'none'; style-src 'unsafe-inline'; img-src data:"
    )
    |> put_resp_content_type(mime, nil)
    |> send_resp(200, bytes)
  end
end
