# OpenTelemetry Instrumentation — Focus Guild

Guia completo de como instrumentar uma aplicação Elixir/Phoenix com OpenTelemetry,
logs estruturados em JSON e correlação automática entre logs e traces.

---

## Índice

1. [Visão Geral](#visão-geral)
2. [Dependências](#dependências)
3. [Passo 1 — Traces automáticos (Phoenix, Ecto, Bandit)](#passo-1--traces-automáticos)
4. [Passo 2 — Traces manuais com atributos de negócio](#passo-2--traces-manuais-com-atributos-de-negócio)
5. [Passo 3 — Logs estruturados em JSON](#passo-3--logs-estruturados-em-json)
6. [Passo 4 — Correlação automática Logs ↔ Traces](#passo-4--correlação-automática-logs--traces)
7. [Passo 5 — Coleta de logs no Datadog Agent](#passo-5--coleta-de-logs-no-datadog-agent)
8. [Referência: todos os spans manuais](#referência-todos-os-spans-manuais)
9. [Referência: todos os logs estruturados](#referência-todos-os-logs-estruturados)
10. [Armadilhas e lições aprendidas](#armadilhas-e-lições-aprendidas)
11. [Links úteis](#links-úteis)

---

## Visão Geral

A instrumentação do Focus Guild cobre três sinais de observabilidade:

| Sinal  | Status       | Mecanismo                                                        |
|--------|--------------|------------------------------------------------------------------|
| Traces | Implementado | Spans automáticos (Phoenix, Ecto, Bandit) + spans manuais       |
| Logs   | Implementado | Logger JSON estruturado com `trace_id`/`span_id` em cada linha  |
| Metrics| Parcial      | `telemetry_metrics` + Phoenix LiveDashboard (métricas de VM)     |

### Fluxo de dados

```
┌──────────────┐     OTLP/HTTP      ┌──────────────────┐     ┌──────────┐
│  Phoenix App │ ──── traces ──────► │  Datadog Agent   │ ──► │ Datadog  │
│  (Elixir)    │                     │  (OTLP receiver) │     │ APM      │
│              │ ──── logs (JSON) ──►│  (container logs)│ ──► │ Logs     │
└──────────────┘     stdout          └──────────────────┘     └──────────┘
```

Os traces são enviados via protocolo OTLP (HTTP protobuf) diretamente ao Datadog Agent.
Os logs são emitidos como JSON em stdout, coletados pelo Agent via Docker container logs.
A correlação é feita pelo campo `trace_id` presente em ambos.

### Versões dos pacotes

| Pacote                              | Versão | Papel                                     |
|-------------------------------------|--------|--------------------------------------------|
| `opentelemetry`                     | 1.7.0  | SDK — gerencia spans, batch processor      |
| `opentelemetry_api`                 | 1.5.0  | API — `Tracer.with_span`, `set_attributes` |
| `opentelemetry_exporter`            | 1.10.0 | Exporta traces via OTLP                    |
| `opentelemetry_phoenix`             | 2.0.1  | Spans automáticos para requests HTTP       |
| `opentelemetry_ecto`                | 1.2.0  | Spans automáticos para queries SQL         |
| `opentelemetry_bandit`              | 0.3.0  | Spans automáticos no web server            |
| `opentelemetry_logger_metadata`     | 0.2.0  | Injeta trace_id/span_id no Logger          |
| `opentelemetry_process_propagator`  | 0.3.0  | Propaga contexto entre processos BEAM      |

---

## Dependências

### mix.exs

```elixir
defp deps do
  [
    # ... deps da aplicação ...

    # --- OpenTelemetry Core ---
    {:opentelemetry, "~> 1.7"},
    {:opentelemetry_api, "~> 1.5"},
    {:opentelemetry_exporter, "~> 1.10"},

    # --- Instrumentação automática ---
    {:opentelemetry_phoenix, "~> 2.0"},
    {:opentelemetry_ecto, "~> 1.2"},
    {:opentelemetry_bandit, "~> 0.3"},

    # --- Correlação logs ↔ traces ---
    {:opentelemetry_logger_metadata, "~> 0.2.0"},
  ]
end
```

**Por que cada uma?**

- `opentelemetry` + `opentelemetry_api`: o SDK e a API são separados. A API é usada no código
  da aplicação (`Tracer.with_span`), enquanto o SDK roda em background gerenciando o batch
  processor e o exporter. Isso permite trocar o SDK sem alterar o código instrumentado.
- `opentelemetry_exporter`: implementa o protocolo OTLP para enviar spans ao collector.
- `opentelemetry_phoenix`: cria spans automaticamente para cada request que passa pelo Router.
  Usa `:telemetry` events emitidos pelo Phoenix internamente.
- `opentelemetry_ecto`: cria spans para cada query SQL. Se apoia nos telemetry events do Ecto.
- `opentelemetry_bandit`: cria spans no nível do web server (accept → response).
  O span do Bandit é o span "raiz" de cada request HTTP.
- `opentelemetry_logger_metadata`: o ingrediente-chave da correlação. Registra um callback que,
  sempre que um span está ativo, injeta `trace_id` e `span_id` na metadata do Elixir Logger.

---

## Passo 1 — Traces automáticos

### Configuração do exporter (`config/runtime.exs`)

```elixir
config :opentelemetry,
  resource: %{
    service: %{
      name: System.get_env("OTEL_SERVICE_NAME", "focus_guild"),
      version: "0.1.0"
    }
  },
  span_processor: :batch,
  traces_exporter: :otlp

config :opentelemetry_exporter,
  otlp_protocol: :http_protobuf,
  otlp_endpoint: System.get_env("OTEL_EXPORTER_OTLP_ENDPOINT", "http://localhost:4318")
```

| Variável de ambiente               | Default                 | Descrição                          |
|-------------------------------------|-------------------------|------------------------------------|
| `OTEL_SERVICE_NAME`                | `focus_guild`           | Nome do serviço nos traces         |
| `OTEL_EXPORTER_OTLP_ENDPOINT`     | `http://localhost:4318` | Endpoint OTLP do collector         |

### Inicialização (`lib/focus_guild/application.ex`)

```elixir
def start(_type, _args) do
  # 1) Correlação logs ↔ traces (ANTES de tudo)
  OpentelemetryLoggerMetadata.setup()

  # 2) Instrumentações automáticas
  OpentelemetryBandit.setup()
  OpentelemetryPhoenix.setup(adapter: :bandit)
  OpentelemetryEcto.setup([:focus_guild, :repo])

  # 3) Supervision tree
  children = [...]
  Supervisor.start_link(children, opts)
end
```

**A ordem de chamada importa:**

1. `OpentelemetryLoggerMetadata.setup()` — **sempre primeiro**. Garante que qualquer log
   emitido durante a inicialização das instrumentações já tenha trace context.
2. `OpentelemetryBandit.setup()` — segundo, porque o span do Bandit é o span raiz (pai) de
   cada request HTTP. O Phoenix precisa "se pendurar" nele.
3. `OpentelemetryPhoenix.setup(adapter: :bandit)` — o parâmetro `adapter: :bandit` é crucial.
   Diz ao Phoenix para buscar o span pai no contexto do Bandit em vez de criar um novo.
4. `OpentelemetryEcto.setup([:focus_guild, :repo])` — o argumento é o telemetry prefix do Repo.
   Ecto emite events como `[:focus_guild, :repo, :query]`; esse prefix precisa coincidir.

### Entendendo os parâmetros de cada `.setup`

#### `OpentelemetryBandit.setup()` — sem parâmetros

Não precisa de nenhum argumento. O Bandit é o servidor HTTP da aplicação e só existe uma
instância dele rodando. A lib já sabe exatamente onde se inscrever.

---

#### `OpentelemetryPhoenix.setup(adapter: :bandit)`

O Phoenix suporta dois servidores HTTP diferentes: **Cowboy** (o tradicional, padrão histórico)
e **Bandit** (o mais novo, que este projeto usa — ver `mix.exs` linha 45).

O problema: cada servidor emite eventos de telemetria com **nomes diferentes internamente**.
O parâmetro `adapter: :bandit` diz à lib:

> "Escuta os eventos do Bandit, não do Cowboy."

Sem esse parâmetro, o padrão é `:cowboy`. Como o app usa Bandit, os eventos nunca
corresponderiam e nenhum span do Phoenix seria criado — sem erros visíveis, simplesmente
nada apareceria nos traces.

Em Elixir, `adapter: :bandit` é uma **keyword** — pares de chave e valor onde a chave começa
com `:`. É equivalente a um named argument em outras linguagens.

---

#### `OpentelemetryEcto.setup([:focus_guild, :repo])`

**O que é um Repo?** É o módulo responsável por toda comunicação com o banco de dados.
Cada operação (`Repo.insert`, `Repo.all`, `Repo.delete`) passa por ele, que por baixo
mantém um pool de conexões com o PostgreSQL.

O argumento `[:focus_guild, :repo]` é o **prefixo dos eventos de telemetria** que o seu Repo
emite. O Ecto gera eventos com o formato:

```
[:focus_guild, :repo, :query]  ← evento emitido a cada query SQL
```

Esse prefixo é derivado automaticamente do nome do módulo do Repo:

| Módulo do Repo          | Prefixo para o setup                  |
|-------------------------|---------------------------------------|
| `FocusGuild.Repo`       | `[:focus_guild, :repo]`               |
| `MinhaApp.Repo`         | `[:minha_app, :repo]`                 |
| `MinhaApp.RepoReadOnly` | `[:minha_app, :repo_read_only]`       |

A regra é: cada parte do nome do módulo vira um átomo em snake_case dentro da lista.

**Por que isso é necessário?** Permite instrumentar múltiplos Repos independentemente.
Se você tiver um banco principal e uma réplica de leitura, pode escolher quais instrumentar:

```elixir
# Instrumenta os dois Repos separadamente
OpentelemetryEcto.setup([:minha_app, :repo])
OpentelemetryEcto.setup([:minha_app, :repo_read_only])
```

### O que cada instrumentação automática gera

| Lib                     | Span name                  | Atributos automáticos                                         |
|-------------------------|----------------------------|---------------------------------------------------------------|
| `opentelemetry_bandit`  | `HTTP {method} {path}`     | `http.method`, `http.status_code`, `http.target`, `net.peer.ip` |
| `opentelemetry_phoenix` | `{Controller}.{action}`    | `phoenix.action`, `phoenix.plug`, `http.route`                |
| `opentelemetry_ecto`    | `focus_guild.repo.query`   | `db.system`, `db.statement`, `db.instance`                    |

### Hierarquia de spans em um request típico

```
bandit.request (raiz)
  └── phoenix.router_dispatch
        ├── rooms.list (manual)
        │     └── focus_guild.repo.query (Ecto automático - SELECT * FROM rooms)
        └── lobby.view (manual)
```

---

## Passo 2 — Traces manuais com atributos de negócio

Os spans automáticos cobrem a infraestrutura (HTTP, SQL), mas não capturam a lógica de
negócio. Spans manuais adicionam contexto como "qual usuário criou qual sala" ou
"quem está online em qual room".

### Como criar um span manual

```elixir
require OpenTelemetry.Tracer, as: Tracer

def create_room(attrs, opts \\ []) do
  # with_span cria um span que é filho do span ativo no processo.
  # Se estamos dentro de um request HTTP, o pai é o span do Phoenix.
  Tracer.with_span "rooms.create" do
    created_by = Keyword.get(opts, :created_by)

    result = %Room{} |> Room.changeset(attrs) |> Repo.insert()

    case result do
      {:ok, room} ->
        # set_attributes adiciona dados ao span ATUAL.
        # Estes atributos aparecem na UI do Datadog/Jaeger como tags do span.
        Tracer.set_attributes(%{
          "room.id" => room.id,
          "room.name" => room.name,
          "room.slug" => room.slug,
          "room.max_members" => room.max_members,
          "room.created_by.user_id" => created_by && created_by.id,
          "room.created_by.username" => created_by && created_by.username
        })

      {:error, _changeset} ->
        Tracer.set_attributes(%{"rooms.create.success" => false})
    end

    result
  end
end
```

### Regras para bons spans manuais

1. **Nomeie com `recurso.ação`**: `rooms.create`, `accounts.authenticate`, `room.join`
2. **Atributos iniciais via `attributes:`** para dados conhecidos no início (ex: slug)
3. **Atributos dinâmicos via `set_attributes/1`** para dados calculados (ex: room.id após insert)
4. **Tipos permitidos**: string, integer, float, boolean. Listas e maps precisam ser serializados.
5. **Para listas de usuários**, use `Enum.map_join(users, ", ", & &1.username)` para gerar uma
   string legível como atributo.

### Spans em background (GenServer)

O `RoomMonitor` roda a cada 30s sem request HTTP. Seus spans são **root spans** independentes:

```elixir
defp check_all_rooms do
  # Este with_span cria um root span (sem pai HTTP)
  Tracer.with_span "rooms.health_check" do
    rooms = FocusGuild.Rooms.list_rooms()
    # ...
    # Spans filhos são criados com with_span dentro deste bloco
    Enum.each(snapshots, fn snapshot ->
      Tracer.with_span "rooms.health_check.room", attributes: %{...} do
        :ok
      end
    end)
  end
end
```

---

## Passo 3 — Logs estruturados em JSON

### Por que JSON?

Sistemas como Datadog, Elasticsearch e Loki parsam JSON automaticamente. Cada campo do JSON
vira um atributo pesquisável e filtrável. O formato texto padrão do Elixir Logger
(`$time $metadata[$level] $message\n`) precisa de regex para extrair campos — frágil e lento.

### O problema com `{Jason, :encode}`

A documentação sugere usar `format: {Jason, :encode}` no Logger. **Isso não funciona.**
O Logger chama `Module.function(level, message, timestamp, metadata)` — quatro argumentos.
`Jason.encode/1` aceita um argumento. O resultado é `FORMATTER CRASH` em todos os logs.

### A solução: formatter customizado

Criamos `lib/focus_guild/log_json_formatter.ex`:

```elixir
defmodule FocusGuild.LogJsonFormatter do
  @spec format(Logger.level(), Logger.message(), Logger.Formatter.time(), keyword()) :: iodata()
  def format(level, message, {date, time}, metadata) do
    ts = format_timestamp(date, time)

    entry =
      %{
        timestamp: ts,
        level: Atom.to_string(level),
        message: IO.iodata_to_binary(message)
      }
      |> put_if(:trace_id, metadata[:trace_id])    # ← injetado pela lib OTel
      |> put_if(:span_id, metadata[:span_id])       # ← injetado pela lib OTel
      |> put_if(:request_id, metadata[:request_id])
      |> put_if(:module, format_module(metadata[:module]))
      |> put_if(:function, metadata[:function])
      |> put_if(:line, metadata[:line])
      |> merge_extra(metadata)  # ← campos custom (user_id, room_id, etc.)

    [Jason.encode_to_iodata!(entry), ?\n]
  rescue
    _ -> "#{inspect({level, message, metadata})}\n"
  end

  # merge_extra pega TODOS os campos de metadata que não são "internos"
  # e adiciona ao JSON. É isso que permite Logger.info("msg", user_id: 1)
  # virar {"message":"msg","user_id":1} no output.
  defp merge_extra(map, metadata) do
    metadata
    |> Keyword.drop(@known_keys)
    |> Enum.reduce(map, fn {k, v}, acc -> Map.put(acc, k, safe_value(v)) end)
  end

  # Garante que valores arbitrários não quebrem o JSON
  defp safe_value(v) when is_binary(v), do: v
  defp safe_value(v) when is_number(v), do: v
  defp safe_value(v) when is_boolean(v), do: v
  defp safe_value(v) when is_atom(v), do: Atom.to_string(v)
  defp safe_value(v), do: inspect(v)
end
```

**Pontos-chave do formatter:**

1. `rescue` previne crash do Logger se algo der errado na serialização.
2. `merge_extra` é o que permite adicionar campos arbitrários via `Logger.info("msg", user_id: 1)`.
3. `@known_keys` filtra metadados internos do Erlang/Elixir (`gl`, `pid`, `domain`, etc.)
   para não poluir o JSON.
4. `safe_value` converte tipos incompatíveis com JSON (átomos, tuples, structs) em strings.

### Configuração (`config/config.exs`)

```elixir
config :logger,
  level: :info,
  backends: [:console]

config :logger, :console,
  format: {FocusGuild.LogJsonFormatter, :format},
  metadata: :all   # ← CRUCIAL: permite que TODOS os campos cheguem ao formatter
```

**`metadata: :all` é essencial.** Se você listar campos específicos como
`metadata: [:trace_id, :span_id]`, o Logger filtra todos os outros ANTES de chamar o formatter.
Campos como `user_id`, `room_id`, `username` seriam descartados silenciosamente.

### Como adicionar logs com metadata contextual

```elixir
require Logger

# Exemplo: log de criação de sala com todos os detalhes
Logger.info("Room created successfully",
  module: __MODULE__,
  room_id: room.id,
  room_name: room.name,
  room_description: room.description,
  room_slug: room.slug,
  room_max_members: room.max_members,
  created_by_user_id: user.id,
  created_by_username: user.username,
  created_by_email: user.email
)
```

**Output JSON resultante:**

```json
{
  "timestamp": "2026-03-18T15:43:11",
  "level": "info",
  "message": "Room created successfully",
  "trace_id": "f238c5c964bd2c8e62fe69b9c0d22b24",
  "span_id": "16355a5bc72d743c",
  "module": "FocusGuild.Rooms",
  "room_id": 6,
  "room_name": "Deep Work Den",
  "room_description": "Focus together in silence",
  "room_slug": "deep-work-den",
  "room_max_members": 10,
  "created_by_user_id": 2,
  "created_by_username": "enzo",
  "created_by_email": "enzo@example.com"
}
```

### Detectando quem entrou e quem saiu de uma sala

O Phoenix.Presence emite um `presence_diff` com `%{joins: ..., leaves: ...}`.
Pattern-match no payload para extrair quem entrou e quem saiu:

```elixir
def handle_info(
      %Phoenix.Socket.Broadcast{
        event: "presence_diff",
        payload: %{joins: joins, leaves: leaves}
      },
      socket
    ) do
  # Extrai usernames de quem entrou
  joined_usernames =
    joins
    |> Enum.map(fn {_id, %{metas: [meta | _]}} -> meta.username end)
    |> Enum.join(", ")

  # Extrai usernames de quem saiu
  left_usernames =
    leaves
    |> Enum.map(fn {_id, %{metas: [meta | _]}} -> meta.username end)
    |> Enum.join(", ")

  # Lista atualizada de quem está na sala
  presences = list_presences(room.id)
  current_members = Enum.map_join(presences, ", ", & &1.username)

  # Logs separados por tipo de evento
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
end
```

**Output quando alguém entra:**

```json
{
  "message": "User entered room",
  "trace_id": "3c3ab6b3639d9c925238d0f9d59bb92e",
  "room_id": 6,
  "room_name": "Deep Work Den",
  "users_joined": "enzo",
  "current_members": "alice, enzo",
  "members_count": 2
}
```

**Output quando alguém sai:**

```json
{
  "message": "User left room",
  "trace_id": "a1b2c3d4e5f6789012345678abcdef00",
  "room_id": 6,
  "room_name": "Deep Work Den",
  "users_left": "alice",
  "current_members": "enzo",
  "members_count": 1
}
```

---

## Passo 4 — Correlação automática Logs ↔ Traces

### O mecanismo

```
         ┌──────────────────────────────────────────────────┐
         │                 Processo BEAM                     │
         │                                                   │
         │  Tracer.with_span "room.join" do                 │
         │    ┌─────────────────────────────────────────┐   │
         │    │ opentelemetry_logger_metadata detecta    │   │
         │    │ span ativo e chama:                      │   │
         │    │   Logger.metadata(                       │   │
         │    │     trace_id: "f238c5...",               │   │
         │    │     span_id:  "1635..."                  │   │
         │    │   )                                      │   │
         │    └─────────────────────────────────────────┘   │
         │                                                   │
         │    Logger.info("User joined room", user_id: 2)   │
         │    ─► metadata do Logger já contém trace_id       │
         │    ─► LogJsonFormatter serializa tudo como JSON    │
         │    ─► stdout: {"message":"User joined room",      │
         │              "trace_id":"f238c5...","user_id":2}  │
         │  end                                              │
         └──────────────────────────────────────────────────┘
```

O que acontece passo a passo:

1. `OpentelemetryLoggerMetadata.setup()` registra um handler no telemetry do OTel SDK.
2. Quando `Tracer.with_span` inicia um span, o SDK emite um telemetry event.
3. O handler reage e chama `Logger.metadata(trace_id: ..., span_id: ...)` no processo atual.
4. Qualquer `Logger.info/2` subsequente no mesmo processo herda essa metadata.
5. O `LogJsonFormatter` serializa a metadata como campos JSON.
6. O Datadog Agent lê o JSON do stdout, parsea os campos, e encontra `trace_id`.
7. Na UI do Datadog, ao abrir um trace, os logs com o mesmo `trace_id` aparecem associados.

### O que acontece em processos sem span ativo

Se um `Logger.info` é chamado fora de qualquer `with_span`, não existe `trace_id` na metadata.
O log é emitido normalmente, apenas sem os campos de correlação. Ele aparece no Datadog Logs,
mas não está vinculado a nenhum trace.

### Setup necessário

Apenas **uma linha** em `application.ex`, antes de tudo:

```elixir
OpentelemetryLoggerMetadata.setup()
```

E `metadata: :all` na config do Logger. Sem `:all`, os campos `trace_id` e `span_id`
são filtrados antes de chegar ao formatter.

### Verificação

Nos logs da aplicação, procure por campos `trace_id` e `span_id`:

```json
{"message":"Health check completed","trace_id":"0c193188bdd9851c63ec0873b6379817","span_id":"3cdc11006ec3ef83"}
{"message":"Listed rooms","trace_id":"0c193188bdd9851c63ec0873b6379817","span_id":"ea3adaee1ebbaf56"}
```

Note que ambos os logs compartilham o mesmo `trace_id` — foram emitidos dentro do mesmo
trace (`rooms.health_check`), mas em spans diferentes (`span_id` é diferente).

---

## Passo 5 — Coleta de logs no Datadog Agent

### Configuração do Docker Compose

```yaml
datadog-agent:
  image: gcr.io/datadoghq/agent:7
  environment:
    DD_API_KEY: ${DD_API_KEY}
    DD_HOSTNAME: focus-guild-dev
    DD_SITE: datadoghq.com
    # Traces
    DD_APM_ENABLED: "true"
    DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_HTTP_ENDPOINT: "0.0.0.0:4318"
    DD_APM_NON_LOCAL_TRAFFIC: "true"
    # Logs
    DD_LOGS_ENABLED: "true"
    DD_LOGS_CONFIG_CONTAINER_COLLECT_ALL: "true"
  volumes:
    # O agent precisa acessar o Docker para ler logs dos containers
    - /var/run/docker.sock:/var/run/docker.sock:ro
    - /var/lib/docker/containers:/var/lib/docker/containers:ro
  ports:
    - "4318:4318"
```

| Variável                                | Função                                          |
|------------------------------------------|-------------------------------------------------|
| `DD_LOGS_ENABLED`                       | Ativa a coleta de logs no agent                 |
| `DD_LOGS_CONFIG_CONTAINER_COLLECT_ALL`  | Coleta logs de TODOS os containers Docker       |
| `DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_HTTP_ENDPOINT` | Porta do receptor OTLP para traces    |

### Labels de autodiscovery no container da aplicação

```yaml
app:
  labels:
    com.datadoghq.ad.logs: '[{"source":"elixir","service":"focus_guild"}]'
```

| Campo     | Função                                                                 |
|-----------|------------------------------------------------------------------------|
| `source`  | Define o pipeline de parsing no Datadog (pode criar custom pipelines)  |
| `service` | Vincula os logs ao mesmo serviço dos traces APM (`focus_guild`)        |

**A correlação no Datadog funciona porque:**

1. Os traces são enviados com `service.name: focus_guild` (via OTEL_SERVICE_NAME)
2. Os logs são tagueados com `service: focus_guild` (via label de autodiscovery)
3. Os logs contêm `trace_id` que coincide com os IDs dos traces
4. O Datadog faz o match automático desses três critérios

### Volumes necessários

```yaml
volumes:
  - /var/run/docker.sock:/var/run/docker.sock:ro   # Docker API para descobrir containers
  - /var/lib/docker/containers:/var/lib/docker/containers:ro  # Arquivos de log dos containers
```

O agent lê os logs diretamente dos arquivos de log do Docker no host. O modo `:ro`
(read-only) garante que o agent não pode modificar os dados.

---

## Referência: todos os spans manuais

### Autenticação e registro

| Span                     | Módulo                | Trigger                | Atributos                                                    |
|--------------------------|-----------------------|------------------------|--------------------------------------------------------------|
| `accounts.authenticate`  | `FocusGuild.Accounts` | Login de usuário       | `user.email`, `auth.success`, `user.id`                      |
| `accounts.register`      | `FocusGuild.Accounts` | Criação de conta       | `user.id`, `user.username`, `user.email`, `register.success` |

### Salas

| Span               | Módulo              | Trigger              | Atributos                                                                                    |
|---------------------|---------------------|----------------------|----------------------------------------------------------------------------------------------|
| `rooms.list`        | `FocusGuild.Rooms`  | Lobby / health check | `rooms.count`                                                                                |
| `rooms.get`         | `FocusGuild.Rooms`  | Busca por ID         | `room.id`                                                                                    |
| `rooms.get_by_slug` | `FocusGuild.Rooms`  | Busca por slug       | `room.slug`, `room.id`, `room.name`, `room.max_members`                                     |
| `rooms.create`      | `FocusGuild.Rooms`  | Criação de sala      | `room.id`, `room.name`, `room.slug`, `room.max_members`, `room.created_by.*`                |
| `rooms.delete`      | `FocusGuild.Rooms`  | Exclusão de sala     | `room.id`, `room.name`                                                                       |

### LiveView — presença e timer

| Span                      | Módulo                         | Trigger                    | Atributos                                                                                              |
|---------------------------|--------------------------------|----------------------------|---------------------------------------------------------------------------------------------------------|
| `lobby.view`              | `RoomLive.Index`               | Acesso ao lobby            | `lobby.rooms_count`, `lobby.total_members_online`, `user.id`                                           |
| `room.join`               | `RoomLive.Show`                | Entrada em sala            | `room.*`, `room.members`, `room.existing_members_before_join`, `room.timer.*`, `user.id`, `user.username` |
| `room.presence_changed`   | `RoomLive.Show`                | Entrada/saída de membro    | `room.id`, `room.name`, `room.members_count`, `room.members`, `room.users_joined`, `room.users_left`  |

### Health check (background)

| Span                      | Módulo                   | Trigger          | Atributos                                                                           |
|---------------------------|--------------------------|------------------|-------------------------------------------------------------------------------------|
| `rooms.health_check`      | `FocusGuild.RoomMonitor` | A cada 30s       | `health_check.rooms_total`, `health_check.rooms_active`, `health_check.members_total`, `health_check.timers_running` |
| `rooms.health_check.room` | `FocusGuild.RoomMonitor` | Um por sala      | `room.id`, `room.name`, `room.slug`, `room.max_members`, `room.members_count`, `room.members`, `room.timer.*`, `room.is_active` |

---

## Referência: todos os logs estruturados

### Autenticação

| Módulo                                | Nível   | Mensagem                     | Campos                                      |
|---------------------------------------|---------|------------------------------|---------------------------------------------|
| `FocusGuild.Accounts`                 | info    | Authentication attempt       | `email`                                     |
| `FocusGuild.Accounts`                 | info    | Authentication succeeded     | `user_id`, `username`                       |
| `FocusGuild.Accounts`                 | warning | Authentication failed        | `email`                                     |
| `FocusGuildWeb.UserSessionController` | info    | User logged in via session   | `user_id`, `username`, `email`              |
| `FocusGuildWeb.UserSessionController` | warning | Login attempt failed         | `email`                                     |
| `FocusGuildWeb.UserSessionController` | info    | User logged out              | `user_id`, `username`, `email`              |
| `FocusGuildWeb.UserAuth`              | info    | Session created              | `user_id`, `username`                       |
| `FocusGuildWeb.UserAuth`              | info    | Disconnecting live socket    | `live_socket_id`                            |

### Registro de usuários

| Módulo                                | Nível   | Mensagem                          | Campos                          |
|---------------------------------------|---------|-----------------------------------|---------------------------------|
| `FocusGuild.Accounts`                 | info    | User registration attempt         | `email`                         |
| `FocusGuild.Accounts`                 | info    | User registered successfully      | `user_id`, `username`, `email`  |
| `FocusGuild.Accounts`                 | warning | User registration failed          | `errors`                        |
| `FocusGuildWeb.UserRegistrationLive`  | info    | Registration form submitted       | `email`, `username`             |
| `FocusGuildWeb.UserRegistrationLive`  | warning | Registration form validation failed | `errors`                      |

### Salas — criação e exclusão

| Módulo                                | Nível   | Mensagem                          | Campos                                                                                                 |
|---------------------------------------|---------|-----------------------------------|---------------------------------------------------------------------------------------------------------|
| `FocusGuild.Rooms`                    | info    | Room creation attempt             | `name`, `created_by`                                                                                    |
| `FocusGuild.Rooms`                    | info    | Room created successfully         | `room_id`, `room_name`, `room_description`, `room_slug`, `room_max_members`, `created_by_user_id`, `created_by_username`, `created_by_email` |
| `FocusGuild.Rooms`                    | warning | Room creation failed              | `errors`                                                                                                |
| `FocusGuild.Rooms`                    | info    | Room deleted                      | `room_id`, `room_name`                                                                                  |
| `FocusGuildWeb.RoomLive.FormComponent`| info    | Room creation submitted           | `room_name`, `user_id`                                                                                  |
| `FocusGuildWeb.RoomLive.FormComponent`| warning | Room creation validation failed   | `errors`                                                                                                |
| `FocusGuildWeb.RoomLive.Index`        | info    | Room deletion requested           | `room_id`, `room_name`, `user_id`                                                                       |

### Salas — entrada e saída de membros

| Módulo                          | Nível | Mensagem          | Campos                                                                                                |
|---------------------------------|-------|--------------------|-------------------------------------------------------------------------------------------------------|
| `FocusGuildWeb.RoomLive.Show`   | info  | User joined room   | `user_id`, `username`, `room_id`, `room_name`, `room_slug`, `members_before_join`, `members_after_join`, `members_count`, `timer_status` |
| `FocusGuildWeb.RoomLive.Show`   | info  | User entered room  | `room_id`, `room_name`, `users_joined`, `current_members`, `members_count`                            |
| `FocusGuildWeb.RoomLive.Show`   | info  | User left room     | `room_id`, `room_name`, `users_left`, `current_members`, `members_count`                              |

### Timer Pomodoro

| Módulo                          | Nível | Mensagem                       | Campos                           |
|---------------------------------|-------|--------------------------------|----------------------------------|
| `FocusGuild.TimerServer`        | info  | Timer server started           | `room_id`                        |
| `FocusGuild.TimerServer`        | info  | Timer started                  | `room_id`, `seconds_remaining`   |
| `FocusGuild.TimerServer`        | info  | Timer restarted after completion | `room_id`, `duration`          |
| `FocusGuild.TimerServer`        | info  | Timer paused                   | `room_id`, `seconds_remaining`   |
| `FocusGuild.TimerServer`        | info  | Timer reset                    | `room_id`, `duration`            |
| `FocusGuild.TimerServer`        | info  | Timer completed                | `room_id`, `duration`            |
| `FocusGuildWeb.RoomLive.Show`   | info  | Timer action: start/pause/reset| `room_id`, `user`                |

### Lobby e health check

| Módulo                          | Nível | Mensagem               | Campos                                                           |
|---------------------------------|-------|------------------------|------------------------------------------------------------------|
| `FocusGuildWeb.RoomLive.Index`  | info  | Lobby viewed           | `rooms_count`, `total_online`, `user_id`                         |
| `FocusGuild.Rooms`              | info  | Listed rooms           | `count`                                                          |
| `FocusGuild.Rooms`              | info  | Room fetched by slug   | `room_id`, `slug`                                                |
| `FocusGuild.RoomMonitor`        | info  | Room monitor started   | `interval_ms`                                                    |
| `FocusGuild.RoomMonitor`        | info  | Health check completed | `rooms_total`, `rooms_active`, `members_total`, `timers_running` |

---

## Armadilhas e lições aprendidas

### 1. `{Jason, :encode}` não funciona como Logger formatter

O Logger espera `function(level, message, timestamp, metadata)` — 4 argumentos.
`Jason.encode/1` aceita 1. O Logger não dá um erro claro; emite `FORMATTER CRASH`
em cada log. Solução: criar um módulo formatter customizado.

### 2. `metadata: [:trace_id, :span_id]` filtra campos custom

Se você listar campos específicos na config de metadata do Logger console backend,
**todos os outros são descartados antes de chegar ao formatter**. Use `metadata: :all`
para garantir que campos como `user_id`, `room_id`, etc. sejam preservados.

### 3. Ordem de setup no application.ex importa

`OpentelemetryLoggerMetadata.setup()` deve ser chamado **antes** de
`OpentelemetryPhoenix.setup()` e dos outros. Se chamar depois, logs emitidos durante
a inicialização das instrumentações não terão trace context.

### 4. `OpentelemetryPhoenix.setup(adapter: :bandit)` é obrigatório

Sem o parâmetro `adapter: :bandit`, o Phoenix cria spans raiz independentes em vez de
se vincular ao span do Bandit. O resultado: traces duplicados e hierarquia quebrada.

### 5. `presence_diff` precisa de pattern match no payload

O handler padrão `handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket)`
ignora o payload. Para saber **quem** entrou ou saiu, é necessário fazer pattern match
em `payload: %{joins: joins, leaves: leaves}` e extrair os usernames.

### 6. Processos BEAM não propagam contexto OTel automaticamente

Cada processo BEAM tem sua própria metadata de Logger e seu próprio contexto OTel.
Spans criados em um GenServer periódico (como `RoomMonitor`) são root spans — não
têm relação com spans HTTP. Para propagar contexto em `Task.async`:

```elixir
ctx = OpenTelemetry.Ctx.get_current()
Task.async(fn ->
  OpenTelemetry.Ctx.attach(ctx)
  Logger.info("Dentro da task — trace_id será o mesmo do processo pai")
end)
```

### 7. Datadog precisa de `service` consistente entre traces e logs

O `OTEL_SERVICE_NAME` (para traces) e o `service` na label de autodiscovery (para logs)
devem ser o mesmo valor (`focus_guild`). Caso contrário, o Datadog não faz o match
automático entre logs e traces na UI.

### 8. Docker volumes para coleta de logs

O Datadog Agent precisa de acesso ao Docker socket e aos diretórios de logs dos containers:

```yaml
volumes:
  - /var/run/docker.sock:/var/run/docker.sock:ro
  - /var/lib/docker/containers:/var/lib/docker/containers:ro
```

Sem esses volumes, `DD_LOGS_ENABLED: "true"` não tem efeito.

---

## Links úteis

- [OpenTelemetry Erlang/Elixir SDK](https://github.com/open-telemetry/opentelemetry-erlang)
- [opentelemetry_phoenix](https://github.com/open-telemetry/opentelemetry-erlang-contrib/tree/main/instrumentation/opentelemetry_phoenix)
- [opentelemetry_ecto](https://github.com/open-telemetry/opentelemetry-erlang-contrib/tree/main/instrumentation/opentelemetry_ecto)
- [opentelemetry_bandit](https://github.com/open-telemetry/opentelemetry-erlang-contrib/tree/main/instrumentation/opentelemetry_bandit)
- [opentelemetry_logger_metadata](https://github.com/open-telemetry/opentelemetry-erlang-contrib/tree/main/utilities/opentelemetry_logger_metadata)
- [Elixir Logger — Custom Formatters](https://hexdocs.pm/logger/Logger.html#module-custom-formatting)
- [W3C Trace Context](https://www.w3.org/TR/trace-context/)
- [Datadog OTLP Ingest](https://docs.datadoghq.com/opentelemetry/)
- [Datadog Log Collection (Docker)](https://docs.datadoghq.com/containers/docker/log/)
- [Correlação Logs-Traces no Datadog](https://docs.datadoghq.com/tracing/other_telemetry/connect_logs_and_traces/)
