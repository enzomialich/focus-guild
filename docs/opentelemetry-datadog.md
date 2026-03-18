# Instrumentação Elixir com OpenTelemetry + Datadog Agent

## Contexto

A Datadog **não possui SDK próprio para Elixir**. A instrumentação é feita via
[OpenTelemetry SDK para BEAM](https://opentelemetry.io/docs/languages/erlang/)
com exportação OTLP para o Datadog Agent, que atua como collector.

### E o SSI (Single Step Instrumentation)?

O SSI da Datadog **não suporta Elixir**. Atualmente cobre apenas:
Java, Python, Node.js, .NET e PHP (em hosts Linux, containers e Kubernetes).

Para Elixir/BEAM, a instrumentação é feita adicionando as bibliotecas OTel ao
projeto e configurando o exporter OTLP apontando para o Datadog Agent.
A boa notícia é que as bibliotecas da comunidade (`opentelemetry_phoenix`,
`opentelemetry_ecto`, `opentelemetry_bandit`) fornecem **auto-instrumentação
via Telemetry hooks** — não é preciso instrumentar cada função manualmente.

---

## Arquitetura

```
┌─────────────────────┐       OTLP/gRPC ou HTTP        ┌──────────────┐
│   Elixir App        │ ──────────────────────────────► │ Datadog Agent│
│                     │        localhost:4317/4318       │  (collector) │
│  OTel SDK           │                                 │              │
│  + Phoenix hooks    │                                 │  otlp_config │
│  + Ecto hooks       │                                 │  receiver    │
│  + Bandit hooks     │                                 └──────┬───────┘
└─────────────────────┘                                        │
                                                               │ Datadog API
                                                               ▼
                                                        ┌──────────────┐
                                                        │  Datadog     │
                                                        │  Platform    │
                                                        │  (APM/Traces)│
                                                        └──────────────┘
```

---

## 1. Dependências Elixir

Adicione ao `mix.exs`:

```elixir
defp deps do
  [
    # --- OpenTelemetry Core ---
    {:opentelemetry, "~> 1.7"},
    {:opentelemetry_api, "~> 1.5"},
    {:opentelemetry_exporter, "~> 1.10"},

    # --- Auto-instrumentação ---
    {:opentelemetry_phoenix, "~> 2.0"},
    {:opentelemetry_ecto, "~> 1.2"},
    {:opentelemetry_bandit, "~> 0.3"},

    # ... demais deps do projeto
  ]
end
```

Execute:

```bash
mix deps.get
```

---

## 2. Configuração do OTel no Elixir

### `config/runtime.exs`

```elixir
# O endpoint do Datadog Agent OTLP receiver.
# Em Docker Compose, use o nome do service (ex: "datadog-agent").
# Em bare metal, use "localhost".
otel_endpoint =
  System.get_env("OTEL_EXPORTER_OTLP_ENDPOINT", "http://localhost:4318")

config :opentelemetry,
  resource: [
    service: %{
      name: System.get_env("OTEL_SERVICE_NAME", "focus_guild"),
      version: "0.1.0"
    },
    # Atributos extras que aparecem no Datadog como resource tags
    deployment: %{environment: config_env() |> to_string()}
  ],
  span_processor: :batch,
  traces_exporter: :otlp

config :opentelemetry_exporter,
  otlp_protocol: :http_protobuf,
  otlp_endpoint: otel_endpoint
```

> **Nota sobre protocolos:**
> - `:http_protobuf` → porta `4318` (HTTP)
> - `:grpc` → porta `4317` (gRPC)
>
> HTTP é mais simples e funciona sem dependências extras de gRPC.
> Ambos são suportados pelo Datadog Agent.

### `lib/focus_guild/application.ex`

Registre os hooks de auto-instrumentação **antes** do Endpoint:

```elixir
defmodule FocusGuild.Application do
  use Application

  @impl true
  def start(_type, _args) do
    # Registra hooks de telemetria ANTES de iniciar a supervision tree
    setup_opentelemetry()

    children = [
      FocusGuildWeb.Telemetry,
      FocusGuild.Repo,
      {Phoenix.PubSub, name: FocusGuild.PubSub},
      FocusGuild.Presence,
      {Registry, keys: :unique, name: FocusGuild.TimerRegistry},
      {DynamicSupervisor, name: FocusGuild.TimerSupervisor, strategy: :one_for_one},
      FocusGuildWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: FocusGuild.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp setup_opentelemetry do
    OpentelemetryBandit.setup()
    OpentelemetryPhoenix.setup(adapter: :bandit)
    OpentelemetryEcto.setup([:focus_guild, :repo])
  end
end
```

O que cada hook faz:

| Biblioteca               | O que captura automaticamente                           |
|--------------------------|--------------------------------------------------------|
| `OpentelemetryBandit`    | Spans do servidor HTTP (request lifecycle)              |
| `OpentelemetryPhoenix`   | Spans do router, controller/LiveView dispatch           |
| `OpentelemetryEcto`      | Spans de cada query SQL (com query string e tempo)      |

---

## 3. Instrumentação Manual (Custom Spans)

Para trechos de código que não são cobertos pela auto-instrumentação:

```elixir
require OpenTelemetry.Tracer, as: Tracer

def start_timer(room_id) do
  Tracer.with_span "timer.start", attributes: %{room_id: room_id} do
    # lógica do timer...
    :ok
  end
end
```

Para propagar contexto entre processos (GenServer, Task):

```elixir
# No processo pai — captura o contexto
ctx = OpenTelemetry.Ctx.get_current()

# No processo filho — restaura o contexto
Task.async(fn ->
  OpenTelemetry.Ctx.attach(ctx)

  Tracer.with_span "async_work" do
    do_work()
  end
end)
```

---

## 4. Configuração do Datadog Agent

### Opção A: `datadog.yaml` (config file)

```yaml
api_key: <SUA_DD_API_KEY>

otlp_config:
  receiver:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
      http:
        endpoint: 0.0.0.0:4318

apm_config:
  enabled: true
```

### Opção B: Environment Variables (Docker)

```bash
DD_API_KEY=<sua_chave>
DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_GRPC_ENDPOINT=0.0.0.0:4317
DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_HTTP_ENDPOINT=0.0.0.0:4318
DD_APM_ENABLED=true
DD_SITE=datadoghq.com        # ou datadoghq.eu para EU
```

---

## 5. Docker Compose Completo

Exemplo integrando o Focus Guild com o Datadog Agent:

```yaml
services:
  db:
    image: postgres:15-alpine
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: password
      POSTGRES_DB: focus_guild_dev
    ports:
      - "5432:5432"
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 5s
      retries: 5

  datadog-agent:
    image: gcr.io/datadoghq/agent:7
    environment:
      DD_API_KEY: ${DD_API_KEY}
      DD_SITE: datadoghq.com
      DD_APM_ENABLED: "true"
      DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_GRPC_ENDPOINT: "0.0.0.0:4317"
      DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_HTTP_ENDPOINT: "0.0.0.0:4318"
      DD_APM_NON_LOCAL_TRAFFIC: "true"
      DD_DOGSTATSD_NON_LOCAL_TRAFFIC: "true"
    ports:
      - "4317:4317"   # OTLP gRPC
      - "4318:4318"   # OTLP HTTP
      - "8126:8126"   # Datadog APM (não usado, mas útil para debug)
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - /proc/:/host/proc/:ro
      - /sys/fs/cgroup:/host/sys/fs/cgroup:ro

  app:
    build:
      context: .
      target: dev
    command: >
      sh -c "mix deps.get &&
             mix ecto.create &&
             mix ecto.migrate &&
             mix assets.setup &&
             mix phx.server"
    volumes:
      - .:/app
      - deps:/app/deps
      - build:/app/_build
    ports:
      - "4000:4000"
    depends_on:
      db:
        condition: service_healthy
      datadog-agent:
        condition: service_started
    environment:
      DB_HOST: db
      MIX_ENV: dev
      OTEL_SERVICE_NAME: focus_guild
      OTEL_EXPORTER_OTLP_ENDPOINT: "http://datadog-agent:4318"

volumes:
  pgdata:
  deps:
  build:
```

> **Ponto chave:** o app envia OTLP para `http://datadog-agent:4318`
> (nome do service no Docker network). O Agent recebe e encaminha para
> a plataforma Datadog.

---

## 6. Verificação no Datadog

### 6.1 Confirmar que o Agent está recebendo

```bash
docker compose exec datadog-agent agent status
```

Procure a seção `OTLP` — deve mostrar traces recebidos:

```
========
OTLP
========
  Status: OK
  Traces received: 42
```

### 6.2 Encontrar traces no Datadog

1. Acesse [app.datadoghq.com](https://app.datadoghq.com)
2. Navegue para **APM → Traces**
3. Filtre por `service:focus_guild`
4. Você verá spans como:
   - `HTTP GET /` — Bandit + Phoenix
   - `FocusGuild.Repo.query` — Ecto SQL queries
   - `timer.start` — Custom spans (se instrumentados)

### 6.3 Service Map

Em **APM → Service Map**, o Focus Guild aparecerá com conexões
para o PostgreSQL (detectado automaticamente via spans do Ecto).

---

## 7. Atributos e Tags Úteis

O Datadog mapeia automaticamente atributos OTel para suas tags internas:

| Atributo OTel                 | Tag Datadog          | Definido por          |
|-------------------------------|---------------------|-----------------------|
| `service.name`                | `service`           | `OTEL_SERVICE_NAME`   |
| `deployment.environment`      | `env`               | resource config       |
| `service.version`             | `version`           | resource config       |
| `http.method`                 | `http.method`       | Phoenix/Bandit hook   |
| `http.route`                  | `http.route`        | Phoenix hook          |
| `http.status_code`            | `http.status_code`  | Phoenix/Bandit hook   |
| `db.system`                   | `db.type`           | Ecto hook             |
| `db.statement`                | `db.statement`      | Ecto hook             |

---

## 8. Troubleshooting

**Traces não aparecem no Datadog:**
1. Verifique se `DD_API_KEY` está correta
2. Confirme que o Agent está rodando: `docker compose logs datadog-agent`
3. Verifique conectividade do app ao Agent: `docker compose exec app sh -c "wget -qO- http://datadog-agent:4318/v1/traces"` (deve retornar 405, não connection refused)
4. Confira que `setup_opentelemetry()` é chamado antes do Endpoint

**Spans do Ecto não aparecem:**
- O nome do repo no setup deve bater com o Telemetry prefix.
  Para `FocusGuild.Repo`, use `[:focus_guild, :repo]`.

**Spans de LiveView/WebSocket não aparecem:**
- `opentelemetry_phoenix` instrumenta o request HTTP inicial.
  Eventos LiveView via WebSocket não geram spans HTTP automaticamente.
  Para rastreá-los, use instrumentação manual nos `handle_event` callbacks.
