#!/usr/bin/env sh
# Runs every mode of the prototype on Windows (Git Bash) or Linux. Needs uv and curl.
set -e
cd "$(dirname "$0")"
VERSION=v2.9.8
case "$(uname -s)" in
  Linux) dir=linux; asset=deno-x86_64-unknown-linux-gnu.zip; bin=deno ;;
  *) dir=windows; asset=deno-x86_64-pc-windows-msvc.zip; bin=deno.exe ;;
esac
if [ ! -x "bin/$dir/$bin" ]; then
  mkdir -p "bin/$dir" && printf '*\n' > bin/.gitignore
  curl -fsSL -o "bin/$asset" "https://github.com/denoland/deno/releases/download/$VERSION/$asset"
  unzip -oq "bin/$asset" -d "bin/$dir" && chmod +x "bin/$dir/$bin"
fi
"bin/$dir/$bin" --version | head -1
for mode in --zero --grant-net --grant-read --naive; do
  uv run --no-project python host.py "$mode"
  echo
done
