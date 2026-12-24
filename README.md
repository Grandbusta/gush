# Gush

**Fast npm installs from a shared store.** Gush installs, adds and removes packages like npm
and writes the same `package-lock.json`, but downloads each package once per machine, clones
it into `node_modules` instead of copying, and only touches what changed since the last
install. With a warm cache it's 14–27× faster than npm, 7–11× faster than pnpm and 3–16×
faster than bun, and a second project costs about 10 MB of disk instead of 500.

It's written in [Blood](https://github.com/anomalyco/blood) and ships as a single ~2.8 MB binary.
It's a community project and not affiliated with Anomaly.

```console
$ gush install
Installed 403 packages in 284ms: 403 from store, 117 skipped for other platforms

$ gush install
Already up to date: 403 packages (2ms)
```

> **Status: early.** Gush installs real projects (Next.js, Vite, esbuild, sharp, npm
> workspaces) on macOS, but Blood itself is pre-alpha. Keep npm around while trying it.

## Benchmarks

Measured on an Apple Silicon Mac (Node 20.19) against npm 10.8, Yarn 1.22, pnpm 10.20 and
bun 1.2, each with its own empty cache. Warm and no-op numbers are the best of 3 runs; cold
numbers are a single run.

### Where Gush is faster

**Reinstalling with a warm cache** (a fresh `node_modules`, packages already downloaded:
CI with a cache, a new git worktree, switching branches) and **installs where nothing changed**.
That's most installs a developer runs in a day.

**Next.js app** (403 packages: next, react, sharp, eslint, vitest, tailwind, typescript…)

| | npm | Yarn | pnpm | bun | **Gush** |
|---|---:|---:|---:|---:|---:|
| Warm cache, fresh `node_modules` | 3,982 ms | 3,257 ms | 1,898 ms | 911 ms | **284 ms** |
| Nothing changed | 368 ms | 155 ms | 292 ms | 31 ms | **21 ms** |
| Cold (download everything) | 82.9 s | 264.0 s | 53.4 s | 55.3 s | **48.2 s** |

**Small app** (85 packages: express, lodash, chalk, typescript, esbuild, vite)

| | npm | Yarn | pnpm | bun | **Gush** |
|---|---:|---:|---:|---:|---:|
| Warm cache, fresh `node_modules` | 948 ms | 1,418 ms | 401 ms | 562 ms | **35 ms** |
| Nothing changed | 191 ms | 120 ms | 212 ms | 23 ms | **18 ms** |
| Cold (download everything) | 13.8 s | 82.3 s | **8.6 s** | 11.3 s | 13.3 s |

### How many times faster

| Gush vs | Warm cache (Next.js / small) | Nothing changed (Next.js / small) | Cold (Next.js / small) |
|---|---:|---:|---:|
| **npm** | **14× / 27×** | **18× / 11×** | 1.7× / 1.0× |
| **Yarn** | **11× / 41×** | **7× / 7×** | 5.5× / 6.2× |
| **pnpm** | **6.7× / 11×** | **14× / 12×** | 1.1× / 0.65× |
| **bun** | **3.2× / 16×** | 1.5× / 1.3× | 1.1× / 0.85× |

Below 1× means that tool was faster.

### How close bun gets

bun is the closest competitor. With a warm cache Gush is still 3–16× faster, mostly because
it caches what install scripts build (esbuild, sharp) and clones whole package folders in
parallel. When nothing changed, both finish in a few tens of milliseconds, too fast to
notice either way. On cold installs the two trade places: Gush was ahead on the large app,
bun and pnpm on the small one.

### Where it isn't faster (yet)

Cold installs are mostly a test of your network, not the tool: on this connection curl
alone needed about as long to fetch the same tarballs, and results swing between runs. Gush
is in the same range as npm, pnpm and bun there; Yarn 1 is several times slower because it
downloads with less parallelism. Resolving a brand-new `package.json` (no lockfile yet) is
also network-bound and takes about as long as npm.

### Disk space: one copy per machine, like pnpm

Gush keeps a single shared store (`~/.gush/store`) and clones packages into each project's
`node_modules` instead of copying them. Installing the Next.js app into **three separate
projects**:

| | npm | Yarn | pnpm | bun | **Gush** |
|---|---:|---:|---:|---:|---:|
| Disk used for 3 projects | 1.59 GB | 1.6 GB | 43–63 MB | ~30 MB | **~30 MB** |

npm and Yarn copy every file into every project (about 530 MB each). Gush, like pnpm,
downloads each package once per machine and shares it, so another project costs about
10 MB. What Gush shares with pnpm, and where it differs:

- **One download per machine:** a package already in the store is never downloaded again,
  for any project, so reinstalls work offline.
- **Cached builds, like pnpm's side-effects cache:** the results of install scripts are kept
  in the store and reused.
- **Safer sharing than hard links:** pnpm hard-links files, so editing one in `node_modules`
  changes it in every project. Gush's APFS clones share disk blocks until written, so an edit
  stays in that project.
- **npm's layout:** `node_modules` looks exactly like npm's, so tools that expect npm work
  unchanged (pnpm's stricter symlinked layout occasionally needs workarounds).

Commands: `npm ci`, `yarn install --frozen-lockfile`, `pnpm install --frozen-lockfile`,
`bun install --frozen-lockfile`, `gush ci`; "nothing changed" uses `npm install` for npm.
Yarn's lockfile was created by Yarn itself (it can't import npm's v3 lockfile), so its
versions can differ slightly from the others'.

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
gush run build               # run a package.json script (with prebuild/postbuild), or just: gush build
gush run                     # list the scripts
gush x tsc --noEmit          # run a command from node_modules/.bin
gush x cowsay@1.5.0 hi       # or install it once into a cache and run it, like npx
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

## Overrides

`overrides` in package.json work as in npm: replace a package everywhere (`"cookie": "0.7.2"`),
only inside one package's tree (`"debug": { "ms": "2.1.3" }`), only for some versions
(`"send@0.19.0": { "mime": "1.4.1" }`), or reuse the project's own spec (`"qs": "$qs"`). As in
npm, an override that contradicts one of the project's direct dependencies is refused, and the
lockfile keeps each package's declared ranges while the tree uses the overridden versions.

## Proxies, registries and certificates

Gush reads the same settings as npm, from the project's `.npmrc`, then `~/.npmrc`, then the
environment:

| Setting | `.npmrc` | Environment |
|---|---|---|
| HTTPS proxy | `https-proxy` (or `proxy`) | `HTTPS_PROXY` (or `HTTP_PROXY`) |
| HTTP proxy | `proxy` | `HTTP_PROXY` |
| Hosts to reach directly | `noproxy` | `NO_PROXY` |
| Extra trusted CA certificates | `cafile` | `NODE_EXTRA_CA_CERTS` |
| Registry | `registry`, `@scope:registry` | |
| Registry tokens | `//host/:_authToken`, `//host/:_auth` | `${VAR}` expansion |

Proxies are used through HTTP `CONNECT` tunnels, so TLS still runs end to end and
certificates are checked against the real registry. The proxy resolves host names, so
installs work on networks that block outside DNS. Credentials go in the proxy URL
(`http://user:pass@proxy:8080`, percent-encoded). `NO_PROXY` takes host names and domains
(`.corp.example` also matches its subdomains) or `*`. A `cafile` is added to the system's
trusted roots, for proxies that re-sign TLS with a company certificate. Git dependencies use
the same proxy settings.

## Limitations

- Old v1 lockfiles (npm 6) are re-resolved from `package.json` rather than read.
- Proxies must speak plain `http://` (the usual kind); `https://` and SOCKS proxies aren't
  supported yet. `strict-ssl=false` isn't supported: add the proxy's CA with `cafile` instead.
- Tested on macOS (APFS). Linux should work through hard links but is untested. Windows isn't supported.
- Blood's TLS has not been independently audited. Gush checks every download against the hash
  in your lockfile, so a tampered tarball is rejected even if the connection were compromised.

## Development

```sh
blood test --all-reaching   # unit tests
blood check && blood lint
blood build gush.main -o gush
```
