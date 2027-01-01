FROM ghcr.io/astral-sh/uv:0.14.0 AS uv-image
FROM oven/bun:1.4.5-debian AS bun-image
FROM golang:1.27.4-trixie AS go-image
FROM rust:1.101.0-slim-trixie AS rust-image

FROM debian:trixie-slim AS base

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        less \
        locales \
        procps \
        socat \
        tinyproxy-bin \
        zsh \
    && sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen \
    && locale-gen \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://pkgs.superlogical.com/rex/keys/rex-archive-keyring.gpg \
        -o /usr/share/keyrings/rex-archive-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/rex-archive-keyring.gpg] https://pkgs.superlogical.com/rex/apt stable main" \
        > /etc/apt/sources.list.d/rex.list \
    && printf '%s\n' \
        'Package: rex' \
        'Pin: origin pkgs.superlogical.com' \
        'Pin-Priority: 1001' \
        > /etc/apt/preferences.d/rex \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        openssh-server \
        rex \
    && rm -rf /var/lib/apt/lists/* /etc/ssh/ssh_host_*

COPY rex/ /usr/local/bin/

RUN useradd --create-home --uid 1000 --shell /usr/bin/zsh dev \
    && useradd --create-home --uid 1001 --shell /usr/local/bin/rex-shell rexdev \
    && printf '%s\n' \
        '[[ -o interactive && ! -e ~/.zshrc ]] && : >> ~/.zshrc 2>/dev/null' \
        > /etc/zsh/zshenv \
    && printf '%s\n' \
        'HISTFILE=~/.zsh_history' \
        'HISTSIZE=10000' \
        'SAVEHIST=10000' \
        'setopt SHARE_HISTORY' \
        > /etc/zsh/zshrc

ENV HOME=/home/dev \
    RUSTUP_HOME=/usr/local/rustup \
    PATH=/home/dev/go/bin:/usr/local/go/bin:/home/dev/.cargo/bin:/home/dev/.local/bin:/home/dev/.local/share/mise/shims:/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/bun-node-fallback-bin

USER dev
WORKDIR /home/dev

CMD ["sleep", "infinity"]

FROM base AS uv

COPY --from=uv-image /uv /uvx /usr/local/bin/

FROM base AS go

COPY --from=go-image /usr/local/go /usr/local/go

FROM base AS rust

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential \
    && rm -rf /var/lib/apt/lists/*

COPY --from=rust-image /usr/local/cargo /usr/local/cargo
COPY --from=rust-image --chown=1000:1000 /usr/local/rustup /usr/local/rustup

USER dev

RUN rustup component add clippy rustfmt

FROM base AS slim

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        fd-find \
        gnupg \
        htop \
        jq \
        libstdc++6 \
        nano \
        openssh-client \
        podman \
        ripgrep \
        tmux \
        unzip \
        vim \
        wget \
    && ln -s "$(command -v fdfind)" /usr/local/bin/fd \
    && rm -rf /var/lib/apt/lists/*

RUN install -d -m 0755 /etc/apt/keyrings \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        -o /etc/apt/keyrings/github-cli.gpg \
    && curl -fsSL https://mise.jdx.dev/gpg-key.pub -o /etc/apt/keyrings/mise.asc \
    && echo "deb [signed-by=/etc/apt/keyrings/github-cli.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && echo "deb [signed-by=/etc/apt/keyrings/mise.asc] https://mise.jdx.dev/deb stable main" \
        > /etc/apt/sources.list.d/mise.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        gh \
        mise \
    && rm -rf /var/lib/apt/lists/*

COPY --from=uv-image /uv /uvx /usr/local/bin/
COPY --from=bun-image /usr/local/bin/bun /usr/local/bin/bun
COPY --from=go-image /usr/local/go /usr/local/go

RUN ln -s bun /usr/local/bin/bunx \
    && mkdir /usr/local/bun-node-fallback-bin \
    && ln -s /usr/local/bin/bun /usr/local/bun-node-fallback-bin/node \
    && HOME=/root BUN_INSTALL=/usr/local bun install -g --minimum-release-age=1209600 @anthropic-ai/claude-code@latest

RUN HOME=/root \
    UV_TOOL_DIR=/usr/local/share/uv/tools \
    UV_TOOL_BIN_DIR=/usr/local/bin \
    UV_PYTHON_INSTALL_DIR=/usr/local/share/uv/python \
    uv tool install --python 3.13 --with-executables-from ansible-core ansible

RUN case "$(uname -m)" in \
        x86_64) code_arch=x64 ;; \
        aarch64) code_arch=arm64 ;; \
    esac \
    && curl -fsSL "https://update.code.visualstudio.com/latest/cli-linux-${code_arch}/stable" \
        | tar -xz -C /usr/local/bin

RUN HOME=/root RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo \
    sh -c 'curl --proto "=https" --tlsv1.2 -sSf https://sh.rustup.rs \
        | sh -s -- -y --no-modify-path --profile minimal \
            --component clippy,rustfmt --default-toolchain stable' \
    && chown -R 1000:1000 /usr/local/rustup

COPY vscode-tunnel /usr/local/bin/vscode-tunnel

RUN echo 'eval "$(mise activate zsh)"' >> /etc/zsh/zshrc

ENV DISABLE_AUTOUPDATER=1

USER dev

FROM slim

USER root

RUN export HOME=/root \
    && curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg \
        | gpg --dearmor -o /etc/apt/keyrings/google-cloud.gpg \
    && curl -fsSL https://apt.releases.hashicorp.com/gpg \
        | gpg --dearmor -o /etc/apt/keyrings/hashicorp.gpg \
    && echo "deb [signed-by=/etc/apt/keyrings/google-cloud.gpg] https://packages.cloud.google.com/apt cloud-sdk main" \
        > /etc/apt/sources.list.d/google-cloud.list \
    && echo "deb [signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com trixie main" \
        > /etc/apt/sources.list.d/hashicorp.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        google-cloud-cli \
        terraform \
    && rm -rf /var/lib/apt/lists/*

RUN HOME=/root BUN_INSTALL=/usr/local bun install -g --minimum-release-age=1209600 \
        @openai/codex@latest \
        opencode-ai@latest

RUN export HOME=/root \
    && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o /tmp/aws.zip \
    && unzip -q /tmp/aws.zip -d /tmp \
    && /tmp/aws/install \
    && rm -rf /tmp/aws /tmp/aws.zip

USER dev
