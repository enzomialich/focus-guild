defmodule FocusGuild.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    OpentelemetryLoggerMetadata.setup()
    setup_opentelemetry()

    children = [
      FocusGuildWeb.Telemetry,
      FocusGuild.Repo,
      {DNSCluster, query: Application.get_env(:focus_guild, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: FocusGuild.PubSub},
      FocusGuild.Presence,
      {Registry, keys: :unique, name: FocusGuild.TimerRegistry},
      {DynamicSupervisor, name: FocusGuild.TimerSupervisor, strategy: :one_for_one},
      FocusGuild.RoomMonitor,
      FocusGuildWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: FocusGuild.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    FocusGuildWeb.Endpoint.config_change(changed, removed)
    :ok
  end
  defp setup_opentelemetry do
  OpentelemetryBandit.setup()
  OpentelemetryPhoenix.setup(adapter: :bandit)
  OpentelemetryEcto.setup([:focus_guild, :repo])
  end
end
