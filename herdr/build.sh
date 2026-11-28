#!/bin/sh
# Builds herdr v0.9.5 with zellij-slots.patch and installs it to ~/.local/bin/herdr.
# Needs cargo; downloads Zig 0.16.0 (herdr's build needs it) if it is not installed.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
src="$HOME/src/herdr"
zig_dir="$HOME/.local/share/zig-0.16.0"

if [ ! -d "$src/.git" ]; then
  git clone https://github.com/herdrdev/herdr.git "$src"
fi
cd "$src"
if ! git rev-parse -q --verify zellij-slots >/dev/null; then
  git checkout -b zellij-slots v0.9.5
  git am "$here/zellij-slots.patch"
fi
git checkout zellij-slots

zig="$(command -v zig || true)"
if [ -z "$zig" ] || ! "$zig" version | grep -q '^0\.16\.'; then
  if [ ! -x "$zig_dir/zig" ]; then
    mkdir -p "$zig_dir"
    curl -fsSL "https://ziglang.org/download/0.16.0/zig-$(uname -m)-linux-0.16.0.tar.xz" \
      | tar -xJ --strip-components=1 -C "$zig_dir"
  fi
  zig="$zig_dir/zig"
fi

ZIG="$zig" cargo build --release
mkdir -p "$HOME/.local/bin"
install -m755 target/release/herdr "$HOME/.local/bin/herdr"
"$HOME/.local/bin/herdr" --version

# Hand the running server over to the new build: panes and zellij sessions stay up, then the
# zellij Claudes are re-registered (herdr does not carry them over). Reopen the herdr window
# to pick up changes in the client itself.
sock="$HOME/.config/herdr/herdr.sock"
ping='{"id":"b","method":"ping","params":{}}'
if command -v socat >/dev/null &&
  printf '%s\n' "$ping" | timeout 3 socat - "UNIX-CONNECT:$sock" 2>/dev/null | grep -q '"live_handoff":true'; then
  printf '{"id":"b","method":"server.live_handoff","params":{"import_exe":"%s"}}\n' \
    "$HOME/.local/bin/herdr" | timeout 60 socat - "UNIX-CONNECT:$sock"
  echo
  for _ in $(seq 30); do
    printf '%s\n' "$ping" | timeout 2 socat - "UNIX-CONNECT:$sock" 2>/dev/null | grep -q pong && break
    sleep 1
  done
  sleep 2
  HERDR_BIN_PATH="$HOME/.local/bin/herdr" "$HOME/.local/bin/herdr-zj-announce"
fi
