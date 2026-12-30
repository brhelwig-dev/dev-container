# dev-container

A Debian trixie development image for amd64 and arm64, with a VS Code tunnel server.

```
ghcr.io/brhelwig-dev/dev-container:latest
ghcr.io/brhelwig-dev/dev-container:slim
ghcr.io/brhelwig-dev/dev-container:base
ghcr.io/brhelwig-dev/dev-container:uv
ghcr.io/brhelwig-dev/dev-container:go
ghcr.io/brhelwig-dev/dev-container:rust
```

`slim` leaves out `codex`, `opencode`, `gcloud`, `terraform` and `aws`. `base` has only `curl`,
`git`, `zsh`, `socat`, `tinyproxy` and `rex`. `latest` is built on `slim`, and `slim` on `base`. `uv` and
`go` are `base` with that tool, and `rust` is `base` with Rust, `clippy`, `rustfmt` and
`build-essential`.

## What it includes

| Tool | Source |
|---|---|
| `git`, `tmux`, `zsh`, `vim`, `nano`, `htop`, `jq`, `rg`, `fd`, `build-essential`, `podman`, `ssh`, `socat`, `tinyproxy` | Debian packages |
| `gh` | [GitHub CLI apt repository](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) |
| `mise` | [mise apt repository](https://mise.jdx.dev/installing-mise.html#apt) |
| `gcloud` | [Google Cloud apt repository](https://cloud.google.com/sdk/docs/install#deb) |
| `terraform` | [HashiCorp apt repository](https://developer.hashicorp.com/terraform/install) |
| `aws` | [AWS CLI v2 installer](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) |
| `rex` | [Rex apt repository](https://www.superlogical.com/rex/docs/linux/installation) |
| `uv`, `uvx` | [`ghcr.io/astral-sh/uv`](https://github.com/astral-sh/uv) |
| `bun`, `bunx` | [`oven/bun`](https://hub.docker.com/r/oven/bun) |
| `claude`, `codex`, `opencode` | npm, through `bun install -g` |
| `ansible` | PyPI, through `uv tool install` |
| `go` | [`golang`](https://hub.docker.com/_/golang) |
| Rust stable with `clippy` and `rustfmt` | [rustup](https://rustup.rs), in `/usr/local/rustup` |
| `code` | [VS Code CLI](https://code.visualstudio.com/docs/remote/tunnels) |
| `vscode-tunnel` | Starts the tunnel server, see below |

Python comes from `uv python install` when a project needs it.

## devc

`devc` creates, opens and removes environments that use this image, with Podman, Docker
or Apple `container`. Install it:

```
curl -fsSL https://raw.githubusercontent.com/brhelwig-dev/dev-container/main/cli/install.sh | sh
```

Run `devc` in a project directory. It creates an environment named after the directory,
mounts the directory at `/workspaces/<dir>`, and opens zsh there.

Outside a git repository, `devc` opens the `default` environment instead, which mounts nothing.
`devc -n NAME` mounts a directory that is not in a repository.

| Command | Does |
|---|---|
| `devc` or `devc shell [CMD...]` | Opens zsh, or runs `CMD`, starting the environment first |
| `devc up [OPTIONS]` | Creates or starts the environment |
| `devc allow [HOST...]` | Lets the environment reach `HOST`; without one, lists allowed and blocked hosts |
| `devc tunnel [-d]` | Starts the VS Code tunnel; `-d` runs it in the background after the first login |
| `devc rex [off]` | Lets the Rex app on this computer connect to the environment, see below |
| `devc stop` | Stops the environment |
| `devc rm [--purge] [-y]` | Removes the container; `--purge` also deletes its home directory |
| `devc rebuild [OPTIONS] [--remount]` | Pulls the image and creates the container again; the home stays |
| `devc ls` | Lists environments |
| `devc config [KEY [VALUE]]` | Shows or sets `runtime`, `image` or `run_args` |
| `devc self-update` | Installs the latest `devc` |

`up` and `rebuild` take these options, and `rebuild` keeps the earlier ones you leave out:

| Option | Does |
|---|---|
| `--net locked\|open\|none` | Reaches only allowed hosts (the default), everything, or nothing |
| `--port PORT` | Opens `PORT` on this computer's localhost; the server inside must listen on `0.0.0.0` |
| `--with DIR` | Also mounts `DIR`, read-only, at `/workspaces/<dir>` |
| `--no-mount` | Skips the directory mount |

`-n NAME` selects another environment. Each environment has its own home directory in
`~/.local/share/devc/<name>/home`, mounted at `/home/dev`. Mounts are fixed when the
container is created; `devc rebuild --remount` mounts the current directory instead.

`devc config runtime podman` (or `docker`, or `container`) picks the runtime. Without it,
`devc` uses the first one it finds in that order. An environment keeps the runtime it was
created with. `run_args` adds arguments to the create command. Apple `container` gives a
container 1 GiB of memory by default, so set for example
`devc config run_args '--memory 8g --cpus 4'`.

With Docker on Linux, `devc` makes uid 1000 the owner of the home directory. Your project
directory is mounted as is, so the container can write to it only when your uid is 1000.

### Rex

`devc rex` runs a [Rex](https://www.superlogical.com/rex/docs/what-is-rex) server for the
environment. The first time, it prints an `Include` line for `~/.ssh/config`. Then choose
**Add Remote Host** in Rex for Mac and enter `ssh://devc-<name>`. Each tab is a shell in the
sandbox. `devc up` and `devc rebuild` keep Rex on until `devc rex off`.

The server runs in its own container, `devcrex-<name>`, which has no mounts and opens no
port. Sandbox code cannot reach it, so it cannot use `rex open`, port forwards or the app's
actions on your computer. The server sees only the terminal's output, and drops anything in
it that sets the clipboard, sends a notification or links to something other than a web page.

- It needs the locked network, and Podman or Docker.
- Sessions come back after `devc stop`, but not after `devc rebuild`.
- Files you drop on a tab, Rex's port forwards and commands you start with `rex new -- CMD`
  go to the server's container, not the sandbox. Use the project folder and `--port` instead.

### Limits

- The container has no `sudo` and no capabilities.
- `.git`, `.githooks`, `.vscode`, `.devcontainer`, `.claude`, `.mcp.json`, `.envrc`,
  `mise.toml` and `.mise.toml` are read-only inside, so commit from the host. `devc` warns
  when one of them appears after the environment was created.
- `devc` refuses to mount your home directory or anything above it.
- `devc tunnel` needs `--net open`.
- Apple `container` has only the read-only mounts, and needs `--net open`.
- With Docker, a locked environment can still reach services on the host that listen on
  all addresses.

An environment created by an older `devc` gets these limits after `devc rebuild`.

A project's `.devcontainer/Containerfile` is built on top of `base`, `uv`, `go` or `rust`,
whichever its first line names, or of the image set with `devc config image`. None of the four
has a VS Code tunnel. Start the file with:

```
ARG BASE=ghcr.io/brhelwig-dev/dev-container:base
FROM ${BASE}
```

## Run

The image runs as user `dev` (uid 1000) and idles until you open a shell or start the tunnel.
Mount a host directory at `/home/dev` to keep logins, shell history, mise installs and
`cargo install` binaries across image updates:

```
podman run -d --name dev --userns=keep-id:uid=1000,gid=1000 \
    -v ~/dev-home:/home/dev ghcr.io/brhelwig-dev/dev-container:latest
```

`--userns=keep-id:uid=1000,gid=1000` makes your host user the owner of the mount inside
the container. With Docker, give uid 1000 ownership of the directory instead.

Everything the image provides lives outside `/home/dev`, so an empty mounted home works.

## VS Code tunnel

```
podman exec -it dev vscode-tunnel
```

The first run prints a GitHub device code to enter in a browser. The login is stored in
`~/.vscode-cli`, so later runs start at once. Set `TUNNEL_NAME` to choose the tunnel name
(default: the container hostname, at most 20 characters). Then connect from VS Code with
**Remote Tunnels: Connect to Tunnel**, or open `https://vscode.dev/tunnel/<name>`.

To keep the tunnel running, start it detached: `podman exec -d dev vscode-tunnel`.

## Builds

The [workflow](.github/workflows/build.yml) builds the image on amd64 and arm64 runners,
runs [`test.sh`](test.sh) in the image, and with an empty home mounted. It pushes `latest`,
`slim`, `base`, `uv`, `go` and `rust` from `main` and once a day, which also refreshes Debian packages, `claude`, `codex`,
`opencode`, `ansible`, `aws`, `code` and Rust. `claude`, `codex` and `opencode` stay at least
14 days behind npm. The `uv`, `bun`, `golang` and `rust` images are pinned in the
`Dockerfile`, and [Dependabot](.github/dependabot.yml) opens a monthly pull request when
one has a new release.
