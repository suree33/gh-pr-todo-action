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

json_file=""
json_stdout=false
count_mode=false
name_only=false
while (($#)); do
  case "$1" in
    --json-file)
      shift
      json_file="${1-}"
      ;;
    --json-file=*)
      json_file="${1#*=}"
      ;;
    --json)
      json_stdout=true
      ;;
    --count | -c)
      count_mode=true
      ;;
    --name-only)
      name_only=true
      ;;
  esac
  shift
done

if [[ "$name_only" == true ]]; then
  printf 'docs/other.go\nsrc/main.go\n'
elif [[ "$count_mode" == true ]]; then
  printf '3\n'
elif [[ "$json_stdout" == true ]]; then
  cat "${FAKE_JSON_SOURCE_OVERRIDE:-$FAKE_JSON_SOURCE}"
else
  cat <<'OUTPUT'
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
OUTPUT
fi

if [[ -n "$json_file" ]]; then
  if ! cat "${FAKE_JSON_SOURCE_OVERRIDE:-$FAKE_JSON_SOURCE}" >"$json_file"; then
    exit 1
  fi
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
    GITHUB_ACTIONS="${GITHUB_ACTIONS-true}" \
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
    RESOLVED_VERSION="${RESOLVED_VERSION_UNDER_TEST-v1.3.0}" \
    RESOLVED_PLATFORM=linux-amd64 \
    RESOLVED_ASSET=linux-amd64 \
    EXPECTED_DIGEST="sha256:$digest" \
    CACHE_PATH="$cache_dir" \
    bash "$repo_root/scripts/run.sh"
}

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

# Default output uses one scan, passes the requested arguments through, and derives todo-count from the JSON sidecar.
reset_invocations
default_output="$tmp_dir/default-output"
default_stdout="$tmp_dir/default-stdout"
INPUT_GROUP_BY=file \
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
assert_eq "--group-by" "${args[3]}" "group-by flag"
assert_eq "file" "${args[4]}" "group-by value"
assert_eq "--severity" "${args[5]}" "severity flag"
assert_eq "error=FIXME,BUG" "${args[6]}" "severity value"
assert_eq "--ignore" "${args[7]}" "ignore flag"
assert_eq "NOTE,HACK" "${args[8]}" "ignore value"
assert_eq "--no-ci-fail" "${args[9]}" "no-ci-fail flag"
assert_eq "--verbose" "${args[10]}" "extra argument"
assert_eq "--json-file" "${args[11]}" "JSON sidecar flag"
assert_output_value todo-count 3 "$default_output"
assert_output_value exit-code 0 "$default_output"
assert_file_eq "$tmp_dir/expected-default" "$default_stdout" "default stdout and annotations must pass through unchanged"

# count: true uses the same single scan even though its stdout is already numeric.
reset_invocations
count_stdout="$tmp_dir/count-stdout"
count_output="$tmp_dir/count-output"
INPUT_COUNT=true run_action "$count_output" >"$count_stdout" 2>"$tmp_dir/count-stderr"

assert_eq "1" "$(invocation_count)" "count mode must invoke the binary once"
printf '3\n' >"$tmp_dir/expected-count"
assert_file_eq "$tmp_dir/expected-count" "$count_stdout" "count stdout must pass through unchanged"
assert_output_value todo-count 3 "$count_output"
assert_output_value exit-code 0 "$count_output"

# name-only: true also uses one scan.
reset_invocations
name_only_stdout="$tmp_dir/name-only-stdout"
name_only_output="$tmp_dir/name-only-output"
INPUT_NAME_ONLY=true run_action "$name_only_output" >"$name_only_stdout" 2>"$tmp_dir/name-only-stderr"

assert_eq "1" "$(invocation_count)" "name-only mode must invoke the binary once"
cat >"$tmp_dir/expected-name-only" <<'EOF'
docs/other.go
src/main.go
EOF
assert_file_eq "$tmp_dir/expected-name-only" "$name_only_stdout" "name-only stdout must pass through unchanged"
assert_output_value todo-count 3 "$name_only_output"
assert_output_value exit-code 0 "$name_only_output"

# Explicit JSON output remains machine-readable and still writes the sidecar in the same invocation.
reset_invocations
extra_json_stdout="$tmp_dir/extra-json-stdout"
INPUT_EXTRA_ARGS='--json' run_action "$tmp_dir/extra-json-output" >"$extra_json_stdout" 2>"$tmp_dir/extra-json-stderr"
assert_eq "1" "$(invocation_count)" "explicit JSON mode must invoke the binary once"
assert_file_eq "$fake_json" "$extra_json_stdout" "explicit JSON stdout must pass through unchanged"
assert_output_value todo-count 3 "$tmp_dir/extra-json-output"

# A user-requested JSON report path stays under CLI ownership and uses the legacy count path.
reset_invocations
requested_json="$tmp_dir/requested.json"
requested_json_output="$tmp_dir/requested-json-output"
INPUT_EXTRA_ARGS="--json-file $requested_json" run_action "$requested_json_output" >"$tmp_dir/requested-json-stdout" 2>"$tmp_dir/requested-json-stderr"
assert_eq "2" "$(invocation_count)" "requested JSON report mode must use the legacy count path"
mapfile -t first_args < <(args_for_invocation 1)
mapfile -t second_args < <(args_for_invocation 2)
assert_eq "5" "${#first_args[@]}" "requested JSON report scan must not receive an internal sidecar"
assert_eq "7" "${#second_args[@]}" "requested JSON report count scan must not receive an internal sidecar"
assert_eq "--json-file" "${first_args[-2]}" "requested JSON report flag must be preserved"
assert_eq "$requested_json" "${first_args[-1]}" "requested JSON report path must be preserved"
assert_eq "--json-file" "${second_args[-2]}" "requested JSON report count flag must be preserved"
assert_eq "$requested_json" "${second_args[-1]}" "requested JSON report count path must be preserved"
assert_file_eq "$fake_json" "$requested_json" "requested JSON report must be written"
assert_output_value todo-count 3 "$requested_json_output"
assert_output_value exit-code 0 "$requested_json_output"

reset_invocations
requested_json_equals="$tmp_dir/report=scan.json"
requested_equals_output="$tmp_dir/requested-equals-output"
INPUT_EXTRA_ARGS="--json-file=$requested_json_equals" run_action "$requested_equals_output" >"$tmp_dir/requested-equals-stdout" 2>"$tmp_dir/requested-equals-stderr"
assert_eq "2" "$(invocation_count)" "equals-form JSON report mode must use the legacy count path"
mapfile -t first_args < <(args_for_invocation 1)
mapfile -t second_args < <(args_for_invocation 2)
assert_eq "4" "${#first_args[@]}" "equals-form JSON report scan must not receive an internal sidecar"
assert_eq "6" "${#second_args[@]}" "equals-form JSON report count scan must not receive an internal sidecar"
assert_eq "--json-file=$requested_json_equals" "${first_args[-1]}" "equals-form JSON report argument must be preserved"
assert_eq "--json-file=$requested_json_equals" "${second_args[-1]}" "equals-form JSON report count argument must be preserved"
assert_file_eq "$fake_json" "$requested_json_equals" "equals-form JSON report must be written"
assert_output_value todo-count 3 "$requested_equals_output"

# A report write failure keeps the CLI's failure behavior: no count, scanner exit code, and no extra scan rewrite.
reset_invocations
missing_report="$tmp_dir/missing-parent/report.json"
copy_failure_output="$tmp_dir/copy-failure-output"
set +e
INPUT_EXTRA_ARGS="--json-file $missing_report" run_action "$copy_failure_output" >"$tmp_dir/copy-failure-stdout" 2>"$tmp_dir/copy-failure-stderr"
copy_failure_exit="$?"
set -e
assert_eq "1" "$copy_failure_exit" "report write failure must fail the action"
assert_eq "2" "$(invocation_count)" "report write failure must use the legacy count path"
assert_output_value todo-count "" "$copy_failure_output"
assert_output_value exit-code 1 "$copy_failure_output"

# Values consumed by other flags are not mistaken for a requested JSON report path.
reset_invocations
ignore_pattern_json="$tmp_dir/ignore-pattern-output.json"
ignore_pattern_output="$tmp_dir/ignore-pattern-output"
INPUT_EXTRA_ARGS="--ignore-path --json-file=$ignore_pattern_json" run_action "$ignore_pattern_output" >"$tmp_dir/ignore-pattern-stdout" 2>"$tmp_dir/ignore-pattern-stderr"
assert_eq "1" "$(invocation_count)" "ignore-path value case must invoke the binary once"
[[ ! -e "$ignore_pattern_json" ]] || fail "ignore-path value must not be overwritten as a JSON report"
assert_output_value todo-count 3 "$ignore_pattern_output"

reset_invocations
repo_value_json="$tmp_dir/repo-value-output.json"
repo_value_output="$tmp_dir/repo-value-output"
INPUT_EXTRA_ARGS="-R --json-file=$repo_value_json" run_action "$repo_value_output" >"$tmp_dir/repo-value-stdout" 2>"$tmp_dir/repo-value-stderr"
assert_eq "1" "$(invocation_count)" "repo shorthand value case must invoke the binary once"
[[ ! -e "$repo_value_json" ]] || fail "repo shorthand value must not be overwritten as a JSON report"
assert_output_value todo-count 3 "$repo_value_output"

reset_invocations
clustered_repo_value_json="$tmp_dir/clustered-repo-value-output.json"
clustered_repo_value_output="$tmp_dir/clustered-repo-value-output"
INPUT_EXTRA_ARGS="-cR --json-file=$clustered_repo_value_json" run_action "$clustered_repo_value_output" >"$tmp_dir/clustered-repo-value-stdout" 2>"$tmp_dir/clustered-repo-value-stderr"
assert_eq "1" "$(invocation_count)" "clustered repo shorthand value case must invoke the binary once"
[[ ! -e "$clustered_repo_value_json" ]] || fail "clustered repo shorthand value must not be overwritten as a JSON report"
assert_output_value todo-count 3 "$clustered_repo_value_output"

# The internal --json-file arguments must precede a flag terminator so the CLI still parses them.
reset_invocations
terminator_stdout="$tmp_dir/terminator-stdout"
terminator_output="$tmp_dir/terminator-output"
INPUT_EXTRA_ARGS='--ignore NOTE --' run_action "$terminator_output" >"$terminator_stdout" 2>"$tmp_dir/terminator-stderr"
assert_eq "1" "$(invocation_count)" "flag terminator mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "--json-file" "${args[-3]}" "JSON sidecar flag must precede the flag terminator"
assert_eq "--" "${args[-1]}" "flag terminator must remain last"
assert_output_value todo-count 3 "$terminator_output"
assert_output_value exit-code 0 "$terminator_output"

# A -- consumed as another flag's value is not treated as the flag terminator.
reset_invocations
consumed_terminator_output="$tmp_dir/consumed-terminator-output"
INPUT_EXTRA_ARGS='--ignore-path --' run_action "$consumed_terminator_output" >"$tmp_dir/consumed-terminator-stdout" 2>"$tmp_dir/consumed-terminator-stderr"
assert_eq "1" "$(invocation_count)" "consumed terminator mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "--" "${args[-3]}" "consumed terminator must remain the ignore-path value"
assert_eq "--json-file" "${args[-2]}" "JSON sidecar flag must be appended after a consumed terminator"
assert_output_value todo-count 3 "$consumed_terminator_output"
assert_output_value exit-code 0 "$consumed_terminator_output"

# A trailing value-taking flag remains dangling so the CLI's original parse error is preserved.
reset_invocations
dangling_value_output="$tmp_dir/dangling-value-output"
INPUT_EXTRA_ARGS='--group-by' run_action "$dangling_value_output" >"$tmp_dir/dangling-value-stdout" 2>"$tmp_dir/dangling-value-stderr"
assert_eq "1" "$(invocation_count)" "dangling value mode must invoke the binary once"
mapfile -t args < <(args_for_invocation 1)
assert_eq "--json-file" "${args[-3]}" "JSON sidecar flag must precede a trailing value-taking flag"
assert_eq "--group-by" "${args[-1]}" "trailing value-taking flag must remain last"
assert_output_value todo-count 3 "$dangling_value_output"

# A scan that writes valid JSON and exits non-zero still propagates both the count and exit code.
reset_invocations
failing_stdout="$tmp_dir/failing-stdout"
failing_output="$tmp_dir/failing-output"
set +e
INPUT_COUNT=true FAKE_BINARY_EXIT_CODE=1 run_action "$failing_output" >"$failing_stdout" 2>"$tmp_dir/failing-stderr"
failing_exit="$?"
set -e
assert_eq "1" "$failing_exit" "scan exit code must be propagated"
assert_eq "1" "$(invocation_count)" "failing scan must invoke the binary once"
assert_output_value todo-count 3 "$failing_output"
assert_output_value exit-code 1 "$failing_output"

# Versions before --json-file keep the compatibility path, including the second count scan.
reset_invocations
legacy_stdout="$tmp_dir/legacy-stdout"
legacy_output="$tmp_dir/legacy-output"
RESOLVED_VERSION_UNDER_TEST=v1.2.0 run_action "$legacy_output" >"$legacy_stdout" 2>"$tmp_dir/legacy-stderr"
assert_eq "2" "$(invocation_count)" "versions before --json-file must retain the compatibility scan path"
mapfile -t first_legacy_args < <(args_for_invocation 1)
mapfile -t second_legacy_args < <(args_for_invocation 2)
assert_arg_absent "--json-file" "${first_legacy_args[@]}"
assert_arg_absent "--json-file" "${second_legacy_args[@]}"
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
  INPUT_COUNT=true \
  INPUT_NO_CI_FAIL=true \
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
