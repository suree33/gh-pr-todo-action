#!/usr/bin/env bash
set -Eeuo pipefail

REPO="Suree33/gh-pr-todo"
RELEASES_URL="https://github.com/${REPO}/releases/download"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
temporary_paths=()

# Invoked by the EXIT trap below.
# shellcheck disable=SC2317,SC2329
cleanup() {
  local path
  for path in "${temporary_paths[@]}"; do
    rm -rf "$path"
  done
}
trap cleanup EXIT

fail() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

is_true() {
  case "$1" in
    true | TRUE | True | 1 | yes | YES | Yes | y | Y | on | ON | On) return 0 ;;
    *) return 1 ;;
  esac
}

parse_go_bool() {
  case "$1" in
    1 | t | T | TRUE | true | True) printf 'true\n' ;;
    0 | f | F | FALSE | false | False) printf 'false\n' ;;
    *) return 1 ;;
  esac
}

canonical_group_by() {
  case "$1" in
    [fF][iI][lL][eE]) printf 'file\n' ;;
    [tT][yY][pP][eE]) printf 'type\n' ;;
    *) return 1 ;;
  esac
}

supports_json_output() {
  local version="$1"
  local major minor

  if [[ ! "$version" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    return 1
  fi

  major=$((10#${BASH_REMATCH[1]}))
  minor=$((10#${BASH_REMATCH[2]}))
  ((major > 1 || (major == 1 && minor >= 2)))
}

json_renderer_available() {
  command -v perl >/dev/null 2>&1 && perl -MJSON::PP -e1 >/dev/null 2>&1
}

sha256_file() {
  local path="$1"
  local hash_output

  if command -v sha256sum >/dev/null 2>&1; then
    hash_output="$(sha256sum "$path")"
  elif command -v shasum >/dev/null 2>&1; then
    hash_output="$(shasum -a 256 "$path")"
  else
    fail "sha256sum or shasum is required"
  fi

  if [[ "$hash_output" =~ ([0-9a-fA-F]{64}) ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
    return
  fi

  fail "could not parse SHA-256 output"
}

verify_binary() {
  local path="$1"
  local expected="${EXPECTED_DIGEST#sha256:}"
  local actual

  actual="$(sha256_file "$path")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'SHA-256 mismatch for %s\nExpected: %s\nActual:   %s\n' "$path" "$expected" "$actual" >&2
    return 1
  fi
}

download_binary() {
  local dest="$1"
  local download_path="${dest}.download.$$"
  local url="${RELEASES_URL}/${RESOLVED_VERSION}/${RESOLVED_ASSET}"

  temporary_paths+=("$download_path")
  printf 'Downloading gh-pr-todo %s (%s)...\n' "$RESOLVED_VERSION" "$RESOLVED_PLATFORM" >&2
  curl --proto '=https' --tlsv1.2 --silent --show-error --location --fail --output "$download_path" "$url" || fail "failed to download ${url}"
  verify_binary "$download_path" || fail "downloaded binary failed integrity verification"
  chmod +x "$download_path"
  mv "$download_path" "$dest"
}

prepare_binary() {
  local binary_name=gh-pr-todo
  local cache_path

  if [[ "$RESOLVED_PLATFORM" == windows-* ]]; then
    binary_name=gh-pr-todo.exe
  fi

  if is_true "${INPUT_CACHE:-true}"; then
    cache_path="${CACHE_PATH:-${RUNNER_TEMP:-/tmp}/gh-pr-todo/${RESOLVED_VERSION}/${RESOLVED_PLATFORM}}"
    mkdir -p "$cache_path"
    binary="${cache_path}/${binary_name}"

    if [[ -f "$binary" ]]; then
      if verify_binary "$binary"; then
        chmod +x "$binary"
        printf 'Using verified cached gh-pr-todo %s (%s)\n' "$RESOLVED_VERSION" "$RESOLVED_PLATFORM" >&2
        return
      fi
      printf 'Discarding cached binary with an invalid digest\n' >&2
      rm -f "$binary"
    fi

    download_binary "$binary"
    return
  fi

  cache_path="$(mktemp -d)"
  temporary_paths+=("$cache_path")
  binary="${cache_path}/${binary_name}"
  download_binary "$binary"
}

append_target_args() {
  if [[ -n "${INPUT_REPOSITORY:-}" ]]; then
    args+=(--repo "$INPUT_REPOSITORY")
  fi
  if [[ -n "${INPUT_GROUP_BY:-}" ]]; then
    args+=(--group-by "$INPUT_GROUP_BY")
  fi
}

append_filter_args() {
  if [[ -n "${INPUT_SEVERITY:-}" ]]; then
    args+=(--severity "$INPUT_SEVERITY")
  fi
  if [[ -n "${INPUT_IGNORE:-}" ]]; then
    args+=(--ignore "$INPUT_IGNORE")
  fi
}

append_extra_args() {
  local extra_args_string="${INPUT_EXTRA_ARGS:-}"
  local -a extra_args=()

  if [[ -n "$extra_args_string" ]]; then
    read -r -a extra_args <<<"$extra_args_string"
    args+=("${extra_args[@]}")
  fi
}

set_bool_output_flag() {
  local flag="$1"
  local value="$2"
  local parsed

  if ! parsed="$(parse_go_bool "$value")"; then
    return 1
  fi

  case "$flag" in
    name-only) want_name_only="$parsed" ;;
    count) want_count="$parsed" ;;
    json) want_json="$parsed" ;;
  esac
}

append_extra_args_for_json_scan() {
  local extra_args_string="${INPUT_EXTRA_ARGS:-}"
  local -a extra_args=()
  local index token value parsed_group_by
  local after_double_dash=false

  if [[ -z "$extra_args_string" ]]; then
    return
  fi

  read -r -a extra_args <<<"$extra_args_string"
  for ((index = 0; index < ${#extra_args[@]}; index += 1)); do
    token="${extra_args[index]}"
    if [[ "$after_double_dash" == true ]]; then
      args+=("$token")
      continue
    fi

    case "$token" in
      --)
        if [[ "$json_scan_flag_inserted" == false ]]; then
          args+=(--json)
          json_scan_flag_inserted=true
        fi
        after_double_dash=true
        args+=("$token")
        ;;
      --group-by)
        args+=("$token")
        if ((index + 1 < ${#extra_args[@]})); then
          ((index += 1))
          value="${extra_args[index]}"
          args+=("$value")
          if parsed_group_by="$(canonical_group_by "$value")"; then
            scan_group_by="$parsed_group_by"
          fi
        fi
        ;;
      --group-by=*)
        args+=("$token")
        value="${token#*=}"
        if parsed_group_by="$(canonical_group_by "$value")"; then
          scan_group_by="$parsed_group_by"
        fi
        ;;
      --name-only)
        want_name_only=true
        ;;
      --name-only=*)
        value="${token#*=}"
        if ! set_bool_output_flag name-only "$value"; then
          args+=("$token")
        fi
        ;;
      --count | -c)
        want_count=true
        ;;
      --count=*)
        value="${token#*=}"
        if ! set_bool_output_flag count "$value"; then
          args+=("$token")
        fi
        ;;
      -c=*)
        value="${token#*=}"
        if ! set_bool_output_flag count "$value"; then
          args+=("$token")
        fi
        ;;
      --json)
        want_json=true
        ;;
      --json=*)
        value="${token#*=}"
        if ! set_bool_output_flag json "$value"; then
          args+=("$token")
        fi
        ;;
      *)
        args+=("$token")
        ;;
    esac
  done
}

initialize_output_mode() {
  local parsed_group_by

  want_name_only=false
  want_count=false
  want_json=false
  scan_group_by=""

  if parsed_group_by="$(canonical_group_by "${INPUT_GROUP_BY:-}")"; then
    scan_group_by="$parsed_group_by"
  fi
  if is_true "${INPUT_NAME_ONLY:-false}"; then
    want_name_only=true
  fi
  if is_true "${INPUT_COUNT:-false}"; then
    want_count=true
  fi
}

select_output_mode() {
  if [[ "$want_name_only" == true ]]; then
    output_mode=name-only
  elif [[ "$want_count" == true ]]; then
    output_mode=count
  elif [[ "$want_json" == true ]]; then
    output_mode=json
  else
    output_mode=default
  fi
}

build_args() {
  args=("$INPUT_PR_NUMBER")
  append_target_args

  if is_true "${INPUT_NAME_ONLY:-false}"; then
    args+=(--name-only)
  fi
  if is_true "${INPUT_COUNT:-false}"; then
    args+=(--count)
  fi

  append_filter_args

  if is_true "${INPUT_NO_CI_FAIL:-false}"; then
    args+=(--no-ci-fail)
  fi

  append_extra_args
}

build_json_scan_args() {
  initialize_output_mode

  args=("$INPUT_PR_NUMBER")
  append_target_args
  append_filter_args

  if is_true "${INPUT_NO_CI_FAIL:-false}"; then
    args+=(--no-ci-fail)
  fi

  json_scan_flag_inserted=false
  append_extra_args_for_json_scan
  if [[ "$json_scan_flag_inserted" == false ]]; then
    args+=(--json)
  fi
  select_output_mode
}

build_count_args() {
  args=("$INPUT_PR_NUMBER")
  append_target_args
  append_filter_args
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
  } >>"$GITHUB_OUTPUT"
}

github_actions_enabled() {
  case "${GITHUB_ACTIONS:-}" in
    1 | t | T | TRUE | true | True) return 0 ;;
    *) return 1 ;;
  esac
}

run_legacy_scan() {
  build_args
  set +e
  "$binary" "${args[@]}" 2>&1 | tee "$output_file"
  exit_code="${PIPESTATUS[0]}"
  set -e

  todo_count="$(extract_count "$output_file")"
  if [[ -z "$todo_count" ]]; then
    build_count_args
    set +e
    "$binary" "${args[@]}" >"$count_output_file" 2>&1
    count_exit_code="$?"
    set -e

    if [[ "$count_exit_code" -eq 0 ]]; then
      todo_count="$(extract_count "$count_output_file")"
    fi
  fi
}

run_json_scan() {
  local renderer_error_file rendered_output_file renderer_count_file stderr_file
  local github_actions=false

  renderer_error_file="$(mktemp)"
  rendered_output_file="$(mktemp)"
  renderer_count_file="$(mktemp)"
  stderr_file="$(mktemp)"
  temporary_paths+=("$renderer_error_file" "$rendered_output_file" "$renderer_count_file" "$stderr_file")

  build_json_scan_args
  set +e
  "$binary" "${args[@]}" >"$output_file" 2>"$stderr_file"
  exit_code="$?"
  set -e

  if github_actions_enabled; then
    github_actions=true
  fi

  if perl "$SCRIPT_DIR/render.pl" "$output_mode" "$scan_group_by" "$github_actions" "$renderer_count_file" "$output_file" >"$rendered_output_file" 2>"$renderer_error_file"; then
    cat "$stderr_file"
    cat "$rendered_output_file"
    todo_count="$(cat "$renderer_count_file")"
  else
    cat "$output_file"
    cat "$stderr_file"
  fi
}

if [[ -z "${GITHUB_OUTPUT:-}" ]]; then
  fail "GITHUB_OUTPUT is not set"
fi
if [[ -z "${INPUT_PR_NUMBER:-}" ]]; then
  fail "PR number, URL, or branch is required"
fi
if [[ -z "${RESOLVED_VERSION:-}" || -z "${RESOLVED_PLATFORM:-}" || -z "${RESOLVED_ASSET:-}" ]]; then
  fail "release metadata is incomplete; run scripts/resolve.sh first"
fi
if [[ ! "${EXPECTED_DIGEST:-}" =~ ^sha256:[0-9a-fA-F]{64}$ ]]; then
  fail "EXPECTED_DIGEST must be a SHA-256 digest"
fi

prepare_binary

output_file="$(mktemp)"
count_output_file="$(mktemp)"
temporary_paths+=("$output_file" "$count_output_file")

exit_code=0
todo_count=""
count_exit_code=0
use_json_scan=false
if supports_json_output "$RESOLVED_VERSION" && json_renderer_available; then
  use_json_scan=true
fi

if [[ "$use_json_scan" == true ]]; then
  run_json_scan
else
  run_legacy_scan
fi

write_outputs "$todo_count" "$exit_code"
exit "$exit_code"
