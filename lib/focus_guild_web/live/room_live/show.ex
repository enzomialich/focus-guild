defmodule FocusGuildWeb.RoomLive.Show do
  use FocusGuildWeb, :live_view

  require Logger
  require OpenTelemetry.Tracer, as: Tracer

  alias FocusGuild.Rooms
  alias FocusGuild.TimerServer
  alias FocusGuild.Presence

  @presence_topic_prefix "room:presence:"
  @timer_topic_prefix "room:timer:"

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    Tracer.with_span "room.join", attributes: %{"room.slug" => slug} do
      room = Rooms.get_room_by_slug!(slug)
      current_user = socket.assigns.current_user
      user_id = to_string(current_user.id)
      username = current_user.username

      existing_members =
        if connected?(socket), do: list_presences(room.id), else: []

      if connected?(socket) do
        TimerServer.ensure_started(room.id)
        Phoenix.PubSub.subscribe(FocusGuild.PubSub, @timer_topic_prefix <> "#{room.id}")
        Phoenix.PubSub.subscribe(FocusGuild.PubSub, @presence_topic_prefix <> "#{room.id}")

        Presence.track(self(), @presence_topic_prefix <> "#{room.id}", user_id, %{
          username: username,
          joined_at: DateTime.utc_now() |> DateTime.to_iso8601()
        })
      end

      timer_state = TimerServer.get_state(room.id)
      presences = if connected?(socket), do: list_presences(room.id), else: []

      Tracer.set_attributes(%{
        "room.id" => room.id,
        "room.name" => room.name,
        "room.slug" => room.slug,
        "room.max_members" => room.max_members,
        "room.members_count" => length(presences),
        "room.members" => Enum.map_join(presences, ", ", & &1.username),
        "room.existing_members_before_join" => Enum.map_join(existing_members, ", ", & &1.username),
        "room.timer.status" => to_string(timer_state.status),
        "room.timer.seconds_remaining" => timer_state.seconds_remaining,
        "user.id" => current_user.id,
        "user.username" => username
      })

      existing_usernames = Enum.map_join(existing_members, ", ", & &1.username)
      all_usernames = Enum.map_join(presences, ", ", & &1.username)

      Logger.info("User joined room",
        module: __MODULE__,
        user_id: current_user.id,
        username: username,
        room_id: room.id,
        room_name: room.name,
        room_slug: room.slug,
        members_before_join: existing_usernames,
        members_after_join: all_usernames,
        members_count: length(presences),
        timer_status: to_string(timer_state.status)
      )

      {:ok,
       socket
       |> assign(:room, room)
       |> assign(:page_title, room.name)
       |> assign(:user_id, user_id)
       |> assign(:username, username)
       |> assign(:timer, timer_state)
       |> assign(:presences, presences)}
    end
  end

  @impl true
  def handle_event("start_timer", _params, socket) do
    Logger.info("Timer action: start",
      module: __MODULE__,
      room_id: socket.assigns.room.id,
      user: socket.assigns.username
    )

    TimerServer.start_timer(socket.assigns.room.id)
    {:noreply, socket}
  end

  def handle_event("pause_timer", _params, socket) do
    Logger.info("Timer action: pause",
      module: __MODULE__,
      room_id: socket.assigns.room.id,
      user: socket.assigns.username
    )

    TimerServer.pause_timer(socket.assigns.room.id)
    {:noreply, socket}
  end

  def handle_event("reset_timer", _params, socket) do
    Logger.info("Timer action: reset",
      module: __MODULE__,
      room_id: socket.assigns.room.id,
      user: socket.assigns.username
    )

    TimerServer.reset_timer(socket.assigns.room.id)
    {:noreply, socket}
  end

  @impl true
  def handle_info({:timer_update, timer_state}, socket) do
    {:noreply, assign(socket, :timer, timer_state)}
  end

  def handle_info(
        %Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{joins: joins, leaves: leaves}},
        socket
      ) do
    Tracer.with_span "room.presence_changed" do
      presences = list_presences(socket.assigns.room.id)
      room = socket.assigns.room

      joined_usernames =
        joins
        |> Enum.map(fn {_id, %{metas: [meta | _]}} -> meta.username end)
        |> Enum.join(", ")

      left_usernames =
        leaves
        |> Enum.map(fn {_id, %{metas: [meta | _]}} -> meta.username end)
        |> Enum.join(", ")

      current_members = Enum.map_join(presences, ", ", & &1.username)

      Tracer.set_attributes(%{
        "room.id" => room.id,
        "room.name" => room.name,
        "room.members_count" => length(presences),
        "room.members" => current_members,
        "room.users_joined" => joined_usernames,
        "room.users_left" => left_usernames
      })

      if joined_usernames != "" do
        Logger.info("User entered room",
          module: __MODULE__,
          room_id: room.id,
          room_name: room.name,
          users_joined: joined_usernames,
          current_members: current_members,
          members_count: length(presences)
        )
      end

      if left_usernames != "" do
        Logger.info("User left room",
          module: __MODULE__,
          room_id: room.id,
          room_name: room.name,
          users_left: left_usernames,
          current_members: current_members,
          members_count: length(presences)
        )
      end

      lobby_presences =
        Enum.map(presences, fn p -> %{username: p.username} end)

      Phoenix.PubSub.broadcast(
        FocusGuild.PubSub,
        "rooms:presence_updates",
        {:presence_updated, room.id, lobby_presences}
      )

      {:noreply, assign(socket, :presences, presences)}
    end
  end

  defp list_presences(room_id) do
    @presence_topic_prefix
    |> Kernel.<>("#{room_id}")
    |> Presence.list()
    |> Enum.map(fn {user_id, %{metas: [meta | _]}} ->
      %{user_id: user_id, username: meta.username, joined_at: meta.joined_at}
    end)
    |> Enum.sort_by(& &1.joined_at)
  end

  defp format_time(seconds) when is_integer(seconds) and seconds >= 0 do
    m = div(seconds, 60)
    s = rem(seconds, 60)
    "#{String.pad_leading("#{m}", 2, "0")}:#{String.pad_leading("#{s}", 2, "0")}"
  end

  defp timer_progress(timer) do
    if timer.duration > 0 do
      ((timer.duration - timer.seconds_remaining) / timer.duration * 100)
      |> Float.round(1)
    else
      0.0
    end
  end

  defp status_color(:idle), do: "text-zinc-400"
  defp status_color(:running), do: "text-emerald-400"
  defp status_color(:paused), do: "text-amber-400"
  defp status_color(:finished), do: "text-indigo-400"

  defp status_label(:idle), do: "Ready"
  defp status_label(:running), do: "Focusing..."
  defp status_label(:paused), do: "Paused"
  defp status_label(:finished), do: "Session Complete!"

  @impl true
  def render(assigns) do
    ~H"""
    <div class="max-w-3xl mx-auto">
      <%!-- Header --%>
      <div class="mb-8">
        <.link navigate={~p"/"} class="inline-flex items-center gap-1 text-sm text-zinc-400 hover:text-white transition-colors mb-4">
          <svg xmlns="http://www.w3.org/2000/svg" class="h-4 w-4" viewBox="0 0 20 20" fill="currentColor">
            <path fill-rule="evenodd" d="M9.707 16.707a1 1 0 01-1.414 0l-6-6a1 1 0 010-1.414l6-6a1 1 0 011.414 1.414L5.414 9H17a1 1 0 110 2H5.414l4.293 4.293a1 1 0 010 1.414z" clip-rule="evenodd" />
          </svg>
          Back to rooms
        </.link>
        <h1 class="text-3xl font-bold text-white"><%= @room.name %></h1>
        <p class="mt-1 text-zinc-400"><%= @room.description || "Focus together." %></p>
      </div>

      <div class="grid gap-6 lg:grid-cols-3">
        <%!-- Timer Panel --%>
        <div class="lg:col-span-2">
          <div class="rounded-2xl border border-zinc-700/50 bg-zinc-800/50 p-8">
            <%!-- Status Badge --%>
            <div class="text-center mb-6">
              <span class={"inline-flex items-center gap-2 rounded-full px-3 py-1 text-sm font-medium #{status_color(@timer.status)}"}>
                <span :if={@timer.status == :running} class="relative flex h-2 w-2">
                  <span class="animate-ping absolute inline-flex h-full w-full rounded-full bg-emerald-400 opacity-75"></span>
                  <span class="relative inline-flex rounded-full h-2 w-2 bg-emerald-500"></span>
                </span>
                <span :if={@timer.status != :running} class="h-2 w-2 rounded-full bg-current"></span>
                <%= status_label(@timer.status) %>
              </span>
            </div>

            <%!-- Circular Progress + Timer --%>
            <div class="relative mx-auto w-64 h-64 mb-8">
              <svg class="w-full h-full -rotate-90" viewBox="0 0 100 100">
                <circle cx="50" cy="50" r="45" fill="none" stroke-width="3" class="stroke-zinc-700/50" />
                <circle
                  cx="50"
                  cy="50"
                  r="45"
                  fill="none"
                  stroke-width="3"
                  stroke-linecap="round"
                  class="stroke-indigo-500 transition-all duration-1000 ease-linear"
                  stroke-dasharray="282.7"
                  stroke-dashoffset={282.7 - 282.7 * timer_progress(@timer) / 100}
                />
              </svg>
              <div class="absolute inset-0 flex flex-col items-center justify-center">
                <span class="text-5xl font-mono font-bold text-white tracking-wider">
                  <%= format_time(@timer.seconds_remaining) %>
                </span>
                <span class="text-xs text-zinc-500 mt-1 uppercase tracking-widest">remaining</span>
              </div>
            </div>

            <%!-- Controls --%>
            <div class="flex items-center justify-center gap-3">
              <button
                :if={@timer.status in [:idle, :paused, :finished]}
                phx-click="start_timer"
                class="inline-flex items-center gap-2 rounded-xl bg-indigo-600 px-6 py-3 text-sm font-semibold text-white shadow-lg shadow-indigo-600/25 hover:bg-indigo-500 transition-all hover:shadow-indigo-600/40"
              >
                <svg xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" viewBox="0 0 20 20" fill="currentColor">
                  <path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zM9.555 7.168A1 1 0 008 8v4a1 1 0 001.555.832l3-2a1 1 0 000-1.664l-3-2z" clip-rule="evenodd" />
                </svg>
                <%= if @timer.status == :finished, do: "Restart", else: "Start" %>
              </button>

              <button
                :if={@timer.status == :running}
                phx-click="pause_timer"
                class="inline-flex items-center gap-2 rounded-xl bg-amber-600 px-6 py-3 text-sm font-semibold text-white shadow-lg shadow-amber-600/25 hover:bg-amber-500 transition-all"
              >
                <svg xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" viewBox="0 0 20 20" fill="currentColor">
                  <path fill-rule="evenodd" d="M18 10a8 8 0 11-16 0 8 8 0 0116 0zM7 8a1 1 0 012 0v4a1 1 0 11-2 0V8zm5-1a1 1 0 00-1 1v4a1 1 0 102 0V8a1 1 0 00-1-1z" clip-rule="evenodd" />
                </svg>
                Pause
              </button>

              <button
                :if={@timer.status != :idle}
                phx-click="reset_timer"
                class="inline-flex items-center gap-2 rounded-xl border border-zinc-600 bg-zinc-700/50 px-6 py-3 text-sm font-semibold text-zinc-300 hover:bg-zinc-700 hover:text-white transition-all"
              >
                <svg xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" viewBox="0 0 20 20" fill="currentColor">
                  <path fill-rule="evenodd" d="M4 2a1 1 0 011 1v2.101a7.002 7.002 0 0111.601 2.566 1 1 0 11-1.885.666A5.002 5.002 0 005.999 7H9a1 1 0 010 2H4a1 1 0 01-1-1V3a1 1 0 011-1zm.008 9.057a1 1 0 011.276.61A5.002 5.002 0 0014.001 13H11a1 1 0 110-2h5a1 1 0 011 1v5a1 1 0 11-2 0v-2.101a7.002 7.002 0 01-11.601-2.566 1 1 0 01.61-1.276z" clip-rule="evenodd" />
                </svg>
                Reset
              </button>
            </div>
          </div>
        </div>

        <%!-- Presence Sidebar --%>
        <div>
          <div class="rounded-2xl border border-zinc-700/50 bg-zinc-800/50 p-6">
            <div class="flex items-center justify-between mb-4">
              <h2 class="text-sm font-semibold uppercase tracking-wider text-zinc-400">Online</h2>
              <span class="inline-flex items-center rounded-full bg-emerald-500/10 px-2.5 py-0.5 text-xs font-medium text-emerald-400">
                <%= length(@presences) %>
              </span>
            </div>

            <ul class="space-y-3">
              <li :for={presence <- @presences} class="flex items-center gap-3">
                <div class="relative">
                  <div class="flex h-8 w-8 items-center justify-center rounded-full bg-indigo-600/20 text-xs font-bold text-indigo-400">
                    <%= String.first(presence.username) |> String.upcase() %>
                  </div>
                  <span class="absolute -bottom-0.5 -right-0.5 h-2.5 w-2.5 rounded-full border-2 border-zinc-800 bg-emerald-500"></span>
                </div>
                <div>
                  <p class={"text-sm font-medium #{if presence.user_id == @user_id, do: "text-indigo-300", else: "text-zinc-200"}"}>
                    <%= presence.username %>
                    <span :if={presence.user_id == @user_id} class="text-xs text-zinc-500">(you)</span>
                  </p>
                </div>
              </li>
            </ul>

            <div :if={@presences == []} class="text-center py-8 text-zinc-500 text-sm">
              No one here yet...
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end
end
