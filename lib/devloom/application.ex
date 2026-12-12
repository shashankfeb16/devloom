defmodule Devloom.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      DevloomWeb.Telemetry,
      Devloom.Repo,
      {DNSCluster, query: Application.get_env(:devloom, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Devloom.PubSub},
      DevloomWeb.Presence,
      Devloom.Meetings.Reconciler,
      Devloom.Meetings.RecordingReconciler,
      {Task.Supervisor, name: Devloom.Meetings.MediaTasks},
      Devloom.Meetings.RecordingTextWorker,
      Devloom.Documentation.MentionMailer,
      # Start a worker by calling: Devloom.Worker.start_link(arg)
      # {Devloom.Worker, arg},
      # Start to serve requests, typically the last entry
      DevloomWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Devloom.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    DevloomWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
