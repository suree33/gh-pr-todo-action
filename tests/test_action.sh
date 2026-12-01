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

assert_file_eq() {
  local expected="$1"
  local actual="$2"
  local message="$3"

  if ! cmp -s "$expected" "$actual"; then
    diff -u "$expected" "$actual" >&2 || true
    fail "$message"
  fi
}

assert_output_value() {
  local key="$1"
  local expected="$2"
  local output_file="$3"
  local actual

  actual="$(sed -n "s/^${key}=//p" "$output_file")"
  assert_eq "$expected" "$actual" "$key output"
}

assert_arg_absent() {
  local forbidden="$1"
  shift
  local arg

  for arg in "$@"; do
    [[ "$arg" != "$forbidden" ]] || fail "unexpected argument $forbidden"
  done
}

cache_dir="$tmp_dir/cache"
mkdir -p "$cache_dir"
invocations_file="$tmp_dir/invocations"
binary="$cache_dir/gh-pr-todo"
fake_json="$tmp_dir/fake.json"
touch "$invocations_file"

cat >"$fake_json" <<'JSON'
{
  "count": 3,
  "todos": [
    {
      "type": "TODO",
      "severity": "notice",
      "path": "src/main.go",
      "line": 12,
      "comment": "// TODO: test"
    },
    {
      "type": "FIXME",
      "severity": "warning",
      "path": "src/main.go",
      "line": 14,
      "comment": "// FIXME: second"
    },
    {
      "type": "BUG",
      "severity": "error",
      "path": "docs/other.go",
      "line": 2,
      "comment": "// BUG: third"
    }
  ]
}
JSON

cat >"$binary" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' '== invocation ==' >>"$FAKE_INVOCATIONS_FILE"
printf '%s\n' "$@" >>"$FAKE_INVOCATIONS_FILE"

json_mode=false
count_mode=false
for arg in "$@"; do
  case "$arg" in
    --json) json_mode=true ;;
    --count) count_mode=true ;;
  esac
done

if [[ "$json_mode" == true ]]; then
  cat "${FAKE_JSON_SOURCE_OVERRIDE:-$FAKE_JSON_SOURCE}"
elif [[ "$count_mode" == true ]]; then
  printf '3\n'
else
  printf 'src/main.go:12: TODO test\n'
fi
exit "${FAKE_BINARY_EXIT_CODE:-0}"
EOF
chmod +x "$binary"
digest="$(sha256sum "$binary" | cut -d' ' -f1)"

reset_invocations() {
  : >"$invocations_file"
}

invocation_count() {
  awk '/^== invocation ==$/ { count++ } END { print count + 0 }' "$invocations_file"
}

args_for_invocation() {
  local wanted="$1"

  awk -v wanted="$wanted" '
    /^== invocation ==$/ { invocation++; next }
    invocation == wanted { print }
  ' "$invocations_file"
}

run_action() {
  local github_output="$1"

  FAKE_INVOCATIONS_FILE="$invocations_file" \
    FAKE_JSON_SOURCE="$fake_json" \
    FAKE_JSON_SOURCE_OVERRIDE="${FAKE_JSON_SOURCE_OVERRIDE-}" \
    FAKE_BINARY_EXIT_CODE="${FAKE_BINARY_EXIT_CODE:-0}" \
    GITHUB_OUTPUT="$github_output" \
    GITHUB_ACTIONS="${GITHUB_ACTIONS-false}" \
    INPUT_PR_NUMBER="${INPUT_PR_NUMBER-42}" \
    INPUT_REPOSITORY="${INPUT_REPOSITORY-owner/repo}" \
    INPUT_GROUP_BY="${INPUT_GROUP_BY-}" \
    INPUT_NAME_ONLY="${INPUT_NAME_ONLY-false}" \
    INPUT_COUNT="${INPUT_COUNT-false}" \
    INPUT_SEVERITY="${INPUT_SEVERITY-}" \
    INPUT_IGNORE="${INPUT_IGNORE-}" \
    INPUT_NO_CI_FAIL="${INPUT_NO_CI_FAIL-false}" \
    INPUT_EXTRA_ARGS="${INPUT_EXTRA_ARGS-}" \
    INPUT_CACHE="${INPUT_CACHE-true}" \
    RESOLVED_VERSION="${RESOLVED_VERSION_UNDER_TEST-v1.2.0}" \
    RESOLVED_PLATFORM=linux-amd64 \
    RESOLVED_ASSET=linux-amd64 \
    EXPECTED_DIGEST="sha256:$digest" \
    CACHE_PATH="$cache_dir" \
    bash "$repo_root/scripts/run.sh"
}

# Default output uses one JSON scan and reconstructs the human output and annotations.
reset_invocations
default_output="$tmp_dir/default-output"
default_stdout="$tmp_dir/default-stdout"
GITHUB_ACTIONS=true \
  INPUT_GROUP_BY='' \
  INPUT_SEVERITY='error=FIXME,BUG' \
  INPUT_IGNORE='NOTE,HACK' \
  INPUT_NO_CI_FAIL=true \
  INPUT_EXTRA_ARGS='--verbose' \
  run_action "$default_output" >"$default_stdout" 2>"$tmp_dir/default-stderr"

assert_eq "1" "$(invocation_count)" "default mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "42" "${args[0]}" "PR number must be the positional argument"
assert_eq "--repo" "${args[1]}" "repository flag"
assert_eq "owner/repo" "${args[2]}" "repository value"
assert_eq "--severity" "${args[3]}" "severity flag"
assert_eq "error=FIXME,BUG" "${args[4]}" "severity value"
assert_eq "--ignore" "${args[5]}" "ignore flag"
assert_eq "NOTE,HACK" "${args[6]}" "ignore value"
assert_eq "--no-ci-fail" "${args[7]}" "no-ci-fail flag"
assert_eq "--verbose" "${args[8]}" "extra argument"
assert_eq "--json" "${args[9]}" "JSON scan flag"
assert_arg_absent "--count" "${args[@]}"
assert_arg_absent "--name-only" "${args[@]}"
assert_output_value todo-count 3 "$default_output"
assert_output_value exit-code 0 "$default_output"

cat >"$tmp_dir/expected-default" <<'EOF'
✔ Fetching PR diff...

Found 3 TODO-style comment(s)

* src/main.go:12
  // TODO: test

* src/main.go:14
  // FIXME: second

* docs/other.go:2
  // BUG: third

::notice file=src/main.go,line=12,title=TODO::// TODO: test
::warning file=src/main.go,line=14,title=FIXME::// FIXME: second
::error file=docs/other.go,line=2,title=BUG::// BUG: third
EOF
assert_file_eq "$tmp_dir/expected-default" "$default_stdout" "default output and annotations must stay compatible"

# count: true still prints only the count, but derives it from the same JSON scan.
reset_invocations
count_stdout_file="$tmp_dir/count-stdout"
count_output="$tmp_dir/count-output"
GITHUB_ACTIONS=true INPUT_COUNT=true run_action "$count_output" >"$count_stdout_file" 2>"$tmp_dir/count-stderr"

assert_eq "1" "$(invocation_count)" "count mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "--json" "${args[-1]}" "count mode must scan with JSON output"
assert_arg_absent "--count" "${args[@]}"
printf '3\n' >"$tmp_dir/expected-count"
assert_file_eq "$tmp_dir/expected-count" "$count_stdout_file" "count output must stay compatible"
if grep -q '^::' "$count_stdout_file"; then
  fail "count mode must not emit annotations"
fi
assert_output_value todo-count 3 "$count_output"
assert_output_value exit-code 0 "$count_output"

# name-only: true still prints sorted unique file names from the same JSON scan.
reset_invocations
name_only_stdout="$tmp_dir/name-only-stdout"
name_only_output="$tmp_dir/name-only-output"
GITHUB_ACTIONS=true INPUT_NAME_ONLY=true run_action "$name_only_output" >"$name_only_stdout" 2>"$tmp_dir/name-only-stderr"

assert_eq "1" "$(invocation_count)" "name-only mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "--json" "${args[-1]}" "name-only mode must scan with JSON output"
assert_arg_absent "--name-only" "${args[@]}"
cat >"$tmp_dir/expected-name-only" <<'EOF'
docs/other.go
src/main.go
EOF
assert_file_eq "$tmp_dir/expected-name-only" "$name_only_stdout" "name-only output must stay compatible"
if grep -q '^::' "$name_only_stdout"; then
  fail "name-only mode must not emit annotations"
fi
assert_output_value todo-count 3 "$name_only_output"
assert_output_value exit-code 0 "$name_only_output"

# group-by output is reconstructed in the same format without another scan.
reset_invocations
group_file_stdout="$tmp_dir/group-file-stdout"
GITHUB_ACTIONS=true INPUT_GROUP_BY=file run_action "$tmp_dir/group-file-output" >"$group_file_stdout" 2>"$tmp_dir/group-file-stderr"
assert_eq "1" "$(invocation_count)" "group-by file mode must invoke the binary once"
cat >"$tmp_dir/expected-group-file" <<'EOF'
✔ Fetching PR diff...

Found 3 TODO-style comment(s)

* docs/other.go
   2: // BUG: third

* src/main.go
  12: // TODO: test
  14: // FIXME: second

::notice file=src/main.go,line=12,title=TODO::// TODO: test
::warning file=src/main.go,line=14,title=FIXME::// FIXME: second
::error file=docs/other.go,line=2,title=BUG::// BUG: third
EOF
assert_file_eq "$tmp_dir/expected-group-file" "$group_file_stdout" "group-by file output must stay compatible"

reset_invocations
group_type_stdout="$tmp_dir/group-type-stdout"
GITHUB_ACTIONS=true INPUT_GROUP_BY=type run_action "$tmp_dir/group-type-output" >"$group_type_stdout" 2>"$tmp_dir/group-type-stderr"
assert_eq "1" "$(invocation_count)" "group-by type mode must invoke the binary once"
cat >"$tmp_dir/expected-group-type" <<'EOF'
✔ Fetching PR diff...

Found 3 TODO-style comment(s)

[BUG]
* docs/other.go:2
  // BUG: third

[FIXME]
* src/main.go:14
  // FIXME: second

[TODO]
* src/main.go:12
  // TODO: test

::notice file=src/main.go,line=12,title=TODO::// TODO: test
::warning file=src/main.go,line=14,title=FIXME::// FIXME: second
::error file=docs/other.go,line=2,title=BUG::// BUG: third
EOF
assert_file_eq "$tmp_dir/expected-group-type" "$group_type_stdout" "group-by type output must stay compatible"

reset_invocations
uppercase_group_stdout="$tmp_dir/uppercase-group-stdout"
GITHUB_ACTIONS=true INPUT_GROUP_BY=FILE run_action "$tmp_dir/uppercase-group-output" >"$uppercase_group_stdout" 2>"$tmp_dir/uppercase-group-stderr"
assert_eq "1" "$(invocation_count)" "uppercase group-by mode must invoke the binary once"
assert_file_eq "$tmp_dir/expected-group-file" "$uppercase_group_stdout" "uppercase group-by file output must use the accepted grouping"

reset_invocations
extra_group_stdout="$tmp_dir/extra-group-stdout"
GITHUB_ACTIONS=true INPUT_EXTRA_ARGS='--group-by type' run_action "$tmp_dir/extra-group-output" >"$extra_group_stdout" 2>"$tmp_dir/extra-group-stderr"
assert_eq "1" "$(invocation_count)" "extra-args group-by mode must invoke the binary once"
assert_file_eq "$tmp_dir/expected-group-type" "$extra_group_stdout" "extra-args group-by output must use the accepted grouping"

reset_invocations
extra_group_equals_stdout="$tmp_dir/extra-group-equals-stdout"
GITHUB_ACTIONS=true INPUT_EXTRA_ARGS='--group-by=type' run_action "$tmp_dir/extra-group-equals-output" >"$extra_group_equals_stdout" 2>"$tmp_dir/extra-group-equals-stderr"
assert_eq "1" "$(invocation_count)" "extra-args group-by equals mode must invoke the binary once"
assert_file_eq "$tmp_dir/expected-group-type" "$extra_group_equals_stdout" "extra-args group-by equals output must use the accepted grouping"

reset_invocations
terminator_stdout="$tmp_dir/terminator-stdout"
GITHUB_ACTIONS=true INPUT_EXTRA_ARGS='--ignore XXX --' run_action "$tmp_dir/terminator-output" >"$terminator_stdout" 2>"$tmp_dir/terminator-stderr"
assert_eq "1" "$(invocation_count)" "flag terminator mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "--json" "${args[-2]}" "JSON scan flag must precede the flag terminator"
assert_eq "--" "${args[-1]}" "flag terminator must remain last"
assert_output_value todo-count 3 "$tmp_dir/terminator-output"
assert_output_value exit-code 0 "$tmp_dir/terminator-output"

# Output-mode flags passed through extra-args keep their user-visible behavior.
reset_invocations
extra_count_stdout="$tmp_dir/extra-count-stdout"
GITHUB_ACTIONS=true INPUT_EXTRA_ARGS='--count' run_action "$tmp_dir/extra-count-output" >"$extra_count_stdout" 2>"$tmp_dir/extra-count-stderr"
assert_eq "1" "$(invocation_count)" "extra-args count mode must invoke the binary once"
printf '3\n' >"$tmp_dir/expected-extra-count"
assert_file_eq "$tmp_dir/expected-extra-count" "$extra_count_stdout" "extra-args count output must stay compatible"

reset_invocations
extra_json_stdout="$tmp_dir/extra-json-stdout"
GITHUB_ACTIONS=true INPUT_EXTRA_ARGS='--json' run_action "$tmp_dir/extra-json-output" >"$extra_json_stdout" 2>"$tmp_dir/extra-json-stderr"
assert_eq "1" "$(invocation_count)" "explicit JSON mode must invoke the binary once"
assert_file_eq "$fake_json" "$extra_json_stdout" "explicit JSON output must stay machine-readable"

# Workflow-command escaping and workflow annotation percent-encoding match the CLI output contract.
reset_invocations
escape_json="$tmp_dir/escape.json"
cat >"$escape_json" <<'JSON'
{
  "count": 2,
  "todos": [
    {
      "type": "fix,me",
      "severity": "warning",
      "path": "weird:dir,name/with%pct.go",
      "line": 42,
      "comment": "100% ##[legacy] ::warning::line\nnext\rend"
    },
    {
      "type": "TODO",
      "severity": "notice",
      "path": "  ::leading.go",
      "line": 1,
      "comment": "  ::warning::leading"
    }
  ]
}
JSON
escape_stdout="$tmp_dir/escape-stdout"
GITHUB_ACTIONS=true FAKE_JSON_SOURCE_OVERRIDE="$escape_json" run_action "$tmp_dir/escape-output" >"$escape_stdout" 2>"$tmp_dir/escape-stderr"
assert_eq "1" "$(invocation_count)" "escaped output mode must invoke the binary once"
cat >"$tmp_dir/expected-escape" <<'EOF'
✔ Fetching PR diff...

Found 2 TODO-style comment(s)

* weird:dir,name/with%pct.go:42
  100% #%23[legacy] ::warning::line\nnext\rend

*   :%3Aleading.go:1
    :%3Awarning::leading

::warning file=weird%3Adir%2Cname/with%25pct.go,line=42,title=fix%2Cme::100%25 ##[legacy] ::warning::line%0Anext%0Dend
::notice file=  %3A%3Aleading.go,line=1,title=TODO::  ::warning::leading
EOF
assert_file_eq "$tmp_dir/expected-escape" "$escape_stdout" "workflow escaping must stay compatible"

# The scan exit code is propagated even when the scan itself produced valid JSON.
reset_invocations
failing_stdout="$tmp_dir/failing-stdout"
failing_output="$tmp_dir/failing-output"
set +e
GITHUB_ACTIONS=true INPUT_COUNT=true FAKE_BINARY_EXIT_CODE=1 run_action "$failing_output" >"$failing_stdout" 2>"$tmp_dir/failing-stderr"
failing_exit="$?"
set -e
assert_eq "1" "$failing_exit" "scan exit code must be propagated"
assert_eq "1" "$(invocation_count)" "failing scan must invoke the binary once"
assert_output_value todo-count 3 "$failing_output"
assert_output_value exit-code 1 "$failing_output"

# Versions before --json keep the compatibility path, including the second count scan.
reset_invocations
legacy_stdout="$tmp_dir/legacy-stdout"
legacy_output="$tmp_dir/legacy-output"
GITHUB_ACTIONS=true RESOLVED_VERSION_UNDER_TEST=v1.1.7 run_action "$legacy_output" >"$legacy_stdout" 2>"$tmp_dir/legacy-stderr"
assert_eq "2" "$(invocation_count)" "legacy versions must retain the compatibility scan path"
mapfile -t first_legacy_args < <(args_for_invocation 1)
mapfile -t second_legacy_args < <(args_for_invocation 2)
assert_arg_absent "--json" "${first_legacy_args[@]}"
assert_arg_absent "--json" "${second_legacy_args[@]}"
assert_eq "--count" "${second_legacy_args[-2]}" "legacy count scan flag"
assert_eq "--no-ci-fail" "${second_legacy_args[-1]}" "legacy count scan no-ci-fail flag"
assert_output_value todo-count 3 "$legacy_output"
assert_output_value exit-code 0 "$legacy_output"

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
  run_action "$tmp_dir/redownload-output" >/dev/null 2>"$tmp_dir/redownload-stderr"
assert_eq "$digest" "$(sha256sum "$binary" | cut -d' ' -f1)" "corrupted cache must be replaced"

rm -f "$binary"
set +e
PATH="$fake_bin:$PATH" \
  FAKE_DOWNLOAD_SOURCE="$corrupted_binary" \
  run_action "$tmp_dir/bad-download-output" >/dev/null 2>"$tmp_dir/bad-download-stderr"
bad_download_exit=$?
set -e
assert_eq "1" "$bad_download_exit" "invalid download digest must fail"
grep -q 'failed integrity verification' "$tmp_dir/bad-download-stderr" || fail "integrity failure must be actionable"

missing_pr_stderr="$tmp_dir/missing-pr-stderr"
set +e
INPUT_PR_NUMBER='' run_action "$tmp_dir/missing-output" >/dev/null 2>"$missing_pr_stderr"
missing_pr_exit=$?
set -e

assert_eq "1" "$missing_pr_exit" "missing PR number must fail"
grep -q 'PR number, URL, or branch is required' "$missing_pr_stderr" || fail "missing PR error must be actionable"

printf 'PASS: action execution\n'
