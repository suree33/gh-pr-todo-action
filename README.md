# gh-pr-todo Action

Run [`gh-pr-todo`](https://github.com/Suree33/gh-pr-todo) in GitHub Actions.

This composite action downloads the `gh-pr-todo` binary from GitHub Releases,
runs `gh-pr-todo pr`, and exposes the resulting TODO count and command exit
code as outputs. The binary is cached by default with `actions/cache@v4` to
avoid re-downloading on every run.

## Usage

```yaml
name: PR TODOs

on:
  pull_request:

permissions:
  contents: read
  pull-requests: read

jobs:
  gh-pr-todo:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - id: todo
        uses: Suree33/gh-pr-todo-action@main
        with:
          github-token: ${{ github.token }}

      - name: Show TODO count
        run: echo "TODO count: ${{ steps.todo.outputs.todo-count }}"
```

### Pin the gh-pr-todo Version

Pinning a version gives you reproducible runs and makes caching fully effective.

```yaml
- id: todo
  uses: Suree33/gh-pr-todo-action@main
  with:
    version: v1.1.0
```

### Count Without Failing CI

```yaml
- id: todo
  uses: Suree33/gh-pr-todo-action@main
  with:
    count: true
    no-ci-fail: true

- run: echo "TODO count: ${{ steps.todo.outputs.todo-count }}"
```

### Disable Caching

Force a fresh download every run (e.g. when tracking `latest`).

```yaml
- uses: Suree33/gh-pr-todo-action@main
  with:
    version: v1.1.0
    cache: false
```

### Filter Results

```yaml
- uses: Suree33/gh-pr-todo-action@main
  with:
    repository: Suree33/gh-pr-todo
    group-by: file
    severity: high
    ignore: docs/**
    extra-args: --verbose
```

## Inputs

- **`github-token`** — GitHub token used by the GitHub CLI. Defaults to `${{ github.token }}`.
- **`version`** — `gh-pr-todo` release tag to download (e.g. `v1.1.0`). Leave empty for latest. Caching is most effective when pinned.
- **`cache`** — Cache the binary with `actions/cache@v4`. Recommended to pin a version for optimal cache hits. Default: `true`.
- **`repository`** — Repository to scan in `OWNER/REPO` format. Defaults to the workflow repository.
- **`group-by`** — Optional grouping passed to `--group-by`.
- **`name-only`** — Pass `--name-only`. Default: `false`.
- **`count`** — Pass `--count`. Default: `false`.
- **`severity`** — Optional severity filter passed to `--severity`.
- **`ignore`** — Optional ignore pattern passed to `--ignore`.
- **`no-ci-fail`** — Pass `--no-ci-fail`. Default: `false`.
- **`extra-args`** — Additional whitespace-separated arguments passed to `gh-pr-todo`.

## Outputs

- **`todo-count`** — Number of TODOs reported by `gh-pr-todo` when available.
- **`exit-code`** — Exit code returned by the primary `gh-pr-todo` invocation.

## Caching

When `cache` is `true` (default) and a `version` is pinned, the binary is
restored from GitHub Actions cache. This saves ~25 MB download per run.

When `version` is left empty (latest), the cache key includes `latest` as a
literal — it will serve the cached binary until GitHub evicts it (~7 days of no
access). For always-fresh latest, set `cache: false` or pin a version.
