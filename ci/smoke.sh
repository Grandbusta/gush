#!/bin/sh
# End-to-end check of a gush binary on a real project: install, use, reinstall, edit, run.
# Usage: ci/smoke.sh path/to/gush
set -eu
G="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
work="$(mktemp -d)"
export GUSH_HOME="$work/home"
trap 'rm -rf "$work"' EXIT
cd "$work"

cat > package.json <<'EOF'
{
  "name": "smoke",
  "version": "1.0.0",
  "private": true,
  "dependencies": { "express": "^4.21.0", "chalk": "^5.3.0" },
  "devDependencies": { "esbuild": "^0.24.0", "typescript": "^5.6.0" },
  "scripts": { "versions": "tsc --version && esbuild --version" }
}
EOF

echo "--- gush --version"; "$G" --version
echo "--- resolve and install"; "$G" install
node -e "require('express'); import('chalk').then(c => console.log(c.default.green('modules load')))"
echo "--- gush run"; "$G" run versions
echo "--- npm ls"; npm ls --all > /dev/null && echo "npm ls: no problems"

echo "--- same tree as npm"
mkdir npm && cp package.json npm/
(cd npm && npm install --package-lock-only --ignore-scripts --no-audit --no-fund > /dev/null)
node -e '
const a = require("./npm/package-lock.json").packages, b = require("./package-lock.json").packages;
const ka = Object.keys(a).sort(), kb = Object.keys(b).sort();
const diff = ka.filter(k => !(k in b)).concat(kb.filter(k => !(k in a)));
const vers = ka.filter(k => k in b && a[k].version !== b[k].version);
if (diff.length || vers.length) { console.error("lockfiles differ", diff, vers); process.exit(1); }
console.log("lockfile matches npm:", ka.length, "entries");'

echo "--- reinstall from the store"; rm -rf node_modules; "$G" ci
echo "--- nothing changed"; "$G" ci | tee out.txt; grep -q "Already up to date" out.txt
echo "--- add and remove"; "$G" add lodash; node -e "require('lodash')"; "$G" remove lodash
echo "--- exec"; "$G" x cowsay@1.5.0 "smoke test passed"
