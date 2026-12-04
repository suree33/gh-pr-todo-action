# gh-pr-todo Action

[![CI](https://github.com/Suree33/gh-pr-todo-action/actions/workflows/ci.yml/badge.svg)](https://github.com/Suree33/gh-pr-todo-action/actions/workflows/ci.yml)

Run [`gh-pr-todo`](https://github.com/Suree33/gh-pr-todo) against a pull request in GitHub Actions. The action downloads the release binary for the current runner, verifies its GitHub-provided SHA-256 digest, caches it by resolved version and platform, and exposes the TODO count and command exit code.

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
      - id: todo
        uses: Suree33/gh-pr-todo-action@v1
        with:
          no-ci-fail: true

      - name: Show TODO count
        run: echo "TODO count: ${{ steps.todo.outputs.todo-count }}"
```

On `pull_request` workflows, the action automatically uses `github.event.pull_request.number` and `github.repository`. No checkout step is required.

Use a fixed `gh-pr-todo` version for reproducible results.

## Version Selection

`version` accepts a release line, an exact release, or `latest`:

| Value           | Resolves to                                     |
| --------------- | ----------------------------------------------- |
| empty, `latest` | newest `gh-pr-todo` release, whichever major    |
| `v2`            | highest stable `v2.*.*` release                 |
| `v1`            | highest stable `v1.*.*` release                 |
| `v1.3`          | highest stable `v1.3.*` release                 |
| `v1.3.0`        | that exact release                              |

Ranges are opt-in pins: `version: v2` stays on the `gh-pr-todo` 2.x line while picking up patches, so a future `gh-pr-todo` 3.0.0 will not reach it. Ranges only consider published releases, skip drafts and prereleases, and compare versions numerically: `v1.10.0` is newer than `v1.9.0`. The resolved exact tag is exposed as the `version` output and used as the cache key, so a new patch release in the range downloads a new binary instead of reusing the old one.

`gh-pr-todo` 2.0.0 stopped reading the PR head revision's config by default, so a pull request can no longer loosen the checks that apply to it. `version: v2` keeps the action on that line; pass `extra-args: --use-head-config` if you want head config to win again.

The `gh-pr-todo` 1.x line still reads head config and rejects `--use-head-config` (`unknown flag`), so only pin it deliberately:

```yaml
- uses: Suree33/gh-pr-todo-action@v1
  with:
    version: v1
```

Pin an exact tag when you want identical tool behavior over time:

```yaml
- uses: Suree33/gh-pr-todo-action@v1
  with:
    version: v2.0.0
```

## Other Events and Repositories

Provide a PR number, URL, or branch when the event does not contain a pull request:

```yaml
- id: todo
  uses: Suree33/gh-pr-todo-action@v1
  with:
    repository: Suree33/gh-pr-todo
    pr-number: "147"
    version: v1.3.0
```

## Count Without Failing CI

```yaml
- id: todo
  uses: Suree33/gh-pr-todo-action@v1
  with:
    version: v1.3.0
    count: true
    no-ci-fail: true

- run: echo "TODO count: ${{ steps.todo.outputs.todo-count }}"
```

## Configure Severity and Ignored Types

Severity values are `notice`, `warning`, and `error`. The value uses the `LEVEL=TYPE[,TYPE...]` format accepted by `gh-pr-todo`.

```yaml
- uses: Suree33/gh-pr-todo-action@v1
  with:
    version: v1.3.0
    group-by: file
    severity: error=FIXME,BUG
    ignore: NOTE,HACK
```

`ignore` accepts marker types, not file globs.

## Track the Latest Release

Leaving `version` empty resolves the newest `gh-pr-todo` release, whichever major it belongs to. `version: latest` is the explicit spelling:

```yaml
- uses: Suree33/gh-pr-todo-action@v1
  with:
    version: latest
```

The resolved tag is part of the cache key, so a newly published release does not reuse an older binary, but the `gh-pr-todo` major can change under you — pin a range such as `v2` or an exact tag when that matters.

## Disable Caching

```yaml
- uses: Suree33/gh-pr-todo-action@v1
  with:
    version: v1.3.0
    cache: false
```

## Inputs

- **`github-token`** — Token used by GitHub CLI. Defaults to `${{ github.token }}`.
- **`pr-number`** — Pull request number, URL, or branch. Defaults to the `pull_request` event number.
- **`version`** — `gh-pr-todo` release to download: an exact tag such as `v2.0.0`, a major range such as `v2`, a minor range such as `v2.0`, or `latest`. Empty means the latest release.
- **`cache`** — Cache the verified binary by resolved version and platform. Default: `true`.
- **`repository`** — Target repository in `OWNER/REPO` format. Defaults to the workflow repository.
- **`group-by`** — Group results by `file` or `type`.
- **`name-only`** — Pass `--name-only`. Default: `false`.
- **`count`** — Pass `--count`. Default: `false`.
- **`severity`** — Severity assignment such as `error=FIXME,BUG`.
- **`ignore`** — Comma-separated marker types such as `NOTE,HACK`.
- **`no-ci-fail`** — Pass `--no-ci-fail`. Default: `false`.
- **`extra-args`** — Additional whitespace-separated arguments. Shell quoting inside this string is not interpreted.

With `gh-pr-todo` v2.0.0 or newer, pass `extra-args: --use-head-config` to let the PR head revision's remote config take precedence over the base revision's; by default head config is ignored so a PR cannot loosen its own checks.

## Outputs

- **`todo-count`** — Number of TODOs reported by `gh-pr-todo` when available.
- **`exit-code`** — Exit code from the primary invocation.
- **`version`** — Resolved `gh-pr-todo` release tag.

## How todo-count is computed

On `gh-pr-todo` v1.3.0 and newer, the action adds `--json-file` to its one scan, so the same run prints the output mode you chose and writes a report that `todo-count` is read from. Older releases have no `--json-file`: with `count: true` and `name-only: false`, the scan's own output is the count; otherwise the action runs a second, count-only scan. Either way, the output counts only if it is a single whole number. If `extra-args` already passes `--json-file`, that report is yours: the action reads `todo-count` from it when the scan creates it, and otherwise counts the way it does on older releases.

## Integrity and Platform Support

Every downloaded or restored binary is checked against the SHA-256 digest returned by the GitHub Releases API. A cached binary with the wrong digest is discarded and downloaded again. Execution fails if the release has no valid digest or verification fails.

Tested GitHub-hosted runners:

- `ubuntu-latest`
- `windows-latest`
- `macos-latest`

Matching release assets are also supported on self-hosted Linux (`amd64`, `arm64`, `arm`, `386`), macOS (`amd64`, `arm64`), and Windows (`amd64`, `arm64`, `386`) runners.

The runner must provide Bash, GitHub CLI, curl, and either `sha256sum` or `shasum`. These are available on the tested GitHub-hosted runners.

## Development

The tests use [bats-core](https://github.com/bats-core/bats-core), vendored as git submodules under `tests/lib`. Fetch them once:

```sh
git submodule update --init
```

Run the suite:

```sh
tests/lib/bats-core/bin/bats tests
```

macOS runners ship Bash 3.2, so CI also runs the suite under it. To do the same locally:

```sh
docker build -t bats-bash-3.2 tests/bash-3.2
docker run --rm -v "$PWD:/src:ro" bats-bash-3.2
```

The tests never touch the network. `tests/test_helper.bash` puts `tests/fakes` first on `PATH`: `gh` serves `tests/fixtures/releases-page-*.json` through the caller's own `--jq` filter, `curl` "downloads" `$FAKE_RELEASE_ASSET`, `uname` reports `$FAKE_UNAME_S` and `$FAKE_UNAME_M`, and `gh-pr-todo` logs its arguments to `$FAKE_LOG` and reports `$FAKE_TODOS` findings. Other `FAKE_*` variables make a fake fail or behave like a particular release; each fake's header comment lists the ones it reads.

CI lints with these commands (shfmt reads its settings from `.editorconfig`; zizmor reads `GH_TOKEN` for its online audits):

```sh
shellcheck scripts/*.sh tests/*.bash tests/*.bats tests/fakes/*
shfmt --diff .
actionlint -ignore 'specifying action "\$/" in invalid format'
zizmor .
```

Workflow actions are locked in `.github/workflows/actions.lock`; after changing a `uses:` line, run [`gh actions-lock`](https://github.com/github/gh-actions-lock) to update it.

Dependabot opens `actions/cache` updates as their own PR, because that pin in `action.yml` ships to users. Before merging one, retitle it `fix(deps): ...` so release-please releases it, and run `gh actions-lock` if the PR did not update the `actions/cache` entry in the lockfile.

## License

[MIT](LICENSE)
