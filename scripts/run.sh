#!/usr/bin/env bash
set -Eeuo pipefail

REPO="Suree33/gh-pr-todo"
RELEASES_URL="https://github.com/${REPO}/releases/download"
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

supports_json_file_output() {
  local version="$1"
  local major minor

  if [[ ! "$version" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    return 1
  fi

  major=$((10#${BASH_REMATCH[1]}))
  minor=$((10#${BASH_REMATCH[2]}))

  ((major > 1 || (major == 1 && minor >= 3)))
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

build_count_args() {
  args=("$INPUT_PR_NUMBER")
  append_target_args
  append_filter_args
  args+=(--count --no-ci-fail)
  append_extra_args
}

extract_json_file_arg() {
  local value=""
  local present=false
  local expect_json_value=false
  local skip_flag_value=false
  local arg

  for arg in "${args[@]}"; do
    if [[ "$expect_json_value" == true ]]; then
      value="$arg"
      expect_json_value=false
      continue
    fi
    if [[ "$skip_flag_value" == true ]]; then
      skip_flag_value=false
      continue
    fi
    if [[ "$arg" == -- ]]; then
      break
    fi
    case "$arg" in
      --json-file)
        present=true
        expect_json_value=true
        value=""
        ;;
      --json-file=*)
        present=true
        expect_json_value=false
        value="${arg#*=}"
        ;;
      --repo | --group-by | --severity | --ignore | --ignore-path | -R)
        skip_flag_value=true
        ;;
    esac
  done

  [[ "$present" == true ]] || return 1
  printf '%s' "$value"
}

insert_json_file_args() {
  local json_file="$1"
  local -a args_with_json_file=()
  local inserted=false
  local arg

  for arg in "${args[@]}"; do
    if [[ "$inserted" == false && "$arg" == -- ]]; then
      args_with_json_file+=(--json-file "$json_file")
      inserted=true
    fi
    args_with_json_file+=("$arg")
  done

  if [[ "$inserted" == false ]]; then
    args_with_json_file+=(--json-file "$json_file")
  fi
  args=("${args_with_json_file[@]}")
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

extract_json_count() {
  local json_file="$1"

  [[ -f "$json_file" ]] || return 0
  awk '
    $1 == "\"count\":" && $2 ~ /^[0-9]+,$/ {
      value = $2
      sub(/,$/, "", value)
      print value
      exit
    }
  ' <"$json_file" 2>/dev/null || true
}

write_outputs() {
  local todo_count="$1"
  local exit_code="$2"

  {
    printf 'todo-count=%s\n' "$todo_count"
    printf 'exit-code=%s\n' "$exit_code"
  } >>"$GITHUB_OUTPUT"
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

use_json_file=false
if supports_json_file_output "$RESOLVED_VERSION"; then
  use_json_file=true
fi

build_args
json_output_file=""
requested_json_file=""
has_requested_json_file=false
if [[ "$use_json_file" == true ]]; then
  json_output_file="$(mktemp)"
  temporary_paths+=("$json_output_file")
  if requested_json_file="$(extract_json_file_arg)"; then
    has_requested_json_file=true
  fi
  if [[ "$has_requested_json_file" == false || -n "$requested_json_file" ]]; then
    insert_json_file_args "$json_output_file"
  fi
fi

set +e
"$binary" "${args[@]}" 2>&1 | tee "$output_file"
exit_code="${PIPESTATUS[0]}"
action_exit_code="$exit_code"
set -e

if [[ "$use_json_file" == true && "$has_requested_json_file" == true && -n "$requested_json_file" && -s "$json_output_file" ]]; then
  if ! cat "$json_output_file" >"$requested_json_file"; then
    action_exit_code=1
  fi
fi

if [[ "$use_json_file" == true ]]; then
  todo_count="$(extract_json_count "$json_output_file")"
else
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
fi

write_outputs "$todo_count" "$exit_code"
exit "$action_exit_code"
