# Focus Guild

A collaborative Pomodoro-style focus room application built with **Elixir**, **Phoenix LiveView**, and **PostgreSQL**. Users create and join real-time focus rooms, share a synchronized Pomodoro timer, and see who's working alongside them — all updated live via WebSockets.

The project serves as a practical reference for **OpenTelemetry instrumentation in Elixir/Phoenix**, covering automatic and manual traces, structured JSON logging, and log-trace correlation exported to Datadog.

## Features

- **User authentication** — registration and login with hashed passwords (bcrypt)
- **Focus rooms** — create, join, and delete rooms with configurable member limits
- **Real-time presence** — see who's in each room before joining, with live updates via Phoenix Presence
- **Synchronized Pomodoro timer** — start, pause, and reset a shared timer per room (GenServer-backed)
- **Three themes** — dark (default), light, and colorful, persisted in localStorage
- **Full observability stack** — traces, structured JSON logs, and log-trace correlation via OpenTelemetry

## Tech Stack

| Layer           | Technology                                               |
|-----------------|----------------------------------------------------------|
| Language        | Elixir 1.16+                                            |
| Web framework   | Phoenix 1.7 + LiveView                                  |
| Database        | PostgreSQL 15                                            |
| Web server      | Bandit                                                   |
| Styling         | Tailwind CSS 3.4                                         |
| Observability   | OpenTelemetry SDK + Datadog Agent                        |
| Containerization| Docker + Docker Compose                                  |

## Getting Started

### Prerequisites

- [Docker](https://docs.docker.com/get-docker/) and Docker Compose

### Setup

1. Clone the repository:

```bash
git clone https://github.com/enzomialich/focus-guild.git
cd focus-guild
```

2. Create a `.env` file from the example:

```bash
cp .env.example .env
```

3. Edit `.env` and add your Datadog API key (or leave the placeholder if you don't need Datadog):

```
DD_API_KEY=your_datadog_api_key_here
```

4. Start the application:

```bash
docker compose up
```

This starts three services:
- **app** — the Elixir/Phoenix application on [http://localhost:4000](http://localhost:4000)
- **db** — PostgreSQL database
- **datadog-agent** — OTLP trace collector and Docker log collector

The app container automatically runs migrations and installs assets on startup.

### Local Development (without Docker)

If you prefer running outside Docker, you need Elixir 1.16+, Erlang/OTP 26+, and PostgreSQL:

```bash
mix deps.get
mix ecto.setup
mix phx.server
```

Set environment variables for OTel export if needed:

```bash
export OTEL_SERVICE_NAME=focus_guild
export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318
```

## Observability & Instrumentation

This project includes comprehensive OpenTelemetry instrumentation designed as a learning reference.

**See the full instrumentation guide:** [docs/opentelemetry_instrumentation.md](docs/opentelemetry_instrumentation.md)

The guide covers:

- **Automatic traces** — Phoenix requests, Ecto SQL queries, and Bandit HTTP spans
- **Manual traces** — business logic spans with custom attributes (room creation, user joins, presence changes, periodic health checks)
- **Structured JSON logging** — custom Logger formatter that outputs every log as a JSON line with contextual metadata
- **Log-trace correlation** — `trace_id` and `span_id` automatically injected into every log via `opentelemetry_logger_metadata`
- **Datadog integration** — OTLP trace export and Docker container log collection
- **Pitfalls and lessons learned** — common mistakes when instrumenting Elixir apps with OpenTelemetry

### Architecture Overview

```
┌──────────────┐     OTLP/HTTP      ┌──────────────────┐     ┌──────────┐
│  Phoenix App │ ──── traces ──────► │  Datadog Agent   │ ──► │ Datadog  │
│  (Elixir)    │                     │  (OTLP receiver) │     │ APM      │
│              │ ──── logs (JSON) ──►│  (container logs)│ ──► │ Logs     │
└──────────────┘     stdout          └──────────────────┘     └──────────┘
```

## Project Structure

```
lib/
├── focus_guild/
│   ├── accounts.ex          # User authentication context
│   ├── accounts/user.ex     # User schema with bcrypt
│   ├── rooms.ex             # Room CRUD context (instrumented)
│   ├── rooms/room.ex        # Room schema
│   ├── timer_server.ex      # GenServer per-room Pomodoro timer
│   ├── room_monitor.ex      # Periodic health check (background traces)
│   ├── presence.ex          # Phoenix Presence
│   ├── log_json_formatter.ex # Custom JSON Logger formatter
│   └── application.ex       # OTel setup and supervision tree
├── focus_guild_web/
│   ├── live/
│   │   ├── room_live/       # Room index, show, and form LiveViews
│   │   ├── user_login_live.ex
│   │   └── user_registration_live.ex
│   ├── controllers/         # Session controller
│   ├── components/          # Layouts and UI components
│   └── user_auth.ex         # Authentication plugs
config/
├── config.exs               # Logger JSON format config
├── dev.exs                   # Dev database config
├── runtime.exs              # OTel exporter config
docs/
└── opentelemetry_instrumentation.md  # Full instrumentation guide
```

## License

This project is for educational and demonstration purposes.
