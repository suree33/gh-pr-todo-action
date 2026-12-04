#!/usr/bin/env bash
# Install the resolved gh-pr-todo release, run it with the action's inputs, and
# write the todo-count and exit-code outputs. Exits with the CLI's exit code.
#
# The binary is verified against EXPECTED_DIGEST before every use, whether it
# was downloaded or restored from the cache at CACHE_PATH (empty: no cache).
set -Eeuo pipefail
# shellcheck source=scripts/lib.sh
source "${BASH_SOURCE[0]%/*}/lib.sh"

sha256_of() {
  local hash
  if command -v sha256sum >/dev/null 2>&1; then
    hash="$(sha256sum "$1")"
  elif command -v shasum >/dev/null 2>&1; then
    hash="$(shasum -a 256 "$1")"
  else
    fail "sha256sum or shasum is required"
  fi
  # Not just the first field: GNU sha256sum prefixes the line with a backslash
  # when the path contains one, as Windows paths like D:\a\_temp do.
  [[ "$hash" =~ ([0-9a-fA-F]{64}) ]] || fail "could not parse SHA-256 output"
  printf '%s\n' "${BASH_REMATCH[1]}"
}

verify_binary() {
  local expected="${EXPECTED_DIGEST#sha256:}" actual
  actual="$(sha256_of "$1")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'SHA-256 mismatch for %s\nExpected: %s\nActual:   %s\n' "$1" "$expected" "$actual" >&2
    return 1
  fi
}

# Set binary to a verified gh-pr-todo, reusing the cached one when it matches.
install_binary() {
  local dir="${CACHE_PATH:-$work}" name=gh-pr-todo
  local url="https://github.com/${REPO}/releases/download/${RESOLVED_VERSION}/${RESOLVED_ASSET}"

  [[ "$RESOLVED_PLATFORM" != windows-* ]] || name=gh-pr-todo.exe
  binary="${dir}/${name}"
  mkdir -p "$dir"

  if [[ -f "$binary" ]]; then
    if verify_binary "$binary"; then
      chmod +x "$binary"
      printf 'Using verified cached gh-pr-todo %s (%s)\n' "$RESOLVED_VERSION" "$RESOLVED_PLATFORM" >&2
      return
    fi
    printf 'Discarding cached binary with an invalid digest\n' >&2
    rm -f "$binary"
  fi

  printf 'Downloading gh-pr-todo %s (%s)...\n' "$RESOLVED_VERSION" "$RESOLVED_PLATFORM" >&2
  curl --proto '=https' --tlsv1.2 --silent --show-error --location --fail \
    --output "$work/download" "$url" || fail "failed to download ${url}"
  verify_binary "$work/download" || fail "downloaded binary failed integrity verification"
  chmod +x "$work/download"
  mv "$work/download" "$binary"
}

add_value_flag() {
  [[ -z "$2" ]] || args+=("$1" "$2")
}

add_bool_flag() {
  ! is_true "$2" || args+=("$1")
}

append_extra_args() {
  local extra_args=()
  read -r -d '' -a extra_args <<<"${INPUT_EXTRA_ARGS:-}" || true
  args+=(${extra_args[@]+"${extra_args[@]}"})
}

# Set args to the CLI argv: "scan" is the user's scan; "count" is the
# count-only scan that releases without --json-file need for todo-count.
build_args() {
  args=("$INPUT_PR_NUMBER")
  add_value_flag --repo "${INPUT_REPOSITORY:-}"
  add_value_flag --group-by "${INPUT_GROUP_BY:-}"
  if [[ "$1" == scan ]]; then
    add_bool_flag --name-only "${INPUT_NAME_ONLY:-}"
    add_bool_flag --count "${INPUT_COUNT:-}"
  fi
  add_value_flag --severity "${INPUT_SEVERITY:-}"
  add_value_flag --ignore "${INPUT_IGNORE:-}"
  if [[ "$1" == scan ]]; then
    add_bool_flag --no-ci-fail "${INPUT_NO_CI_FAIL:-}"
  else
    args+=(--count --no-ci-fail)
  fi
  append_extra_args
}

# gh-pr-todo v1.3.0 added --json-file.
supports_json_file() {
  [[ "$RESOLVED_VERSION" =~ $TAG_PATTERN ]] || return 1
  ((BASH_REMATCH[1] > 1 || (BASH_REMATCH[1] == 1 && BASH_REMATCH[2] >= 3)))
}

# CLI flags whose value is the next argument (gh-pr-todo's pflag set),
# including -R at the end of a shorthand cluster such as -cR.
takes_value() {
  case "$1" in
    --repo | --group-by | --severity | --ignore | --ignore-path) return 0 ;;
  esac
  [[ "$1" =~ ^-[ch]*R$ ]]
}

# Walk args the way the CLI's flag parser does, up to a -- terminator, and set:
#   report_index    where our --json-file report flag must go: before the --,
#                   before a trailing flag still missing its value (so the CLI
#                   reports that flag), or at the end
#   user_json_file  true if the user passed --json-file, with user_report its
#                   path
read_args() {
  local arg pending=""
  report_index=0 user_json_file=false user_report=""

  for arg in "${args[@]}"; do
    if [[ -n "$pending" ]]; then
      [[ "$pending" != --json-file ]] || user_report="$arg"
      pending=""
    elif [[ "$arg" == -- ]]; then
      break
    elif [[ "$arg" == --json-file=* ]]; then
      user_json_file=true user_report="${arg#*=}"
    elif [[ "$arg" == --json-file ]]; then
      user_json_file=true pending="$arg"
    elif takes_value "$arg"; then
      pending="$arg"
    fi
    report_index=$((report_index + 1))
  done
  [[ -z "$pending" ]] || report_index=$((report_index - 1))
}

# The "count" key of the CLI's JSON report, in any layout. Quotes inside a
# JSON string are escaped (\"), so finding text never matches "count":.
json_count() {
  local json re='"count"[[:space:]]*:[[:space:]]*([0-9]+)'
  json="$(cat "$1" 2>/dev/null)" || return 0
  if [[ "$json" =~ $re ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
}

[[ -n "${INPUT_PR_NUMBER:-}" ]] || fail "PR number, URL, or branch is required"

# Under RUNNER_TEMP, which the runner empties after the job, so an early exit
# needs no trap to clean up.
work="$(mktemp -d "${RUNNER_TEMP}/gh-pr-todo.XXXXXX")"
install_binary

build_args scan
read_args
report="" own_report=false
if supports_json_file; then
  if [[ "$user_json_file" == false ]]; then
    report="$work/report.json" own_report=true
    args=("${args[@]:0:report_index}" --json-file "$report" "${args[@]:report_index}")
  elif [[ -n "$user_report" && ! -e "$user_report" ]]; then
    # The user's report counts only if this scan creates it: a file that was
    # already there is stale when the scan fails.
    report="$user_report"
  fi
fi

# With count on and name-only (which takes precedence) off, the scan's stdout
# is the count itself.
count_on_stdout=false
if [[ "$own_report" == false ]] && is_true "${INPUT_COUNT:-}" && ! is_true "${INPUT_NAME_ONLY:-}"; then
  count_on_stdout=true
fi

status=0
if [[ "$count_on_stdout" == true ]]; then
  "$binary" "${args[@]}" | tee "$work/stdout" || status="${PIPESTATUS[0]}"
else
  "$binary" "${args[@]}" || status=$?
fi

todo_count=""
if [[ -n "$report" ]]; then
  todo_count="$(json_count "$report")"
fi
if [[ -z "$todo_count" && "$count_on_stdout" == true ]]; then
  todo_count="$(<"$work/stdout")"
  [[ "$todo_count" =~ ^[0-9]+$ ]] || todo_count=""
fi
# Without our own report, a count-only scan is the last resort.
if [[ -z "$todo_count" && "$own_report" == false ]]; then
  build_args count
  todo_count="$("$binary" "${args[@]}" 2>/dev/null)" || todo_count=""
  [[ "$todo_count" =~ ^[0-9]+$ ]] || todo_count=""
fi

{
  printf 'todo-count=%s\n' "$todo_count"
  printf 'exit-code=%s\n' "$status"
} >>"$GITHUB_OUTPUT"
rm -rf "$work"
exit "$status"
