#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

command -v jq >/dev/null 2>&1 || fail "tests require jq to emulate gh --jq"

assert_eq() {
  local expected="$1"
  local actual="$2"
  local message="$3"

  [[ "$actual" == "$expected" ]] || fail "$message: expected '$expected', got '$actual'"
}

assert_output() {
  local key="$1"
  local expected="$2"
  local output_file="$3"
  local actual

  actual="$(sed -n "s/^${key}=//p" "$output_file")"
  assert_eq "$expected" "$actual" "$key"
}

assert_contains() {
  local needle="$1"
  local file="$2"
  local message="$3"

  grep -qF -- "$needle" "$file" || fail "$message: '$needle' not found in $(cat "$file")"
}

assert_not_contains() {
  local needle="$1"
  local file="$2"
  local message="$3"

  if grep -qF -- "$needle" "$file"; then
    fail "$message: '$needle' unexpectedly found in $(cat "$file")"
  fi
}

fixtures="$tmp_dir/fixtures"
fake_bin="$tmp_dir/bin"
mkdir -p "$fixtures/releases" "$fixtures/tags" "$fake_bin"

digest_a="sha256:$(printf 'a%.0s' {1..64})"
digest_b="sha256:$(printf 'b%.0s' {1..64})"
digest_c="sha256:$(printf 'c%.0s' {1..64})"
digest_d="sha256:$(printf 'd%.0s' {1..64})"
digest_d_upper="sha256:$(printf 'D%.0s' {1..64})"
digest_e="sha256:$(printf 'e%.0s' {1..64})"
digest_f="sha256:$(printf 'f%.0s' {1..64})"
digest_g="sha256:$(printf '9%.0s' {1..64})"
digest_h="sha256:$(printf '8%.0s' {1..64})"
digest_i="sha256:$(printf '7%.0s' {1..64})"
digest_j="sha256:$(printf '6%.0s' {1..64})"

# One release entry per line: tag, draft, prerelease.
write_release_page() {
  local file="$1"
  shift
  local separator=""
  local entry tag draft prerelease

  {
    printf '['
    for entry in "$@"; do
      read -r tag draft prerelease <<<"$entry"
      printf '%s\n  {"tag_name":"%s","draft":%s,"prerelease":%s,"assets":[]}' \
        "$separator" "$tag" "$draft" "$prerelease"
      separator=","
    done
    printf '\n]\n'
  } >"$file"
}

write_tag_fixture() {
  local tag="$1"
  local digest="$2"

  cat >"$fixtures/tags/${tag}.json" <<JSON
{
  "tag_name": "${tag}",
  "draft": false,
  "prerelease": false,
  "assets": [
    { "name": "linux-arm64", "digest": "${digest}" },
    { "name": "linux-amd64", "digest": "${digest}" }
  ]
}
JSON
}

# Two pages prove that range resolution paginates and that the winner may live
# on a later page. Order is newest-first like the real API, but v2.1.0 is not
# first and v1.3.10 is not first within its page, so lexical or positional
# picks would choose a different tag. The draft v1.11.0 and the
# prerelease-flagged v1.12.0 sit above v1.10.0, so dropping either jq filter
# changes the v1 answer.
write_release_page "$fixtures/releases/page-1.json" \
  "v2.1.0 false false" \
  "v2.0.0 false false" \
  "v2.0.0-rc.1 false true" \
  "v1.10.0 false false" \
  "v1.9.0 false false" \
  "v1.4.0 true false" \
  "v1.4.0-rc.1 false true"

write_release_page "$fixtures/releases/page-2.json" \
  "v1.12.0 false true" \
  "v1.11.0 true false" \
  "v1.3.10 false false" \
  "v1.3.9 false false" \
  "v1.3.0 false false" \
  "v1.1.7 false false"

write_tag_fixture v2.1.0 "$digest_b"
write_tag_fixture v2.0.0 "$digest_a"
write_tag_fixture v1.10.0 "$digest_c"
write_tag_fixture v1.9.0 "$digest_f"
write_tag_fixture v1.3.10 "$digest_j"
write_tag_fixture v1.3.9 "$digest_g"
write_tag_fixture v1.1.7 "$digest_d_upper"
write_tag_fixture v2.0.0-rc.1 "$digest_e"
write_tag_fixture v1.11.0 "$digest_h"
write_tag_fixture v1.12.0 "$digest_i"
cp "$fixtures/tags/v2.1.0.json" "$fixtures/latest.json"

cat >"$fake_bin/gh" <<'FAKE_GH'
#!/usr/bin/env bash
set -Eeuo pipefail

printf '%s\n' "$*" >>"$FAKE_GH_ARGS_FILE"

if [[ "${FAKE_GH_API_FAIL:-0}" == "1" ]]; then
  printf 'gh: Server Error (HTTP 502)\n' >&2
  exit 1
fi

endpoint=""
jq_filter=""
paginate=false

while (($#)); do
  case "$1" in
    api) ;;
    --paginate) paginate=true ;;
    --jq | -q)
      shift
      jq_filter="${1-}"
      ;;
    --jq=*) jq_filter="${1#--jq=}" ;;
    *) endpoint="$1" ;;
  esac
  shift
done

emit() {
  local file="$1"

  if [[ -n "$jq_filter" ]]; then
    jq -r "$jq_filter" "$file"
  else
    cat "$file"
  fi
}

case "$endpoint" in
  *"/releases/latest")
    emit "$FAKE_GH_FIXTURES/latest.json"
    ;;
  *"/releases/tags/"*)
    tag="${endpoint##*/releases/tags/}"
    [[ -f "$FAKE_GH_FIXTURES/tags/${tag}.json" ]] || {
      printf 'gh: Not Found (HTTP 404)\n' >&2
      exit 1
    }
    emit "$FAKE_GH_FIXTURES/tags/${tag}.json"
    ;;
  *"/releases?per_page=100")
    page=1
    while [[ -f "$FAKE_GH_FIXTURES/releases/page-${page}.json" ]]; do
      emit "$FAKE_GH_FIXTURES/releases/page-${page}.json"
      [[ "$paginate" == true ]] || break
      page=$((page + 1))
    done
    ;;
  *)
    printf 'unexpected endpoint: %s\n' "$endpoint" >&2
    exit 1
    ;;
esac
FAKE_GH
chmod +x "$fake_bin/gh"

output_file="$tmp_dir/github-output"
args_file="$tmp_dir/gh-args"
stderr_file="$tmp_dir/stderr"
resolve_status=0

run_resolve() {
  local input="$1"

  : >"$output_file"
  : >"$args_file"
  : >"$stderr_file"
  set +e
  PATH="$fake_bin:$PATH" \
    FAKE_GH_ARGS_FILE="$args_file" \
    FAKE_GH_FIXTURES="$fixtures" \
    FAKE_GH_API_FAIL="${FAKE_GH_API_FAIL:-0}" \
    GITHUB_OUTPUT="$output_file" \
    INPUT_VERSION="$input" \
    bash "$repo_root/scripts/resolve.sh" 2>"$stderr_file"
  resolve_status=$?
  set -e
}

expect_version() {
  local input="$1"
  local expected="$2"

  run_resolve "$input"
  [[ "$resolve_status" -eq 0 ]] || fail "version '$input' failed: $(cat "$stderr_file")"
  assert_output version "$expected" "$output_file"
  printf 'ok: version=%q resolves %s\n' "$input" "$expected"
}

expect_failure() {
  local input="$1"
  local pattern="$2"

  run_resolve "$input"
  [[ "$resolve_status" -ne 0 ]] || fail "version '$input' must fail"
  grep -qE -- "$pattern" "$stderr_file" ||
    fail "version '$input' error must match '$pattern': $(cat "$stderr_file")"
  printf 'ok: version=%q fails with %s\n' "$input" "$pattern"
}

# An empty version keeps the previous "newest release" behaviour: it uses the
# releases/latest endpoint and never lists releases.
expect_version "" "v2.1.0"
assert_output platform linux-amd64 "$output_file"
assert_output asset linux-amd64 "$output_file"
assert_output digest "$digest_b" "$output_file"
assert_contains "releases/latest" "$args_file" "empty version must use the latest endpoint"
assert_not_contains "releases?per_page=100" "$args_file" "empty version must not list releases"

# Explicit major range behaves like the default.
expect_version "v2" "v2.1.0"
assert_not_contains "/releases/latest" "$args_file" "major range must not use the latest endpoint"

# The v1 range skips the draft v1.11.0 and the prerelease-flagged v1.12.0, and
# compares patch numbers numerically (v1.10.0 over v1.9.0).
expect_version "v1" "v1.10.0"
assert_contains "/releases/tags/v1.10.0" "$args_file" "v1 range must fetch the resolved tag"
assert_contains "--paginate" "$args_file" "range must paginate releases"

# Minor ranges paginate past page 1 and compare patch numbers numerically.
expect_version "v1.3" "v1.3.10"
assert_contains "/releases/tags/v1.3.10" "$args_file" "v1.3 range must fetch the resolved tag"
expect_version "v2.0" "v2.0.0"

# An exact tag still uses the tag endpoint and short-circuits the release list.
expect_version "v1.1.7" "v1.1.7"
assert_output digest "$digest_d" "$output_file"
assert_output platform linux-amd64 "$output_file"
assert_not_contains "releases?per_page=100" "$args_file" "exact tag must not list releases"
assert_contains "releases/tags/v1.1.7" "$args_file" "exact tag endpoint"

# Exact prerelease tags remain valid even though ranges skip prereleases.
expect_version "v2.0.0-rc.1" "v2.0.0-rc.1"

# latest is the explicit opt-in for the newest release.
expect_version "latest" "v2.1.0"
assert_contains "releases/latest" "$args_file" "latest endpoint"

# Invalid forms fail before any API call and name every accepted form, including
# non-canonical numbers such as v01 and v1.03.
for invalid in "1.3.0" "v1.3.0-" "v1.x" "main" "LATEST" " v1" "v01" "v1.03" "v01.2.3" "v2.0.0-"; do
  expect_failure "$invalid" "version must be 'latest', an exact tag such as v2\\.0\\.0, a major range such as v2, or a minor range such as v2\\.0"
  [[ ! -s "$args_file" ]] || fail "invalid version '$invalid' must not call the API"
done

# Untrusted input is quoted in the error, so it cannot forge a workflow command.
run_resolve "$(printf 'v1\n::error::forged')"
[[ "$resolve_status" -ne 0 ]] || fail "multi-line version must fail"
grep -q "version must be 'latest'" "$stderr_file" || fail "multi-line version must use the accepted-forms error"
if grep -q '^::error::' "$stderr_file"; then
  fail "invalid version must not inject a workflow command: $(cat "$stderr_file")"
fi
printf 'ok: multi-line version is quoted in the error\n'

# No matching stable release reports the range instead of a generic failure.
expect_failure "v9" "no stable gh-pr-todo release matches v9"
expect_failure "v1.8" "no stable gh-pr-todo release matches v1\\.8"

# A failing release listing is not reported as an empty range.
FAKE_GH_API_FAIL=1 run_resolve "v2"
[[ "$resolve_status" -ne 0 ]] || fail "release listing failure must fail"
grep -q 'failed to list gh-pr-todo releases' "$stderr_file" || fail "release listing failure must be named"

# A tag fetch failure for a resolved range names the tag the range resolved to.
rm "$fixtures/tags/v1.3.10.json"
run_resolve "v1.3"
[[ "$resolve_status" -ne 0 ]] || fail "missing tag fixture must fail"
grep -q 'range resolved to v1.3.10' "$stderr_file" ||
  fail "range failure must name the resolved tag: $(cat "$stderr_file")"
printf 'ok: range failure names the resolved tag\n'

printf 'PASS: release resolution\n'
