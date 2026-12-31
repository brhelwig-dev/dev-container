#!/bin/sh
set -eu

devc=$(cd "$(dirname "$0")" && pwd)/devc
runtime=${DEVC_RUNTIME:?}
work=$(mktemp -d)
mkdir "$work/bin" "$work/home"
printf '#!/bin/sh\nHOME="%s" exec "%s" "$@"\n' "$HOME" "$(command -v "$runtime")" >"$work/bin/$runtime"
chmod +x "$work/bin/$runtime"
export PATH="$work/bin:$PATH" HOME="$work/home"
unset XDG_CONFIG_HOME XDG_DATA_HOME

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

pass() {
	echo "ok: $*"
}

refute() {
	what=$1
	shift
	if "$@" >/dev/null 2>&1; then
		fail "$what"
	fi
	pass "$what"
}

inside() {
	"$devc" shell sh -c "$1" </dev/null
}

cleanup() {
	for dir in "$HOME/.local/share/devc"/*/; do
		[ -d "$dir" ] || continue
		"$devc" rm --purge -y -n "$(basename "$dir")" || true
	done
	"$runtime" network rm devcegress >/dev/null 2>&1 || true
}
trap cleanup EXIT

mkdir -p "$work/a/app" "$work/b/app" "$work/lib"
echo lib >"$work/lib/file"
cd "$work/a/app"
git init -q .
mkdir .vscode .devcontainer
echo a >which
chmod -R a+rwX "$work/a" "$work/b"

"$devc" up --with "$work/lib" --port 18080
"$devc" ls

[ "$(inside 'cat which')" = a ] || fail "project is mounted"
inside 'echo x >source.txt'
pass "project files are writable"
refute "a git hook cannot be planted" inside 'echo x >.git/hooks/pre-commit'
refute "git config cannot change" inside 'echo x >>.git/config'
refute ".git cannot be moved away" inside 'mv .git .git2'
refute ".vscode is read-only" inside 'echo x >.vscode/tasks.json'
refute ".devcontainer is read-only" inside 'echo x >.devcontainer/Containerfile'
refute "--with is read-only" inside 'echo x >../lib/file'
[ "$(inside 'cat ../lib/file')" = lib ] || fail "--with is mounted"
refute "sudo is gone" inside 'command -v sudo'
inside 'grep -q "^CapBnd:.0*$" /proc/self/status && grep -q "^NoNewPrivs:.1$" /proc/self/status' ||
	fail "capabilities are dropped"
pass "capabilities are dropped"

inside 'curl -fsS -m 30 -o /dev/null https://registry.npmjs.org/is-odd' || fail "an allowed host works"
pass "an allowed host works"
refute "another host is blocked" inside 'curl -fsS -m 10 https://rubygems.org'
refute "an address is blocked" inside 'curl -fsS -m 10 -k https://1.1.1.1'
refute "the proxy cannot be skipped" inside 'curl -fsS -m 10 --noproxy "*" -k https://1.1.1.1'
refute "a lookalike host is blocked" inside 'curl -fsS -m 10 https://registry.npmjs.org.example.com'
"$devc" allow | grep -q '^blocked: rubygems.org$' || fail "blocked hosts are listed"
pass "blocked hosts are listed"
refute "allow rejects *" "$devc" allow '*'
"$devc" allow rubygems.org
inside 'curl -sS -m 30 --retry 3 --retry-all-errors -o /dev/null https://rubygems.org' || fail "devc allow works"
pass "devc allow works"

inside 'socat TCP-LISTEN:18080,fork,reuseaddr SYSTEM:"echo hello" >/dev/null 2>&1 &'
sleep 1
[ "$(curl -s --http0.9 --noproxy '*' -m 5 http://127.0.0.1:18080 | head -n 1)" = hello ] || fail "--port works"
pass "--port works"

inside 'mkdir .claude'
"$devc" shell true </dev/null 2>&1 | grep -q 'can change .claude' || fail "a new protected path is reported"
pass "a new protected path is reported"
status=0
"$devc" shell sh -c 'exit 7' </dev/null 2>/dev/null || status=$?
[ "$status" = 7 ] || fail "exit status is kept"
pass "exit status is kept"

inside 'touch ~/kept'
"$devc" rebuild
inside 'test -f ~/kept' || fail "home survives a rebuild"
refute "a rebuild locks new paths" inside 'touch .claude/x'
"$devc" stop
inside true
refute "limits survive a restart" inside 'curl -fsS -m 10 https://index.rubygems.org'
inside 'curl -fsS -m 30 -o /dev/null https://registry.npmjs.org/is-odd' || fail "the proxy restarts"
pass "the proxy restarts"

cd "$work/b/app"
git init -q .
echo b >which
[ "$(inside 'cat which')" = b ] || fail "same-named directories stay apart"
pass "same-named directories stay apart"
"$devc" rebuild --net none
refute "--net none has no network" inside 'curl -fsS -m 10 https://registry.npmjs.org/is-odd'
"$devc" rebuild --net open
inside 'curl -fsS -m 30 -o /dev/null https://rubygems.org' || fail "--net open works"
pass "--net open works"

mkdir "$work/a/rex"
chmod a+rwX "$work/a/rex"
cd "$work/a/rex"
git init -q .
on_rex() {
	ssh -F "$HOME/.local/share/devc/rex/ssh_config" devc-rex "$1"
}
clipboard() {
	on_rex "rex block call -b \$(rex block ls -s $1 -q --short=false) clipboard_read '{}'"
}
refute "Rex needs the locked network" "$devc" rex --net open
"$devc" rebuild --net locked
"$devc" rex
sleep 2
on_rex 'rex new shell' >/dev/null
sleep 2
on_rex "rex send -s shell 'cat /proc/sys/kernel/hostname >host; echo \$HTTPS_PROXY >proxy; pwd >dir' && rex send-key -s shell enter"
sleep 2
[ "$(cat host)" = "$(inside 'cat /proc/sys/kernel/hostname')" ] || fail "a Rex tab opens in the sandbox"
[ "$(cat dir)" = /workspaces/rex ] || fail "a Rex tab opens in the project"
grep -q devcproxy-rex proxy || fail "a Rex tab uses the network proxy"
pass "a Rex tab opens in the sandbox"
refute "the sandbox cannot use rex open" inside 'rex open https://example.com'
refute "the sandbox cannot see the Rex files" inside 'ls /home/rexdev/.local'
on_rex "rex new control -- sh -c 'printf \"\\033]52;c;Y29udHJvbA==\\007\"; sleep 60'" >/dev/null
printf '\033]52;c;YXR0YWNr\007\033\033]52;c;YXR0YWNr\007]52;c;YXR0YWNr\007\033\000]52;c;YXR0YWNr\007' >attack
on_rex "rex send -s shell 'cat attack; cat attack >&2' && rex send-key -s shell enter"
sleep 2
clipboard control | grep -q control || fail "the clipboard check works"
refute "the sandbox cannot set the clipboard" clipboard shell
"$devc" stop
"$devc" up
sleep 2
on_rex 'rex ls' | grep -q shell || fail "Rex sessions survive a stop"
pass "Rex sessions survive a stop"
"$devc" rebuild
sleep 2
on_rex 'rex ls' >/dev/null || fail "Rex survives a rebuild"
pass "Rex survives a rebuild"
"$devc" rex off
refute "devc rex off works" "$runtime" inspect devcrex-rex

mkdir "$work/a/custom"
cd "$work/a/custom"
git init -q .
mkdir .devcontainer
# shellcheck disable=SC2016
printf 'ARG BASE\nFROM ${BASE}\nENV CUSTOM=yes\n' >.devcontainer/Containerfile
# shellcheck disable=SC2016
[ "$(inside 'echo $CUSTOM')" = yes ] || fail "a project Containerfile is used"
pass "a project Containerfile is used"

mkdir "$work/stub"
printf '#!/bin/sh\necho "$*" >>"%s/log"\n' "$work" >"$work/stub/docker"
chmod +x "$work/stub/docker"
picked() {
	: >"$work/log"
	PATH="$work/stub:$PATH" DEVC_IMAGE='' DEVC_RUNTIME=docker XDG_DATA_HOME="$work/picked" "$devc" up
	grep -o 'dev-container:[a-z]*' "$work/log" | sort -u
}
[ "$(picked)" = dev-container:base ] || fail "a project Containerfile gets the base image"
pass "a project Containerfile gets the base image"
# shellcheck disable=SC2016
printf 'ARG BASE=ghcr.io/brhelwig-dev/dev-container:rust\nFROM ${BASE}\n' >.devcontainer/Containerfile
[ "$(picked)" = dev-container:rust ] || fail "a project Containerfile picks its image"
pass "a project Containerfile picks its image"
# shellcheck disable=SC2016
printf 'ARG BASE=example.com/other:rust\nFROM ${BASE}\n' >.devcontainer/Containerfile
[ "$(picked)" = dev-container:base ] || fail "a project Containerfile cannot pick another image"
pass "a project Containerfile cannot pick another image"
cd "$work/b/app"
[ "$(picked)" = dev-container:latest ] || fail "other projects get the latest image"
pass "other projects get the latest image"

"$devc" -n opt up --no-mount
"$devc" -n opt stop
case $("$runtime" inspect -f '{{.State.Status}}' devc-opt) in
running) fail "options work before the command" ;;
esac
pass "options work before the command"
mkdir -p "$HOME/.local/share/devc/broken"
: >"$HOME/.local/share/devc/broken/env"
"$devc" ls >/dev/null || fail "ls survives a broken environment"
"$devc" rm -n broken --purge -y || fail "rm removes a broken environment"
pass "a broken environment can be listed and removed"
cd "$HOME"
refute "the home directory is refused" "$devc" -n home up
cd /
refute "/ is refused" "$devc" -n root up

mkdir -p "$work/plain" "$work/c/default/sub"
cd "$work/plain"
inside 'touch ~/standing'
cd "$HOME"
inside 'test -f ~/standing && [ ! -e /workspaces ]' || fail "folders outside a repository share default"
pass "folders outside a repository share default"
refute "default has the allowed hosts only" inside 'curl -fsS -m 10 https://rubygems.org'
cd "$work/c/default"
git init -q .
chmod -R a+rwX "$work/c"
refute "a repository named default stays apart" inside 'test -f ~/standing'
inside 'test -d /workspaces/default/.git' || fail "a repository named default is mounted"
cd sub
inside 'test -d /workspaces/sub' || fail "a folder inside a repository is mounted"
pass "a folder inside a repository is mounted"
cd "$work/plain"
"$devc" -n plain up
inside 'test -d /workspaces/plain' || fail "a folder keeps the environment made for it"
pass "a folder keeps the environment made for it"
