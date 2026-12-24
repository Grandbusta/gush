# Gush 🩸

**Fast npm installs from a shared store.** Gush installs, adds and removes packages like npm
and writes the same `package-lock.json`, but downloads each package once per machine, clones
it into `node_modules` instead of copying, and only touches what changed since the last
install. With a warm cache it's 13× faster than npm, 6× faster than pnpm and as fast as Bun;
when nothing changed it's about 4× faster than Bun. A second project costs about 10 MB of disk
instead of 500.

![npm vs Gush installing the same Next.js app with a warm cache: npm 4.33s, Gush 0.27s](docs/demo.gif)

It's written in [Blood](https://github.com/anomalyco/blood) and ships as a single ~2.8 MB binary.
It's a community project and not affiliated with Anomaly.

```console
$ gush install
Installed 403 packages in 293ms: 403 from store, 117 skipped for other platforms

$ gush install
Already up to date: 403 packages (2ms)
```

> **Status: early.** Gush installs real projects (Next.js, Vite, esbuild, sharp, npm
> workspaces) on macOS, but Blood itself is pre-alpha. Keep npm around while trying it.

## Benchmarks

Installing a Next.js app (403 packages):

| | npm | Yarn | pnpm | Bun | **Gush** |
|---|---:|---:|---:|---:|---:|
| Warm cache | 3.94 s | 3.50 s | 1.88 s | 0.30 s | **0.29 s** |
| Nothing changed | 0.24 s | 0.14 s | 0.25 s | 0.07 s | **0.02 s** |
| Disk used by 3 projects | 1.6 GB | 1.6 GB | 63 MB | 30 MB | **30 MB** |

**With a warm cache, Gush is 13× faster than npm, 12× faster than Yarn and 6× faster than pnpm,
and level with Bun. When nothing changed, it's about 4× faster than Bun.**

<sub>Apple Silicon Mac, Node 26.15, npm 11.21, Yarn 1.22, pnpm 10.20, Bun 1.5; each tool with
its own cache, best of 3 runs. First-time installs (downloading everything) depend mostly on
your network and are about even across npm, pnpm, Bun and Gush.</sub>

The same comparison runs on Linux (x64 and arm64) in GitHub Actions whenever
[`benchmarks/`](benchmarks/) changes; that folder also explains how to run it yourself.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Grandbusta/gush/main/install.sh | sh
```

This downloads the latest release for macOS (Apple Silicon) or Linux (x64, arm64), checks
its SHA-256, and puts `gush` in `~/.gush/bin`. Linux builds need glibc 2.35 or newer.

To build from source instead, install [Blood](https://github.com/anomalyco/blood) 0.0.22, then:

```sh
git clone https://github.com/Grandbusta/gush.git && cd gush
blood build gush.main -o gush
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
gush run build               # run a package.json script (with prebuild/postbuild), or just: gush build
gush run                     # list the scripts
gush x tsc --noEmit          # run a command from node_modules/.bin
gush x cowsay@1.5.0 hi       # or install it once into a cache and run it, like npx
gush ci --omit=dev           # production install
gush ci --ignore-scripts     # don't run install scripts
gush ci -C path/to/app       # install another folder
gush ci --os=linux --cpu=x64 # node_modules for another platform (e.g. a Linux container)
gush rebuild                 # run install scripts again (or: gush rebuild bufferutil)
gush add -g cowsay           # global packages; commands go in ~/.gush/bin (ls -g, remove -g, bin -g)
gush link                    # in a package folder: make it linkable; then in a project:
gush link my-lib             # node_modules/my-lib -> that folder (gush unlink my-lib undoes it)
gush store status            # what the store holds, used and unused by installed projects
gush store prune             # delete what no installed project uses (--all: the whole store)
gush store verify            # find damaged store entries and delete them (refetched next time)
```

Store housekeeping: every install records which store entries its project uses (in
`~/.gush/projects`), so `gush store prune` deletes only entries that no project still
installed on this machine uses, like `pnpm store prune`; projects whose `node_modules` is gone
are forgotten. Installs and prunes take a lock on the store, so a prune waits for running
installs. Each unpacked package keeps a list of its files (size and hash), which
`gush store verify` checks.

Shortcuts: every install records a fingerprint of what decides the tree (lockfiles,
package.json files, settings files, patches, options, platform, Node.js, Gush's version). When
nothing changed, `gush install` / `gush ci` answer in about a millisecond without reading the
lockfile. On macOS, when the same install has been made twice on the machine, its finished
`node_modules` folders are kept as clones in `~/.gush/trees`; the next install of that exact
fingerprint into a project without `node_modules` clones them back whole (roughly 20–30%
faster on large trees). Projects with local `file:` dependencies skip both shortcuts, and
`gush store prune` drops saved trees no project uses.

Install scripts: when Node.js changes (another version, or another binary), the next install
places packages with install scripts afresh and runs their scripts again, or reuses a build
already made for that Node. Installing for another platform (`--os`, `--cpu`, `--libc`, or
`supportedArchitectures` in pnpm-workspace.yaml, package.json `pnpm`, or .yarnrc.yml) never
runs install scripts.

Links: like npm, a later `gush install` undoes `gush link`: a linked package that isn't in the
lockfile is removed, and one that is gets the locked version back.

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

## Overrides

`overrides` in package.json work as in npm: replace a package everywhere (`"cookie": "0.7.2"`),
only inside one package's tree (`"debug": { "ms": "2.1.3" }`), only for some versions
(`"send@0.19.0": { "mime": "1.4.1" }`), or reuse the project's own spec (`"qs": "$qs"`). As in
npm, an override that contradicts one of the project's direct dependencies is refused, and the
lockfile keeps each package's declared ranges while the tree uses the overridden versions.

## Peer dependencies, engines and release age

When Gush resolves, it handles peer dependencies like npm 7+: a package's required peers are
placed along with it, preferring the version the package that asked for it wants, and a peer in
the way is replaced (or moved down next to its users) when everything using it allows. A conflict
that can't be resolved fails with npm's `ERESOLVE` report (who needs what, what was found)
when it concerns the project's own dependencies, and is a warning otherwise.

```sh
gush install --legacy-peer-deps    # npm 6: don't install or check peers
gush install --strict-peer-deps    # fail on every peer conflict, not only the project's
gush install --force               # turn peer conflicts and engine mismatches into warnings
gush install --engine-strict       # fail when engines.node excludes the running Node
gush install --before=2025-06-01   # only versions published by that date
gush install --min-release-age=3d  # only versions at least 3 days old (a bare number is days)
gush install --prefer-offline      # resolve from cached metadata without revalidating it
```

The same settings are read from `.npmrc` (`legacy-peer-deps`, `strict-peer-deps`, `force`,
`engine-strict`, `before`, `min-release-age`, `min-release-age-exclude[]`, `prefer-offline`) and
`npm_config_*` variables. Release-age limits set for other package managers apply too:
`minimumReleaseAge` (minutes) and `minimumReleaseAgeExclude` in `pnpm-workspace.yaml`,
`[install] minimumReleaseAge` (seconds) and `minimumReleaseAgeExcludes` in `bunfig.toml`, and
`npmMinimalAgeGate` with `npmPreapprovedPackages` in `.yarnrc.yml`; the strictest one wins.
Like npm, Gush prefers versions whose `engines.node` suits the running Node, warns with
`EBADENGINE` about packages that don't, and prints `deprecated` notices for packages it newly
resolves.

## Bun projects

In a project with `bun.lock` and no `package-lock.json` (or with `"packageManager": "bun@…"` and
no lockfile yet), Gush works like Bun:

- `gush ci` installs exactly what `bun.lock` pins and never changes it.
- `gush install`, `gush add`, `gush remove` and `gush update` re-resolve when package.json no
  longer matches `bun.lock`, keep everything `bun.lock` already pins, and write `bun.lock` the
  way Bun's text lockfile writer does (Bun's hoisted tree, field order and formatting).
- The layout is Bun's choice: the isolated linker (`node_modules/.bun/<name>@<version>`, with
  symlinks) for workspace projects whose `bun.lock` has `"configVersion": 1` or that were
  installed isolated before, the hoisted one otherwise. bunfig.toml `[install] linker` or
  `--linker=hoisted|isolated` decides instead.
- `catalog:` and `workspace:` versions, overrides, `patchedDependencies`, `file:` folders and
  tarballs, `link:`, and git dependencies work as in Bun. Install scripts run only for
  `trustedDependencies`, or without that list for the packages on Bun's built-in list.

On OpenCode, Gush installs the same 1,700+ packages as Bun with identical file contents, patches
included.

## pnpm projects

In a project with `pnpm-lock.yaml` (format 9, from pnpm 9 and newer) and no `package-lock.json`,
`gush install` and `gush ci` build pnpm's own layout from it: each package once under
`node_modules/.pnpm`, linked into the projects that depend on it, with pnpm's hoisting into
`node_modules/.pnpm/node_modules`. Install scripts run only for `allowBuilds` /
`onlyBuiltDependencies`, and `hoist`, `hoistPattern`, `publicHoistPattern` and
`shamefullyHoist` are honored. On vuejs/core the result is identical to pnpm's: the same 492
packages (folder names and file contents), 1,280 links and 154 commands, about 4× faster with a
warm cache. To change dependencies, use `pnpm add` / `pnpm remove`.

## Yarn projects

With `yarn.lock` and no `package-lock.json`, `gush install` and `gush ci` install exactly what
it pins, laid out the way that Yarn would:

- **Yarn 1:** the lockfile doesn't record where packages go, so Gush runs a port of Yarn 1's
  hoister (with its peer-dependency resolution and `.bin` linking) on the same inputs. On immer
  the result is identical to Yarn 1.22's: 1,529 packages and 240 commands, 7× faster warm.
- **Yarn 2–4**: ports of Yarn's package normalization (package extensions, implied `@types`
  peers), virtual-package (peer) resolution, `resolutions`, `.yarn/patches` and Yarn's built-in
  compatibility patches (TypeScript, fsevents, resolve), applied with Yarn's own patch algorithm.
  Downloads are checked against the registry's integrity (Yarn's checksums are of its zip
  archives). `link:`, `portal:`, `file:` (folders and tarballs) and git sources work; `exec:`
  doesn't. All three linkers:
  - `nodeLinker: node-modules`: Yarn's hoister and linker. On jest: the same 2,155 packages
    (file for file), 70 workspace links and 123 commands as Yarn 4.18, 5× faster warm, plus
    `node_modules/.yarn-state.yml`, so a later `yarn install` has nothing to relink.
  - `nodeLinker: pnp` (Yarn's default): `.pnp.cjs` and `.pnp.loader.mjs` with Yarn's own
    runtime. Gush's store stands in for Yarn's global cache (unpacked, so no zip layer), and the
    packages Yarn unplugs (build scripts, native files, `dependenciesMeta`) go to
    `.yarn/unplugged`. On jest the package map is the same as Yarn 4.18's apart from where cached
    packages live (2,686 entries), and all 9,931 dependency edges resolve to the same packages.
  - `nodeLinker: pnpm`: `node_modules/.store/<package>/package` with links beside it, and
    `.package-map.json`, as Yarn writes them.
  Build scripts follow Yarn: off by default from Yarn 4.14 (`enableScripts`), on for
  `dependenciesMeta.<name>.built: true`.

To change dependencies, use `yarn add` / `yarn remove`.

`patchedDependencies` (Bun's, `pnpm.patchedDependencies`, and pnpm-workspace.yaml's) also apply
in npm projects.

## Workspaces

Workspaces come from package.json `workspaces` (npm, Yarn, Bun) or pnpm-workspace.yaml.
Both npm's and pnpm's ways of picking them work:

```sh
gush run build -w @app/api -w packages/ui   # npm: these workspaces, one after another
gush run test --workspaces --if-present     # npm: every workspace (-ws), --include-workspace-root
gush run build -r                           # pnpm: every workspace, dependencies first, 4 at once
gush run build --filter "@app/web..."       # pnpm selectors: name globs, ./dir, {dir/**}, pkg...,
gush run lint --filter "...[origin/main]"   #   ...pkg, ^, ! and [git-ref] (changed since)
gush run dev -r --parallel                  # all at once (watchers, servers); --workspace-concurrency=n, --no-bail
gush exec -r -- pwd                         # a command in each workspace
gush add zod -w @app/api                    # edit that workspace's package.json (npm projects)
gush ci --filter @app/api                   # install only what @app/api needs (Docker-friendly)
gush deploy @app/api out/api                # standalone copy with its production dependencies
```

With `-r`/`--filter`, output is prefixed with each workspace's folder, as pnpm prints it, and
the run stops at the first failure. The order and the selection match pnpm's own on vuejs/core.
A partial install (`--filter`, `-w` without packages) installs the selected workspaces'
dependencies, the workspace packages they use and those packages' production dependencies, and
the root's own dependencies only when the root is selected (`--include-workspace-root`); it
keeps what an earlier install placed and never writes the lockfile (package-lock.json,
pnpm-lock.yaml and bun.lock projects). `gush deploy` copies the workspace's packed files (as
`npm pack` picks them), installs its production dependencies at the versions the lockfile has,
and copies the workspace packages it depends on into its node_modules, like `pnpm deploy`.

## Proxies, registries and certificates

Gush reads the same settings as npm: `npm_config_*` environment variables, then the project's
`.npmrc`, the user's (`$NPM_CONFIG_USERCONFIG` or `~/.npmrc`) and the global one
(`$NPM_CONFIG_GLOBALCONFIG` or `$PREFIX/etc/npmrc`), the first that sets a key winning:

| Setting | `.npmrc` | Environment |
|---|---|---|
| HTTPS proxy | `https-proxy` (or `proxy`) | `HTTPS_PROXY` (or `HTTP_PROXY`) |
| HTTP proxy | `proxy` | `HTTP_PROXY` |
| Hosts to reach directly | `noproxy` | `NO_PROXY` |
| Extra trusted CA certificates | `cafile` | `NODE_EXTRA_CA_CERTS` |
| Registry | `registry`, `@scope:registry` | |
| Registry tokens | `//host/:_authToken`, `//host/:_auth`, `//host/:username` + `:_password` | `${VAR}` expansion |

Proxies are used through HTTP `CONNECT` tunnels, so TLS still runs end to end and
certificates are checked against the real registry. The proxy resolves host names, so
installs work on networks that block outside DNS. Credentials go in the proxy URL
(`http://user:pass@proxy:8080`, percent-encoded). `NO_PROXY` takes host names and domains
(`.corp.example` also matches its subdomains) or `*`. A `cafile` is added to the system's
trusted roots, for proxies that re-sign TLS with a company certificate. Git dependencies use
the same proxy settings.

`.npmrc` also sets `save-exact`, `save-prefix` (for `gush add`), `ignore-scripts`,
`omit`/`include`/`production` (and `NODE_ENV=production` omits devDependencies, as in npm) and
`maxsockets` (downloads at once, unless `-j` is given). `engine-strict` turns an unmet
`engines.node` into an error.

Each tool's own settings apply in its projects, over `.npmrc`:

- **Yarn 2–4:** `.yarnrc.yml` in the project and its parent folders and `~/.yarnrc.yml`, and
  `YARN_*` variables: `npmRegistryServer`, `npmScopes` (registry and credentials per scope),
  `npmRegistries`, `npmAuthToken`, `npmAuthIdent`, `npmAlwaysAuth`, `httpProxy`, `httpsProxy`,
  `caFilePath`, `networkConcurrency`, `enableScripts`, with `${VAR}` / `${VAR:-default}`. As
  in Yarn, credentials go with scoped packages, and with the rest only under `npmAlwaysAuth`.
- **Yarn 1:** `.yarnrc` (`registry "..."`, `"@scope:registry" "..."`, any `.npmrc` key) in the
  project, its parents and `~`, and `YARN_*` variables. Credentials go with scoped packages
  unless `always-auth` is set; `registry.npmjs.org` credentials also cover `registry.yarnpkg.com`.
- **Bun:** `bunfig.toml` and `~/.bunfig.toml` (or `$XDG_CONFIG_HOME/.bunfig.toml`), `[install]`
  `registry` (a URL, which may carry `user:password@`, or `{ url, token }` /
  `{ url, username, password }`), `[install.scopes]`, `cafile`, `exact`, `production`, `dev`,
  `optional`; `BUN_CONFIG_REGISTRY` / `NPM_CONFIG_REGISTRY` over those.

Before installing, Gush checks package.json's `devEngines` (`runtime`, `os`, `cpu`, `libc`,
with `onFail: error | warn | ignore`, as npm 10.9+ does) and `engines.node` (a warning) against
the running Node. A `packageManager` (or `devEngines.packageManager`) naming a different tool
than the lockfile's gets a one-line note and never blocks the install.

## Development

```sh
blood test --all-reaching   # unit tests
blood check && blood lint
blood build gush.main -o gush
bash benchmarks/bench.sh ./gush   # time npm, pnpm, Yarn, Bun and Gush (see benchmarks/)
```
