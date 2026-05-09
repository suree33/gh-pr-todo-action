#!/usr/bin/env bash
set -Eeuo pipefail

REPO="Suree33/gh-pr-todo"
RELEASES_URL="https://github.com/${REPO}/releases/download"
API_URL="https://api.github.com/repos/${REPO}/releases/latest"

# ── helpers ──────────────────────────────────────────────────────────

is_true() {
  case "${1,,}" in
    true | 1 | yes | y | on) return 0 ;;
    *)                       return 1 ;;
  esac
}

detect_platform() {
  local os arch

  case "$(uname -s)" in
    Linux)  os=linux ;;
    Darwin) os=darwin ;;
    *)      echo "Unsupported OS: $(uname -s)" >&2; exit 1 ;;
  esac

  case "$(uname -m)" in
    x86_64 | amd64)  arch=amd64 ;;
    aarch64 | arm64) arch=arm64 ;;
    arm*)            arch=arm   ;;
    i386 | i686)     arch=386   ;;
    *)               echo "Unsupported arch: $(uname -m)" >&2; exit 1 ;;
  esac

  echo "${os}-${arch}"
}

resolve_version() {
  if [[ -n "${INPUT_VERSION:-}" ]]; then
    echo "$INPUT_VERSION"
    return
  fi

  # Fetch latest tag from GitHub API
  local tag
  tag="$(curl -sSLf "${API_URL}" 2>/dev/null | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')"
  if [[ -z "$tag" ]]; then
    echo "Failed to fetch latest version from GitHub API" >&2
    exit 1
  fi
  echo "$tag"
}

download_binary() {
  local version="$1"
  local platform="$2"
  local dest="$3"

  local asset="${platform}"
  # Windows assets have .exe suffix
  if [[ "$platform" == windows-* ]]; then
    asset="${asset}.exe"
  fi

  local url="${RELEASES_URL}/${version}/${asset}"

  echo "Downloading gh-pr-todo ${version} (${platform})..." >&2
  curl -sSLf -o "$dest" "$url" || {
    echo "Failed to download ${url}" >&2
    exit 1
  }
  chmod +x "$dest"
}

# ── argument building (unchanged) ──────────────────────────────────

append_extra_args() {
  local extra_args_string="${INPUT_EXTRA_ARGS:-}"
  local -a extra_args=()

  if [[ -n "$extra_args_string" ]]; then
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

# ── main ────────────────────────────────────────────────────────────

if [[ -z "${GITHUB_OUTPUT:-}" ]]; then
  GITHUB_OUTPUT="$(mktemp)"
fi

version="$(resolve_version)"
platform="$(detect_platform)"

# Determine binary path
if is_true "${INPUT_CACHE:-true}"; then
  cache_path="${CACHE_PATH:-${RUNNER_TEMP:-/tmp}/gh-pr-todo}"
  mkdir -p "$cache_path"
  binary="${cache_path}/gh-pr-todo"

  if [[ -x "$binary" ]]; then
    echo "Using cached gh-pr-todo ${version} (${platform})" >&2
  else
    download_binary "$version" "$platform" "$binary"
  fi
else
  binary="$(mktemp)"
  trap 'rm -f "$binary"' EXIT
  download_binary "$version" "$platform" "$binary"
fi

# Run
output_file="$(mktemp)"
count_output_file="$(mktemp)"
trap 'rm -f "$output_file" "$count_output_file"' EXIT

build_args

set +e
"$binary" "${args[@]}" 2>&1 | tee "$output_file"
exit_code="${PIPESTATUS[0]}"
set -e

todo_count="$(extract_count "$output_file")"

if [[ -z "$todo_count" ]]; then
  build_count_args

  set +e
  "$binary" "${args[@]}" > "$count_output_file" 2>&1
  count_exit_code="$?"
  set -e

  if [[ "$count_exit_code" -eq 0 ]]; then
    todo_count="$(extract_count "$count_output_file")"
  fi
fi

write_outputs "$todo_count" "$exit_code"
exit "$exit_code"
