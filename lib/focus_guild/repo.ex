defmodule FocusGuild.Repo do
  use Ecto.Repo,
    otp_app: :focus_guild,
    adapter: Ecto.Adapters.Postgres
end
