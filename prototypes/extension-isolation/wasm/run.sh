#!/usr/bin/env bash
# Fetch the pinned wasmtime, build the extension if cargo is there, run all modes.
# Works in Git Bash (Windows) and on Linux. Output also goes to results-<os>.txt.
set -euo pipefail
cd "$(dirname "$0")"
V=v50.0.3
case "$(uname -s)" in
  Linux) os=linux; archive="wasmtime-$V-x86_64-linux.tar.xz" ;;
  *) os=windows; archive="wasmtime-$V-x86_64-windows.zip" ;;
esac
mkdir -p bin
if [ ! -d "bin/${archive%.*.*}" ] && [ ! -d "bin/${archive%.zip}" ]; then
  curl -sSL -o "bin/$archive" "https://github.com/bytecodealliance/wasmtime/releases/download/$V/$archive"
  (cd bin && case "$archive" in *.zip) unzip -q "$archive" ;; *) tar xf "$archive" ;; esac)
fi
# The .wasm is OS-independent: build it where the target is installed, reuse it elsewhere.
if rustup target list --installed 2>/dev/null | grep -q wasm32-wasip2; then
  (cd extension && cargo build --release --target wasm32-wasip2 -q)
fi
uv run --no-project python host.py "$@" | tee "results-$os.txt"
