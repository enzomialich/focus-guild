defmodule FocusGuildWeb.RoomLive.Index do
  use FocusGuildWeb, :live_view

  require Logger
  require OpenTelemetry.Tracer, as: Tracer

  alias FocusGuild.Rooms
  alias FocusGuild.Rooms.Room
  alias FocusGuild.Presence

  @presence_topic_prefix "room:presence:"

  @impl true
  def mount(_params, _session, socket) do
    Tracer.with_span "lobby.view" do
      rooms = Rooms.list_rooms()

      if connected?(socket) do
        Phoenix.PubSub.subscribe(FocusGuild.PubSub, "rooms:lobby")
        Phoenix.PubSub.subscribe(FocusGuild.PubSub, "rooms:presence_updates")
      end

      room_presences = build_room_presences(rooms)

      total_online =
        room_presences
        |> Map.values()
        |> Enum.map(&length/1)
        |> Enum.sum()

      Tracer.set_attributes(%{
        "lobby.rooms_count" => length(rooms),
        "lobby.total_members_online" => total_online,
        "user.id" => socket.assigns.current_user && socket.assigns.current_user.id || 0
      })

      Logger.info("Lobby viewed",
        module: __MODULE__,
        rooms_count: length(rooms),
        total_online: total_online,
        user_id: socket.assigns.current_user && socket.assigns.current_user.id
      )

      {:ok,
       socket
       |> assign(:page_title, "Guild Rooms")
       |> assign(:room_presences, room_presences)
       |> stream(:rooms, rooms)}
    end
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    socket
    |> assign(:page_title, "Create Room")
    |> assign(:room, %Room{})
  end

  defp apply_action(socket, :index, _params) do
    socket
    |> assign(:page_title, "Guild Rooms")
    |> assign(:room, nil)
  end

  @impl true
  def handle_info({:room_created, room}, socket) do
    room_presences = Map.put(socket.assigns.room_presences, room.id, [])
    {:noreply, socket |> assign(:room_presences, room_presences) |> stream_insert(:rooms, room, at: 0)}
  end

  def handle_info({:presence_updated, room_id, presences}, socket) do
    room_presences = Map.put(socket.assigns.room_presences, room_id, presences)
    {:noreply, assign(socket, :room_presences, room_presences)}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    room = Rooms.get_room!(id)

    Logger.info("Room deletion requested",
      module: __MODULE__,
      room_id: room.id,
      room_name: room.name,
      user_id: socket.assigns.current_user && socket.assigns.current_user.id
    )

    {:ok, _} = Rooms.delete_room(room)
    room_presences = Map.delete(socket.assigns.room_presences, room.id)
    {:noreply, socket |> assign(:room_presences, room_presences) |> stream_delete(:rooms, room)}
  end

  defp build_room_presences(rooms) do
    Map.new(rooms, fn room ->
      presences =
        (@presence_topic_prefix <> "#{room.id}")
        |> Presence.list()
        |> Enum.map(fn {_user_id, %{metas: [meta | _]}} ->
          %{username: meta.username}
        end)

      {room.id, presences}
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="max-w-4xl mx-auto">
      <div class="flex items-center justify-between mb-8">
        <div>
          <h1 class="text-3xl font-bold text-white">Guild Rooms</h1>
          <p class="mt-1 text-zinc-400">Join a focus room or create your own</p>
        </div>
        <.link
          patch={~p"/rooms/new"}
          class="inline-flex items-center gap-2 rounded-lg bg-indigo-600 px-4 py-2.5 text-sm font-semibold text-white shadow-sm hover:bg-indigo-500 transition-colors"
        >
          <svg xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" viewBox="0 0 20 20" fill="currentColor">
            <path fill-rule="evenodd" d="M10 3a1 1 0 011 1v5h5a1 1 0 110 2h-5v5a1 1 0 11-2 0v-5H4a1 1 0 110-2h5V4a1 1 0 011-1z" clip-rule="evenodd" />
          </svg>
          New Room
        </.link>
      </div>

      <div id="rooms" phx-update="stream" class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        <.link
          :for={{dom_id, room} <- @streams.rooms}
          id={dom_id}
          navigate={~p"/rooms/#{room.slug}"}
          class="group relative rounded-xl border border-zinc-700/50 bg-zinc-800/50 p-6 hover:border-indigo-500/50 hover:bg-zinc-800 transition-all duration-200"
        >
          <div class="flex items-start justify-between">
            <div class="flex h-10 w-10 items-center justify-center rounded-lg bg-indigo-600/20 text-indigo-400">
              <svg xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" viewBox="0 0 20 20" fill="currentColor">
                <path d="M13 6a3 3 0 11-6 0 3 3 0 016 0zM18 8a2 2 0 11-4 0 2 2 0 014 0zM14 15a4 4 0 00-8 0v3h8v-3zM6 8a2 2 0 11-4 0 2 2 0 014 0zM16 18v-3a5.972 5.972 0 00-.75-2.906A3.005 3.005 0 0119 15v3h-3zM4.75 12.094A5.973 5.973 0 004 15v3H1v-3a3 3 0 013.75-2.906z" />
              </svg>
            </div>
            <span class="inline-flex items-center rounded-full bg-zinc-700/50 px-2 py-1 text-xs text-zinc-400">
              max <%= room.max_members %>
            </span>
          </div>
          <h3 class="mt-4 text-lg font-semibold text-white group-hover:text-indigo-300 transition-colors">
            <%= room.name %>
          </h3>
          <p class="mt-1 text-sm text-zinc-400 line-clamp-2">
            <%= room.description || "A place to focus together." %>
          </p>

          <% presences = Map.get(@room_presences, room.id, []) %>

          <div :if={presences != []} class="mt-3 flex flex-wrap gap-1">
            <span
              :for={p <- Enum.take(presences, 5)}
              class="inline-flex items-center gap-1 rounded-full bg-emerald-500/10 px-2 py-0.5 text-xs text-emerald-400"
            >
              <span class="h-1.5 w-1.5 rounded-full bg-emerald-500"></span>
              <%= p.username %>
            </span>
            <span
              :if={length(presences) > 5}
              class="inline-flex items-center rounded-full bg-zinc-700/50 px-2 py-0.5 text-xs text-zinc-400"
            >
              +<%= length(presences) - 5 %> more
            </span>
          </div>

          <div class="mt-4 flex items-center justify-between">
            <div class="flex items-center text-xs text-zinc-500">
              <svg xmlns="http://www.w3.org/2000/svg" class="mr-1 h-3.5 w-3.5" viewBox="0 0 20 20" fill="currentColor">
                <path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zm1-12a1 1 0 10-2 0v4a1 1 0 00.293.707l2.828 2.829a1 1 0 101.415-1.415L11 9.586V6z" clip-rule="evenodd" />
              </svg>
              25 min sessions
            </div>
            <div :if={presences != []} class="flex items-center gap-1.5">
              <span class="relative flex h-2 w-2">
                <span class="animate-ping absolute inline-flex h-full w-full rounded-full bg-emerald-400 opacity-75"></span>
                <span class="relative inline-flex rounded-full h-2 w-2 bg-emerald-500"></span>
              </span>
              <span class="text-xs font-medium text-emerald-400"><%= length(presences) %> online</span>
            </div>
            <div :if={presences == []} class="flex items-center gap-1.5">
              <span class="h-2 w-2 rounded-full bg-zinc-600"></span>
              <span class="text-xs text-zinc-500">empty</span>
            </div>
          </div>
        </.link>
      </div>

      <.modal :if={@live_action == :new} id="new-room-modal" show on_cancel={JS.patch(~p"/")}>
        <.live_component
          module={FocusGuildWeb.RoomLive.FormComponent}
          id={:new}
          title="Create a Guild Room"
          action={@live_action}
          room={@room}
          current_user={@current_user}
          patch={~p"/"}
        />
      </.modal>
    </div>
    """
  end
end
