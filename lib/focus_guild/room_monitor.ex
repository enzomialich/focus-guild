defmodule FocusGuild.RoomMonitor do
  @moduledoc """
  Periodic health check that snapshots every room's state
  (members, timer) and exports it as manual OpenTelemetry traces.

  Runs every 30 seconds. Each cycle produces one parent span
  `rooms.health_check` with aggregate stats, plus one child span
  per active room with full details.
  """
  use GenServer
  require Logger
  require OpenTelemetry.Tracer, as: Tracer

  alias FocusGuild.Presence
  alias FocusGuild.TimerServer

  @interval :timer.seconds(30)
  @presence_topic_prefix "room:presence:"

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    Logger.info("Room monitor started", module: __MODULE__, interval_ms: @interval)
    schedule_check()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:check_rooms, state) do
    check_all_rooms()
    schedule_check()
    {:noreply, state}
  end

  defp schedule_check do
    Process.send_after(self(), :check_rooms, @interval)
  end

  defp check_all_rooms do
    Tracer.with_span "rooms.health_check" do
      rooms = FocusGuild.Rooms.list_rooms()

      snapshots =
        Enum.map(rooms, fn room ->
          presences = room_presences(room.id)
          timer = TimerServer.get_state(room.id)

          %{
            room: room,
            members: presences,
            members_count: length(presences),
            timer_status: timer.status,
            timer_seconds_remaining: timer.seconds_remaining
          }
        end)

      active_rooms = Enum.filter(snapshots, &(&1.members_count > 0))
      total_members = Enum.sum(Enum.map(snapshots, & &1.members_count))
      running_timers = Enum.count(snapshots, &(&1.timer_status == :running))

      Tracer.set_attributes(%{
        "health_check.rooms_total" => length(rooms),
        "health_check.rooms_active" => length(active_rooms),
        "health_check.members_total" => total_members,
        "health_check.timers_running" => running_timers
      })

      Logger.info("Health check completed",
        module: __MODULE__,
        rooms_total: length(rooms),
        rooms_active: length(active_rooms),
        members_total: total_members,
        timers_running: running_timers
      )

      Enum.each(snapshots, fn snapshot ->
        Tracer.with_span "rooms.health_check.room",
          attributes: %{
            "room.id" => snapshot.room.id,
            "room.name" => snapshot.room.name,
            "room.slug" => snapshot.room.slug,
            "room.max_members" => snapshot.room.max_members,
            "room.members_count" => snapshot.members_count,
            "room.members" => Enum.map_join(snapshot.members, ", ", & &1.username),
            "room.timer.status" => to_string(snapshot.timer_status),
            "room.timer.seconds_remaining" => snapshot.timer_seconds_remaining,
            "room.is_active" => snapshot.members_count > 0
          } do
          :ok
        end
      end)
    end
  end

  defp room_presences(room_id) do
    (@presence_topic_prefix <> "#{room_id}")
    |> Presence.list()
    |> Enum.map(fn {_user_id, %{metas: [meta | _]}} ->
      %{username: meta.username}
    end)
  end
end
