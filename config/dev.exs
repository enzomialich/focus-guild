import Config

config :focus_guild, FocusGuild.Repo,
  username: "postgres",
  password: "password",
  hostname: System.get_env("DB_HOST", "localhost"),
  database: "focus_guild_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

config :focus_guild, FocusGuildWeb.Endpoint,
  http: [ip: {0, 0, 0, 0}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "dev_only_secret_key_base_that_is_at_least_64_bytes_long_for_focus_guild_app_ok",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:focus_guild, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:focus_guild, ~w(--watch)]}
  ]

config :focus_guild, FocusGuildWeb.Endpoint,
  live_reload: [
    patterns: [
      ~r"priv/static/(?!uploads/).*(js|css|png|jpeg|jpg|gif|svg)$",
      ~r"lib/focus_guild_web/(controllers|live|components)/.*(ex|heex)$"
    ]
  ]

config :focus_guild, dev_routes: true

config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, :debug_heex_annotations, true
