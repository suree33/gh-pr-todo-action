#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_output() {
  local key="$1"
  local expected="$2"
  local output_file="$3"
  local actual

  actual="$(sed -n "s/^${key}=//p" "$output_file")"
  [[ "$actual" == "$expected" ]] || fail "$key: expected '$expected', got '$actual'"
}

fake_bin="$tmp_dir/bin"
mkdir -p "$fake_bin"
# The generated fake must expand these variables when it runs, not while created.
# shellcheck disable=SC2016
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf "%s\\n" "$*" >"$FAKE_GH_ARGS_FILE"' \
  'printf "v1.1.7\\tlinux-amd64\\tsha256:ab3a9ba8004fbd8450bae3a5e41580ac16676e3bc8e302726e024e0f17a80a10\\n"' \
  >"$fake_bin/gh"
chmod +x "$fake_bin/gh"

output_file="$tmp_dir/github-output"
args_file="$tmp_dir/gh-args"
PATH="$fake_bin:$PATH" \
  FAKE_GH_ARGS_FILE="$args_file" \
  GITHUB_OUTPUT="$output_file" \
  INPUT_VERSION="" \
  bash "$repo_root/scripts/resolve.sh"

assert_output version v1.1.7 "$output_file"
assert_output platform linux-amd64 "$output_file"
assert_output asset linux-amd64 "$output_file"
assert_output digest sha256:ab3a9ba8004fbd8450bae3a5e41580ac16676e3bc8e302726e024e0f17a80a10 "$output_file"
grep -q 'repos/Suree33/gh-pr-todo/releases/latest' "$args_file" || fail "latest release endpoint must be used"

printf 'PASS: release resolution\n'
