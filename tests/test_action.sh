#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local message="$3"

  [[ "$actual" == "$expected" ]] || fail "$message: expected '$expected', got '$actual'"
}

cache_dir="$tmp_dir/cache"
mkdir -p "$cache_dir"
args_file="$tmp_dir/args"
binary="$cache_dir/gh-pr-todo"

cat >"$binary" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$FAKE_ARGS_FILE"
if [[ " $* " == *" --count "* ]]; then
  printf '3\n'
else
  printf 'src/main.go:12: TODO test\n'
fi
EOF
chmod +x "$binary"
digest="$(sha256sum "$binary" | cut -d' ' -f1)"
output_file="$tmp_dir/github-output"

FAKE_ARGS_FILE="$args_file" \
  GITHUB_OUTPUT="$output_file" \
  INPUT_PR_NUMBER=42 \
  INPUT_REPOSITORY=owner/repo \
  INPUT_GROUP_BY=file \
  INPUT_NAME_ONLY=false \
  INPUT_COUNT=true \
  INPUT_SEVERITY=error=FIXME,BUG \
  INPUT_IGNORE=NOTE,HACK \
  INPUT_NO_CI_FAIL=true \
  INPUT_EXTRA_ARGS=--verbose \
  INPUT_CACHE=true \
  RESOLVED_VERSION=v1.1.7 \
  RESOLVED_PLATFORM=linux-amd64 \
  RESOLVED_ASSET=linux-amd64 \
  EXPECTED_DIGEST="sha256:$digest" \
  CACHE_PATH="$cache_dir" \
  bash "$repo_root/scripts/run.sh"

mapfile -t args <"$args_file"
assert_eq "42" "${args[0]}" "PR number must be the positional argument"
assert_eq "--repo" "${args[1]}" "repository flag"
assert_eq "owner/repo" "${args[2]}" "repository value"
assert_eq "--group-by" "${args[3]}" "group-by flag"
assert_eq "file" "${args[4]}" "group-by value"
assert_eq "--count" "${args[5]}" "count flag"
assert_eq "--severity" "${args[6]}" "severity flag"
assert_eq "error=FIXME,BUG" "${args[7]}" "severity value"
assert_eq "--ignore" "${args[8]}" "ignore flag"
assert_eq "NOTE,HACK" "${args[9]}" "ignore value"
assert_eq "--no-ci-fail" "${args[10]}" "no-ci-fail flag"
assert_eq "--verbose" "${args[11]}" "extra argument"
assert_eq "todo-count=3" "$(grep '^todo-count=' "$output_file")" "todo-count output"
assert_eq "exit-code=0" "$(grep '^exit-code=' "$output_file")" "exit-code output"

release_binary="$tmp_dir/release-binary"
cp "$binary" "$release_binary"
corrupted_binary="$tmp_dir/corrupted-binary"
printf 'corrupted\n' >"$corrupted_binary"
printf 'corrupted cache\n' >"$binary"

fake_bin="$tmp_dir/bin"
mkdir -p "$fake_bin"
# The generated fake must expand these variables when it runs, not while created.
# shellcheck disable=SC2016
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'while (($#)); do' \
  '  if [[ "$1" == "--output" ]]; then' \
  '    shift' \
  '    cp "$FAKE_DOWNLOAD_SOURCE" "$1"' \
  '    exit 0' \
  '  fi' \
  '  shift' \
  'done' \
  'exit 1' \
  >"$fake_bin/curl"
chmod +x "$fake_bin/curl"

PATH="$fake_bin:$PATH" \
  FAKE_DOWNLOAD_SOURCE="$release_binary" \
  FAKE_ARGS_FILE="$args_file" \
  GITHUB_OUTPUT="$tmp_dir/redownload-output" \
  INPUT_PR_NUMBER=42 \
  INPUT_REPOSITORY=owner/repo \
  INPUT_CACHE=true \
  INPUT_COUNT=true \
  INPUT_NO_CI_FAIL=true \
  RESOLVED_VERSION=v1.1.7 \
  RESOLVED_PLATFORM=linux-amd64 \
  RESOLVED_ASSET=linux-amd64 \
  EXPECTED_DIGEST="sha256:$digest" \
  CACHE_PATH="$cache_dir" \
  bash "$repo_root/scripts/run.sh"
assert_eq "$digest" "$(sha256sum "$binary" | cut -d' ' -f1)" "corrupted cache must be replaced"

rm -f "$binary"
set +e
PATH="$fake_bin:$PATH" \
  FAKE_DOWNLOAD_SOURCE="$corrupted_binary" \
  FAKE_ARGS_FILE="$args_file" \
  GITHUB_OUTPUT="$tmp_dir/bad-download-output" \
  INPUT_PR_NUMBER=42 \
  INPUT_REPOSITORY=owner/repo \
  INPUT_CACHE=true \
  RESOLVED_VERSION=v1.1.7 \
  RESOLVED_PLATFORM=linux-amd64 \
  RESOLVED_ASSET=linux-amd64 \
  EXPECTED_DIGEST="sha256:$digest" \
  CACHE_PATH="$cache_dir" \
  bash "$repo_root/scripts/run.sh" >/dev/null 2>"$tmp_dir/bad-download-stderr"
bad_download_exit=$?
set -e
assert_eq "1" "$bad_download_exit" "invalid download digest must fail"
grep -q 'failed integrity verification' "$tmp_dir/bad-download-stderr" || fail "integrity failure must be actionable"

missing_pr_stderr="$tmp_dir/missing-pr-stderr"
set +e
GITHUB_OUTPUT="$tmp_dir/missing-output" \
  INPUT_REPOSITORY=owner/repo \
  INPUT_CACHE=true \
  RESOLVED_VERSION=v1.1.7 \
  RESOLVED_PLATFORM=linux-amd64 \
  RESOLVED_ASSET=linux-amd64 \
  EXPECTED_DIGEST="sha256:$digest" \
  CACHE_PATH="$cache_dir" \
  bash "$repo_root/scripts/run.sh" >/dev/null 2>"$missing_pr_stderr"
missing_pr_exit=$?
set -e

assert_eq "1" "$missing_pr_exit" "missing PR number must fail"
grep -q 'PR number, URL, or branch is required' "$missing_pr_stderr" || fail "missing PR error must be actionable"

printf 'PASS: action execution\n'
