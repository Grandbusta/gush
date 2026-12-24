# Gush

**Fast npm installs from a shared store.** Gush is a drop-in `npm ci`: it installs exactly what
your `package-lock.json` says, but downloads each package once per machine, clones it into
`node_modules` instead of copying, and only touches what changed since the last install.

It's written in [Blood](https://github.com/anomalyco/blood) and ships as a single ~2.3 MB binary.
It's a community project and not affiliated with Anomaly.

```console
$ gush ci
Installed 406 packages in 268ms: 406 from store, 114 skipped for other platforms

$ gush ci
Already up to date: 406 packages (2ms)
```

> **Status: early.** Gush installs real projects (Next.js, Vite, esbuild, sharp, npm
> workspaces) on macOS, but Blood itself is pre-alpha. Keep npm around while trying it.

## Benchmarks

On an Apple Silicon Mac, best of 3 runs. Every tool got its own empty cache, so nothing was
shared between tools. The "cold" rows depend mostly on network speed, and the network here was slow.

**Next.js app** (406 packages: next, react, sharp, eslint, vitest, tailwind, typescript…)

| | npm 10.8 | pnpm 10.20 | bun 1.2.20 | **gush 0.1** |
|---|---:|---:|---:|---:|
| Warm cache, no `node_modules` | 3,985 ms | 1,878 ms | 838 ms | **268 ms** |
| Nothing changed | 5,049 ms (`ci`) / 408 ms (`install`) | 311 ms | 34 ms | **20 ms** |
| Cold (download everything) | 65 s | 70 s | 59–74 s* | **54–62 s*** |

**Small app** (85 packages: express, lodash, chalk, typescript, esbuild, vite)

| | npm | pnpm | bun | **gush** |
|---|---:|---:|---:|---:|
| Warm cache, no `node_modules` | 906 ms | 439 ms | 545 ms | **36 ms** |
| Nothing changed | 988 ms (`ci`) / 196 ms (`install`) | 216 ms | 24 ms | **18 ms** |
| Cold | 8.0 s | 11.3 s | 10.9 s* (median of 5) | 11.1 s* (median of 5) |

Commands: `npm ci`, `pnpm install --frozen-lockfile`, `bun install --frozen-lockfile`, `gush ci`.
Cold installs are limited by bandwidth here (curl alone needs about as long to fetch the same
tarballs), and the network varied between sessions: the rows marked * were measured back to back
in a later, slower session than the npm and pnpm numbers. Gush downloads with a pool of
workers, each unpacking its package into the store as soon as it arrives, so a slow file
never holds up the rest.

## Install

Gush is built from source with the Blood toolchain (macOS 15+ on Apple Silicon, or Linux):

```sh
# Blood (see https://github.com/anomalyco/blood for the installer)
curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh && sh install.sh
export PATH="$HOME/.blood/bin:$PATH"

# Gush
git clone https://github.com/Grandbusta/gush.git && cd gush
blood build gush.main -o gush
mv gush /usr/local/bin/   # or anywhere on your PATH
```

## Usage

```sh
gush install                 # install; resolves package.json first if the lockfile is missing or stale
gush install react zod@^3    # add packages (also: gush add)
gush add -D typescript       # dev dependency (-O optional, -E exact version)
gush remove lodash           # remove packages (also: rm, uninstall)
gush update                  # newest versions your ranges allow (or: gush update react)
gush add user/repo#v2        # GitHub (also github:, gitlab:, bitbucket:, git+https://…, #semver:^2)
gush add ../my-lib           # a local folder (symlinked, like npm)
gush add ./pkg-1.0.0.tgz     # a local tarball, or a tarball URL
gush ci                      # install exactly what package-lock.json says; never changes it
gush ci --omit=dev           # production install
gush ci --ignore-scripts     # don't run install scripts
gush ci -C path/to/app       # install another folder
gush store status            # how many packages the store holds
gush store prune             # delete the store (it refills on the next install)
```

Gush writes a standard `package-lock.json` (v3) that npm reads as its own: on the test
projects below, the lockfile Gush resolves matches npm's entry for entry, `npm ls` reports no
problems, and `npm ci` installs from it without changing it.

## How it works

1. **Resolves when needed.** If `package-lock.json` is missing or no longer matches
   `package.json`, Gush builds the dependency tree npm would: npm-compatible semver, the same
   processing order and hoisting, conflicts nested at the highest safe folder, peers kept
   compatible, `npm:` aliases and workspaces. Versions already in the lockfile are kept when
   they still fit, and package metadata is fetched in parallel and cached (with ETags).
   `gush ci` skips this and refuses a stale lockfile, like `npm ci`.
2. **Picks the right packages for this machine.** Packages built for other OSes and CPUs
   (`os`/`cpu` in the lockfile) are skipped, so you get `@esbuild/darwin-arm64` and not the other 24.
3. **Downloads only what the store lacks.** A pool of workers each takes the next package,
   downloads it, checks it, and unpacks it while the others keep downloading. Failures that may
   be temporary (timeouts, dropped connections, 5xx, 429) are retried. Every tarball is
   **checked against its SHA-512 integrity hash** before use.
4. **Unpacks once into the store** (`~/.gush/store`, or `$GUSH_HOME`), atomically. Paths that
   escape the package and links inside tarballs are refused, as npm does.
5. **Clones into `node_modules`.** On APFS (macOS) each package folder is a copy-on-write
   clone: it takes almost no extra disk space, and editing a file in `node_modules` never
   changes the store or other projects. Elsewhere Gush falls back to hard links, then copies.
   Top-level packages are cloned into place by the download workers the moment they're
   unpacked; nested ones follow, a depth level at a time, in parallel. Packages for other
   platforms are skipped, along with anything only they need.
6. **Handles git, folder and tarball dependencies like npm.** Git refs, tags and
   `#semver:` ranges are pinned to a commit with `git ls-remote`. GitHub repositories download
   as tarballs (no git needed), others use a shallow fetch. A `prepare` script runs first, with
   the repository's dependencies installed, and the result is packed by npm's rules (`files`,
   `.npmignore`/`.gitignore`). Local folders are symlinked; local and remote tarballs are
   hashed like registry ones. Committed versions stay pinned until `gush update`.
7. **Links `.bin` commands** and makes them executable.
8. **Runs install scripts** (`preinstall`, `install`, `postinstall`, plus `node-gyp rebuild` for
   native addons), deepest packages first, independent ones side by side.
9. **Caches what install scripts built.** After esbuild's or sharp's script runs once, the
   built package is kept in the store, keyed by package, platform, CPU, Node binary and the exact
   dependencies it resolves. Next time it's cloned pre-built and the script is skipped.
10. **Remembers what it installed** (`node_modules/.gush-state`). The next run compares it with
   the lockfile and only adds, removes or replaces the difference.

## Limitations

- Old v1 lockfiles (npm 6) are re-resolved from `package.json` rather than read.
- Private registries work through `//host/:_authToken=` (or `_auth`) lines in the project's or
  your `~/.npmrc`, with `${VAR}` expansion.
- Tested on macOS (APFS). Linux should work through hard links but is untested. Windows isn't supported.
- Blood's TLS has not been independently audited. Gush checks every download against the hash
  in your lockfile, so a tampered tarball is rejected even if the connection were compromised.

## Development

```sh
blood test --all-reaching   # unit tests
blood check && blood lint
blood build gush.main -o gush
```

| File | What it does |
|---|---|
| `main.blood` | Command line, output |
| `install.blood` | The install plan: diff, fetch, place, bins, scripts, state |
| `lock.blood` | `package-lock.json` parsing |
| `integrity.blood` | SRI hashes (sha512/sha1) |
| `fetch.blood` | Parallel downloads with retries |
| `unpack.blood` | Safe `.tgz` extraction |
| `store.blood` | The shared store, clonefile/hardlink/copy |
| `npmrc.blood` | Registry tokens from `.npmrc` |
| `semver.blood` | npm-compatible versions and ranges |
| `registry.blood` | Package metadata: fetch, cache, pick versions |
| `resolve.blood` | Builds npm's dependency tree |
| `lockwrite.blood` | Writes package-lock.json v3 |
| `project.blood` | package.json reading and editing, workspaces |
| `add.blood` | install / add / remove / update, git checkouts into the store |
| `sources.blood` | git, folder and tarball dependency specs |
| `packlist.blood` | npm's pack rules for git dependencies |
