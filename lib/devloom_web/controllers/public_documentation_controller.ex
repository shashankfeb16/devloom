defmodule DevloomWeb.PublicDocumentationController do
  use DevloomWeb, :controller

  alias Devloom.Documentation

  def show(conn, %{"token" => token}) do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_header("referrer-policy", "no-referrer")
      |> put_resp_header("x-robots-tag", "noindex, nofollow")

    case Documentation.get_public_page(token) do
      nil ->
        send_resp(conn, 404, "This public link is unavailable.")

      page ->
        conn
        |> put_layout(false)
        |> render(:show,
          page: page,
          page_title: page.title,
          token: token,
          images: Documentation.list_public_images(token)
        )
    end
  end
end
