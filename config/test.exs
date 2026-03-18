import Config

config :focus_guild, FocusGuild.Repo,
  username: "postgres",
  password: "password",
  hostname: System.get_env("DB_HOST", "localhost"),
  database: "focus_guild_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :focus_guild, FocusGuildWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "test_only_secret_key_base_that_is_at_least_64_bytes_long_for_focus_guild_app_ok",
  server: false

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, :enable_expensive_runtime_checks, true

config :opentelemetry,
  traces_exporter: :none
