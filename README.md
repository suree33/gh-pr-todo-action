# gh-pr-todo Action

[![CI](https://github.com/Suree33/gh-pr-todo-action/actions/workflows/ci.yml/badge.svg)](https://github.com/Suree33/gh-pr-todo-action/actions/workflows/ci.yml)

Run [`gh-pr-todo`](https://github.com/Suree33/gh-pr-todo) against a pull request in GitHub Actions. The action downloads the release binary for the current runner, verifies its GitHub-provided SHA-256 digest, caches it by resolved version and platform, and exposes the TODO count and command exit code.

When the resolved `gh-pr-todo` release is v1.3.0 or newer and `extra-args` does not already include `--json-file`, the action performs one scan in the requested output mode and passes `--json-file` so the same invocation also writes the structured TODO count. Older pinned releases remain supported through the previous compatibility path, which can require a second count-only scan. If `extra-args` supplies `--json-file`, the action leaves that report path under the CLI's ownership and uses the same compatibility path so report write failures keep the CLI's original output and exit behavior.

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
          version: v1.3.0
          no-ci-fail: true

      - name: Show TODO count
        run: echo "TODO count: ${{ steps.todo.outputs.todo-count }}"
```

On `pull_request` workflows, the action automatically uses `github.event.pull_request.number` and `github.repository`. No checkout step is required.

Use a fixed `gh-pr-todo` version for reproducible results. Reference the action itself through a floating tag, or pin it when you need an exact copy:

- `@v1` follows the latest 1.x release.
- `@v1.1` follows patch releases of 1.1 only.
- `@v1.1.0` or a full commit SHA stays fixed.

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

Leave `version` empty to resolve the latest `gh-pr-todo` release:

```yaml
- uses: Suree33/gh-pr-todo-action@v1
```

The resolved release tag is included in the cache key, so a newly published release does not reuse an older `latest` binary. Pinning a version is still recommended for reproducibility.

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
- **`version`** — `gh-pr-todo` release tag, such as `v1.3.0`. Empty means latest.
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

## Integrity and Platform Support

Every downloaded or restored binary is checked against the SHA-256 digest returned by the GitHub Releases API. A cached binary with the wrong digest is discarded and downloaded again. Execution fails if the release has no valid digest or verification fails.

Tested GitHub-hosted runners:

- `ubuntu-latest`
- `macos-latest`
- `windows-latest`

Matching release assets are also supported on self-hosted Linux (`amd64`, `arm64`, `arm`, `386`), macOS (`amd64`, `arm64`), and Windows (`amd64`, `arm64`, `386`) runners.

The runner must provide Bash, GitHub CLI, curl, and either `sha256sum` or `shasum`. These are available on the tested GitHub-hosted runners.

## License

[MIT](LICENSE)
