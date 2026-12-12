defmodule Devloom.Documentation.MentionMailer do
  @moduledoc "Delivers queued mention emails through Resend."
  use GenServer
  require Logger
  alias Devloom.Repo

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    schedule(5_000)
    {:ok, opts}
  end

  @impl true
  def handle_info(:deliver, opts) do
    delay =
      with key when key not in [nil, ""] <- System.get_env("RESEND_API_KEY"),
           from when from not in [nil, ""] <- System.get_env("MENTION_EMAIL_FROM"),
           {:ok, :processed} <- deliver_one(key, from) do
        100
      else
        _ -> 15_000
      end

    schedule(delay)
    {:noreply, opts}
  end

  defp schedule(delay), do: Process.send_after(self(), :deliver, delay)

  def deliver_one(key, from, request_options \\ []) do
    Repo.transaction(fn ->
      query = """
      SELECT e.id, p.workspace_id, p.id, p.title, u.email, m.id, p.body
      FROM documentation_mention_emails e
      JOIN documentation_pages p ON p.id = e.page_id
      JOIN users u ON u.id = e.user_id
      LEFT JOIN workspace_memberships m ON m.workspace_id = p.workspace_id AND m.user_id = e.user_id
      WHERE e.available_at <= timezone('UTC', now())
      ORDER BY e.available_at, e.id LIMIT 1 FOR UPDATE OF e SKIP LOCKED
      """

      case Repo.query!(query).rows do
        [] ->
          :empty

        [[id, workspace, page, title, email, membership, body]] ->
          if membership && String.contains?(String.downcase(body || ""), "@{#{email}}") do
            link = "#{DevloomWeb.Endpoint.url()}/workspaces/#{workspace}/docs/#{page}"

            payload = %{
              from: from,
              to: [email],
              subject: "You were mentioned in #{title}",
              text: "A teammate mentioned you in #{title}.\n\nOpen the post: #{link}"
            }

            opts = [
              url: "https://api.resend.com/emails",
              auth: {:bearer, key},
              json: payload,
              headers: [{"idempotency-key", "devloom-mention-#{id}"}],
              retry: false,
              receive_timeout: 5_000
            ]

            case Req.post(Keyword.merge(opts, request_options)) do
              {:ok, %{status: status}} when status in 200..299 ->
                remove(id)

              _ ->
                Logger.warning("Mention email delivery deferred for job #{id}")

                Repo.query!(
                  "UPDATE documentation_mention_emails SET available_at = timezone('UTC', now()) + interval '5 minutes' WHERE id = $1",
                  [id]
                )
            end
          else
            remove(id)
          end

          :processed
      end
    end)
  end

  defp remove(id), do: Repo.query!("DELETE FROM documentation_mention_emails WHERE id = $1", [id])
end
