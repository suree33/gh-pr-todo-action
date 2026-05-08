#!/usr/bin/env bash
set -Eeuo pipefail

EXTENSION_REPO="Suree33/gh-pr-todo"

is_true() {
  case "${1,,}" in
    true | 1 | yes | y | on)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

append_extra_args() {
  local extra_args_string="${INPUT_EXTRA_ARGS:-}"
  local -a extra_args=()

  if [[ -n "$extra_args_string" ]]; then
    # Intentionally whitespace-split to avoid evaluating untrusted shell syntax.
    read -r -a extra_args <<< "$extra_args_string"
    args+=("${extra_args[@]}")
  fi
}

build_args() {
  args=(pr)

  if [[ -n "${INPUT_REPOSITORY:-}" ]]; then
    args+=(--repo "$INPUT_REPOSITORY")
  fi

  if [[ -n "${INPUT_GROUP_BY:-}" ]]; then
    args+=(--group-by "$INPUT_GROUP_BY")
  fi

  if is_true "${INPUT_NAME_ONLY:-false}"; then
    args+=(--name-only)
  fi

  if is_true "${INPUT_COUNT:-false}"; then
    args+=(--count)
  fi

  if [[ -n "${INPUT_SEVERITY:-}" ]]; then
    args+=(--severity "$INPUT_SEVERITY")
  fi

  if [[ -n "${INPUT_IGNORE:-}" ]]; then
    args+=(--ignore "$INPUT_IGNORE")
  fi

  if is_true "${INPUT_NO_CI_FAIL:-false}"; then
    args+=(--no-ci-fail)
  fi

  append_extra_args
}

build_count_args() {
  args=(pr)

  if [[ -n "${INPUT_REPOSITORY:-}" ]]; then
    args+=(--repo "$INPUT_REPOSITORY")
  fi

  if [[ -n "${INPUT_GROUP_BY:-}" ]]; then
    args+=(--group-by "$INPUT_GROUP_BY")
  fi

  if [[ -n "${INPUT_SEVERITY:-}" ]]; then
    args+=(--severity "$INPUT_SEVERITY")
  fi

  if [[ -n "${INPUT_IGNORE:-}" ]]; then
    args+=(--ignore "$INPUT_IGNORE")
  fi

  args+=(--count --no-ci-fail)
  append_extra_args
}

extract_count() {
  local output_file="$1"

  awk '
    /^[[:space:]]*[0-9]+[[:space:]]*$/ { count = $1 }
    END {
      if (count != "") {
        print count
      }
    }
  ' "$output_file"
}

write_outputs() {
  local todo_count="$1"
  local exit_code="$2"

  {
    printf 'todo-count=%s\n' "$todo_count"
    printf 'exit-code=%s\n' "$exit_code"
  } >> "$GITHUB_OUTPUT"
}

if [[ -z "${GITHUB_OUTPUT:-}" ]]; then
  GITHUB_OUTPUT="$(mktemp)"
fi

if ! command -v gh >/dev/null 2>&1; then
  echo "The GitHub CLI (gh) must be installed before running this action." >&2
  write_outputs "" "127"
  exit 127
fi

install_args=("$EXTENSION_REPO" --force)

if [[ -n "${INPUT_VERSION:-}" ]]; then
  install_args+=(--pin "$INPUT_VERSION")
fi

gh extension install "${install_args[@]}"

output_file="$(mktemp)"
count_output_file="$(mktemp)"
trap 'rm -f "$output_file" "$count_output_file"' EXIT

build_args

set +e
gh pr-todo "${args[@]}" 2>&1 | tee "$output_file"
exit_code="${PIPESTATUS[0]}"
set -e

todo_count="$(extract_count "$output_file")"

if [[ -z "$todo_count" ]]; then
  build_count_args

  set +e
  gh pr-todo "${args[@]}" > "$count_output_file" 2>&1
  count_exit_code="$?"
  set -e

  if [[ "$count_exit_code" -eq 0 ]]; then
    todo_count="$(extract_count "$count_output_file")"
  fi
fi

write_outputs "$todo_count" "$exit_code"
exit "$exit_code"
