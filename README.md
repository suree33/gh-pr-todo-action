# gh-pr-todo Action

Run [`gh-pr-todo`](https://github.com/Suree33/gh-pr-todo) in GitHub Actions.

This composite action installs `gh-pr-todo` as a GitHub CLI extension with
`gh extension install`, runs `gh pr-todo pr`, and exposes the resulting TODO
count and command exit code as outputs.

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

| Input | Description | Default |
| --- | --- | --- |
| `github-token` | GitHub token used by the GitHub CLI. | `${{ github.token }}` |
| `version` | `gh-pr-todo` release tag or commit ref to install with `gh extension install --pin`. | Latest |
| `repository` | Repository to scan in `OWNER/REPO` format. | Workflow repository |
| `group-by` | Optional grouping passed to `--group-by`. | Empty |
| `name-only` | Pass `--name-only`. | `false` |
| `count` | Pass `--count`. | `false` |
| `severity` | Optional severity filter passed to `--severity`. | Empty |
| `ignore` | Optional ignore pattern passed to `--ignore`. | Empty |
| `no-ci-fail` | Pass `--no-ci-fail`. | `false` |
| `extra-args` | Additional whitespace-separated arguments passed to `gh-pr-todo`. | Empty |

## Outputs

| Output | Description |
| --- | --- |
| `todo-count` | Number of TODOs reported by `gh-pr-todo` when available. |
| `exit-code` | Exit code returned by the primary `gh-pr-todo` invocation. |
