defmodule FocusGuildWeb.RoomLive.FormComponent do
  use FocusGuildWeb, :live_component
  require Logger

  alias FocusGuild.Rooms

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <h2 class="text-xl font-bold text-white mb-6"><%= @title %></h2>

      <.form
        for={@form}
        id="room-form"
        phx-target={@myself}
        phx-change="validate"
        phx-submit="save"
        class="space-y-5"
      >
        <div>
          <label for="room_name" class="block text-sm font-medium text-zinc-300 mb-1">Room Name</label>
          <input
            type="text"
            name={@form[:name].name}
            id="room_name"
            value={@form[:name].value}
            phx-debounce="300"
            class="w-full rounded-lg border border-zinc-600 bg-zinc-700/50 px-3 py-2 text-white placeholder-zinc-500 focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500 transition-colors"
            placeholder="e.g., Deep Work Den"
          />
          <p :if={@form[:name].errors != []} class="mt-1 text-sm text-red-400">
            <%= Enum.map_join(@form[:name].errors, ", ", fn {msg, _} -> msg end) %>
          </p>
        </div>

        <div>
          <label for="room_description" class="block text-sm font-medium text-zinc-300 mb-1">Description</label>
          <textarea
            name={@form[:description].name}
            id="room_description"
            rows="3"
            phx-debounce="300"
            class="w-full rounded-lg border border-zinc-600 bg-zinc-700/50 px-3 py-2 text-white placeholder-zinc-500 focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500 transition-colors"
            placeholder="What's this room about?"
          ><%= @form[:description].value %></textarea>
        </div>

        <div>
          <label for="room_max_members" class="block text-sm font-medium text-zinc-300 mb-1">Max Members</label>
          <input
            type="number"
            name={@form[:max_members].name}
            id="room_max_members"
            value={@form[:max_members].value || 10}
            min="1"
            max="50"
            class="w-full rounded-lg border border-zinc-600 bg-zinc-700/50 px-3 py-2 text-white placeholder-zinc-500 focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500 transition-colors"
          />
        </div>

        <div class="flex justify-end gap-3 pt-2">
          <.link
            patch={@patch}
            class="rounded-lg border border-zinc-600 bg-zinc-700/50 px-4 py-2 text-sm font-medium text-zinc-300 hover:bg-zinc-700 transition-colors"
          >
            Cancel
          </.link>
          <button
            type="submit"
            phx-disable-with="Creating..."
            class="rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-500 transition-colors"
          >
            Create Room
          </button>
        </div>
      </.form>
    </div>
    """
  end

  @impl true
  def update(%{room: room} = assigns, socket) do
    changeset = Rooms.change_room(room)

    {:ok,
     socket
     |> assign(assigns)
     |> assign_form(changeset)}
  end

  @impl true
  def handle_event("validate", %{"room" => room_params}, socket) do
    changeset =
      socket.assigns.room
      |> Rooms.change_room(room_params)
      |> Map.put(:action, :validate)

    {:noreply, assign_form(socket, changeset)}
  end

  def handle_event("save", %{"room" => room_params}, socket) do
    user = socket.assigns[:current_user]

    Logger.info("Room creation submitted",
      module: __MODULE__,
      room_name: room_params["name"],
      user_id: user && user.id
    )

    case Rooms.create_room(room_params, created_by: user) do
      {:ok, _room} ->
        {:noreply,
         socket
         |> put_flash(:info, "Room created successfully!")
         |> push_patch(to: socket.assigns.patch)}

      {:error, %Ecto.Changeset{} = changeset} ->
        Logger.warning("Room creation validation failed",
          module: __MODULE__,
          errors: inspect(changeset.errors)
        )

        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end
end
