defmodule FocusGuild.TimerServer do
  @moduledoc """
  GenServer that manages a shared Pomodoro timer for a room.
  One process per room, registered via FocusGuild.TimerRegistry.
  Broadcasts state changes through PubSub so all connected LiveViews stay in sync.
  """
  use GenServer
  require Logger

  @default_duration 25 * 60
  @tick_interval 1_000

  defstruct room_id: nil,
            seconds_remaining: @default_duration,
            duration: @default_duration,
            status: :idle,
            tick_ref: nil

  # --- Public API ---

  def start_link(room_id) do
    GenServer.start_link(__MODULE__, room_id, name: via(room_id))
  end

  def ensure_started(room_id) do
    case DynamicSupervisor.start_child(
           FocusGuild.TimerSupervisor,
           {__MODULE__, room_id}
         ) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
    end
  end

  def get_state(room_id) do
    case Registry.lookup(FocusGuild.TimerRegistry, room_id) do
      [{pid, _}] -> GenServer.call(pid, :get_state)
      [] -> default_state(room_id)
    end
  end

  def start_timer(room_id), do: call(room_id, :start_timer)
  def pause_timer(room_id), do: call(room_id, :pause_timer)
  def reset_timer(room_id), do: call(room_id, :reset_timer)

  # --- GenServer Callbacks ---

  @impl true
  def init(room_id) do
    Logger.info("Timer server started", module: __MODULE__, room_id: room_id)
    {:ok, %__MODULE__{room_id: room_id}}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, serialize(state), state}
  end

  @impl true
  def handle_call(:start_timer, _from, %{status: :running} = state) do
    {:reply, :ok, state}
  end

  def handle_call(:start_timer, _from, %{status: :finished} = state) do
    ref = schedule_tick()
    new_state = %{state | seconds_remaining: state.duration, status: :running, tick_ref: ref}
    broadcast_state(new_state)

    Logger.info("Timer restarted after completion",
      module: __MODULE__,
      room_id: state.room_id,
      duration: state.duration
    )

    {:reply, :ok, new_state}
  end

  def handle_call(:start_timer, _from, state) do
    ref = schedule_tick()
    new_state = %{state | status: :running, tick_ref: ref}
    broadcast_state(new_state)

    Logger.info("Timer started",
      module: __MODULE__,
      room_id: state.room_id,
      seconds_remaining: state.seconds_remaining
    )

    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call(:pause_timer, _from, %{status: :running, tick_ref: ref} = state) do
    if ref, do: Process.cancel_timer(ref)
    new_state = %{state | status: :paused, tick_ref: nil}
    broadcast_state(new_state)

    Logger.info("Timer paused",
      module: __MODULE__,
      room_id: state.room_id,
      seconds_remaining: state.seconds_remaining
    )

    {:reply, :ok, new_state}
  end

  def handle_call(:pause_timer, _from, state) do
    {:reply, :ok, state}
  end

  @impl true
  def handle_call(:reset_timer, _from, %{tick_ref: ref} = state) do
    if ref, do: Process.cancel_timer(ref)

    new_state = %{
      state
      | seconds_remaining: state.duration,
        status: :idle,
        tick_ref: nil
    }

    broadcast_state(new_state)

    Logger.info("Timer reset",
      module: __MODULE__,
      room_id: state.room_id,
      duration: state.duration
    )

    {:reply, :ok, new_state}
  end

  @impl true
  def handle_info(:tick, %{seconds_remaining: 1} = state) do
    new_state = %{state | seconds_remaining: 0, status: :finished, tick_ref: nil}
    broadcast_state(new_state)

    Logger.info("Timer completed",
      module: __MODULE__,
      room_id: state.room_id,
      duration: state.duration
    )

    {:noreply, new_state}
  end

  def handle_info(:tick, %{status: :running} = state) do
    ref = schedule_tick()

    new_state = %{
      state
      | seconds_remaining: state.seconds_remaining - 1,
        tick_ref: ref
    }

    broadcast_state(new_state)
    {:noreply, new_state}
  end

  def handle_info(:tick, state) do
    {:noreply, state}
  end

  # --- Private Helpers ---

  defp via(room_id) do
    {:via, Registry, {FocusGuild.TimerRegistry, room_id}}
  end

  defp call(room_id, message) do
    ensure_started(room_id)
    GenServer.call(via(room_id), message)
  end

  defp schedule_tick do
    Process.send_after(self(), :tick, @tick_interval)
  end

  defp broadcast_state(state) do
    Phoenix.PubSub.broadcast(
      FocusGuild.PubSub,
      timer_topic(state.room_id),
      {:timer_update, serialize(state)}
    )
  end

  defp timer_topic(room_id), do: "room:timer:#{room_id}"

  defp serialize(%__MODULE__{} = s) do
    %{
      room_id: s.room_id,
      seconds_remaining: s.seconds_remaining,
      duration: s.duration,
      status: s.status
    }
  end

  defp default_state(room_id) do
    %{
      room_id: room_id,
      seconds_remaining: @default_duration,
      duration: @default_duration,
      status: :idle
    }
  end
end
