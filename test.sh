#!/bin/sh
set -e
git --version
command -v tinyproxy
command -v socat
rex version
test "$(id -u)" = 1000
test "$PWD" = /home/dev
zsh -ic 'test "$HISTSIZE" = 10000'
touch ~/.write-test
if [ "${1:-}" = base ]; then
	exit
fi
case ${1:-} in
uv)
	uv --version
	uvx --version
	exit
	;;
go)
	go version
	exit
	;;
rust)
	cc --version
	rustc --version
	cargo clippy --version
	cargo fmt --version
	exit
	;;
esac
code --version
tmux -V
gh --version
mise --version
uv --version
bun --version
bunx --version
go version
rustc --version
cargo clippy --version
cargo fmt --version
claude --version
ansible --version >/tmp/ansible.out 2>&1 || { cat /tmp/ansible.out; exit 1; }
podman --version
if [ "${1:-}" != slim ]; then
	codex --version
	opencode --version
	gcloud --version
	aws --version
	terraform version
fi
rg --version
jq --version
command -v vscode-tunnel
zsh -ic 'mise --version'
