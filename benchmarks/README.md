# Benchmarks

npm, pnpm, Yarn 1, Bun and Gush install the same project, each from its own lockfile, with
install scripts skipped:

- **cold**: empty cache, no `node_modules`
- **warm**: cache kept, `node_modules` removed (best of 3)
- **no-op**: nothing changed (best of 3)

The projects are listed in [`projects.txt`](projects.txt), one package.json URL per line.

## On GitHub Actions

Any push that changes this folder runs the benchmark on Linux x64 and arm64, on whatever branch
it was pushed to. The tables land in the run's summary (Actions → Benchmark). To benchmark
another project, or to include macOS, run the workflow by hand (Actions → Benchmark → Run
workflow) and give it a package.json URL.

## Locally

Needs npm, pnpm, Yarn 1, Bun and python3 on `PATH`, and a built Gush:

```bash
blood build gush.main -o ./gush-bin
```

```bash
bash benchmarks/bench.sh ./gush-bin
```

```bash
bash benchmarks/bench.sh ./gush-bin https://raw.githubusercontent.com/OWNER/REPO/COMMIT/package.json
```

Cold numbers depend on the network; compare tools within one run, not across machines.
