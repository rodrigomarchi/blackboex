# syntax=docker/dockerfile:1
#
# Blackboex image. `docker compose up -d` builds and runs it with PostgreSQL.

# ---- Build Stage ----
ARG ELIXIR_VERSION=1.20.5
ARG OTP_VERSION=29.2.1
ARG DEBIAN_VERSION=bookworm-20261218
ARG NODE_VERSION=26.15.1

ARG BUILDER_IMAGE="hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION}"
ARG RUNNER_IMAGE="debian:${DEBIAN_VERSION}-slim"

# ---- JavaScript packages bundled into the assets ----
FROM node:${NODE_VERSION}-bookworm-slim AS assets
WORKDIR /assets
COPY apps/blackboex_web/assets/package.json apps/blackboex_web/assets/package-lock.json ./
RUN npm ci --no-audit --no-fund

FROM ${BUILDER_IMAGE} AS builder

RUN apt-get update -y && \
    apt-get install -y build-essential git && \
    apt-get clean && rm -f /var/lib/apt/lists/*_*

ENV MIX_ENV=prod

WORKDIR /app

# Install hex + rebar (baked into image layer)
RUN mix local.hex --force && mix local.rebar --force

# Copy dependency manifests first for cache efficiency
COPY mix.exs mix.lock ./
COPY config/config.exs config/prod.exs config/runtime.exs config/
COPY apps/blackboex/mix.exs apps/blackboex/
COPY apps/blackboex_web/mix.exs apps/blackboex_web/

# Fetch and compile dependencies (hex download cache persists across rebuilds)
RUN --mount=type=cache,target=/root/.hex \
    mix deps.get && mix deps.compile

# Copy all application source
COPY apps apps
COPY rel rel
COPY --from=assets /assets/node_modules apps/blackboex_web/assets/node_modules

# Build assets, compile, and create release
RUN mix assets.deploy && \
    mix compile && \
    mix release

# ---- Runtime Stage ----
FROM ${RUNNER_IMAGE}

RUN apt-get update -y && \
    apt-get install -y libstdc++6 libsctp1 openssl libncurses5 locales ca-certificates && \
    apt-get clean && rm -f /var/lib/apt/lists/*_* && \
    sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

WORKDIR /app

RUN useradd --create-home app && install -d -o app -g app /data
USER app

COPY --from=builder --chown=app:app /app/_build/prod/rel/blackboex ./

ENV PHX_SERVER=true
# Holds the generated secrets. Losing it makes the stored API keys unreadable.
ENV BLACKBOEX_DATA_DIR=/data
VOLUME /data

EXPOSE 4000

CMD ["bin/server"]
