#!/usr/bin/env bash
# Benchmarks npm, pnpm, Yarn 1, Bun and Gush installing the same project, each from its own
# lockfile: cold (empty cache, no node_modules), warm (cache kept, node_modules removed; best
# of 3) and no-op (nothing changed; best of 3). Install scripts are skipped for every tool.
#
#   bash benchmarks/bench.sh ./gush [project-package.json-url]
#
# With no URL it benchmarks every project in benchmarks/projects.txt. Prints a Markdown table
# per project (also appended to $GITHUB_STEP_SUMMARY when set).
set -euo pipefail

# No URL: one run per project in projects.txt.
if [ -z "${2:-}" ]; then
  for url in $(grep -v '^[[:space:]]*#' "$(dirname "$0")/projects.txt" | grep -v '^[[:space:]]*$'); do
    bash "$0" "$1" "$url"
  done
  exit 0
fi

GUSH="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
PKG_URL="$2"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
curl -fsSL "$PKG_URL" -o "$W/package.json"

now() { python3 -c 'import time; print(time.time())'; }
secs() { python3 -c "print(f'{$2 - $1:.2f}')"; }
best() { python3 -c "import sys; print(f'{min(float(x) for x in sys.argv[1:]):.2f}')" "$@"; }

export npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0

# Per tool: resolve once (untimed), then the frozen install command.
resolve() {
  case "$1" in
    npm)  npm install --package-lock-only --ignore-scripts --cache "$W/c-npm" ;;
    pnpm) pnpm install --lockfile-only --ignore-scripts --store-dir "$W/c-pnpm" ;;
    yarn) yarn install --ignore-scripts --cache-folder "$W/c-yarn" --non-interactive && rm -rf node_modules ;;
    bun)  BUN_INSTALL_CACHE_DIR="$W/c-bun" bun install --lockfile-only --ignore-scripts ;;
    gush) cp "$W/npm/package-lock.json" . ;;
  esac
}
install() {
  case "$1" in
    npm)  npm ci --ignore-scripts --cache "$W/c-npm" ;;
    pnpm) pnpm install --frozen-lockfile --ignore-scripts --store-dir "$W/c-pnpm" ;;
    yarn) yarn install --frozen-lockfile --ignore-scripts --cache-folder "$W/c-yarn" --non-interactive ;;
    bun)  BUN_INSTALL_CACHE_DIR="$W/c-bun" bun install --frozen-lockfile --ignore-scripts ;;
    gush) GUSH_HOME="$W/c-gush" "$GUSH" ci --ignore-scripts ;;
  esac
}
noop() {
  case "$1" in
    npm)  npm install --ignore-scripts --cache "$W/c-npm" ;;
    gush) GUSH_HOME="$W/c-gush" "$GUSH" install --ignore-scripts ;;
    *)    install "$1" ;;
  esac
}

rows=""
for tool in npm pnpm yarn bun gush; do
  d="$W/$tool"
  mkdir -p "$d" && cp "$W/package.json" "$d/"
  cd "$d"
  resolve "$tool" > /dev/null 2>&1
  rm -rf "$W/c-$tool" node_modules
  a=$(now); install "$tool" > /dev/null 2>&1; b=$(now); cold=$(secs "$a" "$b")
  w=()
  for _ in 1 2 3; do
    rm -rf node_modules
    a=$(now); install "$tool" > /dev/null 2>&1; b=$(now); w+=("$(secs "$a" "$b")")
  done
  n=()
  for _ in 1 2 3; do
    a=$(now); noop "$tool" > /dev/null 2>&1; b=$(now); n+=("$(secs "$a" "$b")")
  done
  rows="$rows| $tool | $cold s | $(best "${w[@]}") s | $(best "${n[@]}") s |\n"
  echo "$tool: cold ${cold}s, warm $(best "${w[@]}")s, no-op $(best "${n[@]}")s" >&2
  cd "$W"
done

{
  echo "### Install benchmark ($(uname -sm), $(node --version))"
  echo
  echo "Project: \`$PKG_URL\`"
  echo
  echo "| Tool | Cold | Warm | No-op |"
  echo "|---|---|---|---|"
  printf "%b" "$rows"
  echo
  echo "npm $(npm --version), pnpm $(pnpm --version), Yarn $(yarn --version), Bun $(bun --version), $("$GUSH" --version)"
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
