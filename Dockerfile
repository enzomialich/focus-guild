FROM elixir:1.16-alpine AS dev

RUN apk add --no-cache build-base git nodejs npm inotify-tools postgresql-client

WORKDIR /app

RUN mix local.hex --force && \
    mix local.rebar --force

EXPOSE 4000

ENV MIX_ENV=dev
CMD ["mix", "phx.server"]

# --- Production build ---
FROM elixir:1.16-alpine AS build

RUN apk add --no-cache build-base git nodejs npm

WORKDIR /app
ENV MIX_ENV=prod

RUN mix local.hex --force && \
    mix local.rebar --force

COPY mix.exs ./
RUN mix deps.get --only prod && \
    mix deps.compile

COPY config config
COPY lib lib
COPY priv priv
COPY assets assets

RUN mix assets.deploy && \
    mix compile && \
    mix phx.digest && \
    mix release

# --- Minimal runtime image ---
FROM alpine:3.19 AS runtime

RUN apk add --no-cache libstdc++ openssl ncurses-libs postgresql-client

WORKDIR /app
ENV MIX_ENV=prod

COPY --from=build /app/_build/prod/rel/focus_guild ./

EXPOSE 4000
ENV PHX_SERVER=true

CMD ["bin/focus_guild", "start"]
