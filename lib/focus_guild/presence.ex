defmodule FocusGuild.Presence do
  @moduledoc """
  Tracks which users are present in each Guild Room.
  """
  use Phoenix.Presence,
    otp_app: :focus_guild,
    pubsub_server: FocusGuild.PubSub
end
