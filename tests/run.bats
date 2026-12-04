#!/usr/bin/env bats
# scripts/run.sh: inputs + resolved release -> verified binary, CLI run, outputs.

setup() {
  load test_helper
  common_setup
  export INPUT_PR_NUMBER=42 INPUT_REPOSITORY=owner/repo
  export RESOLVED_VERSION=v2.0.0 RESOLVED_PLATFORM=linux-amd64 RESOLVED_ASSET=linux-amd64
  EXPECTED_DIGEST="sha256:$(sha256 "$FAKE_CLI")"
  export EXPECTED_DIGEST
  export CACHE_PATH="$RUNNER_TEMP/cache"
}

run_action() {
  run bash "$REPO_ROOT/scripts/run.sh"
}

# The single argv line the CLI was started with, as logged by fakes/gh-pr-todo.
cli_call() {
  calls gh-pr-todo | sed -n "${1:-1}p"
}

# "passes" if the first CLI call has the argument(s) $1, else "omits".
passes() {
  if [[ " $(cli_call) " == *" $1 "* ]]; then echo passes; else echo omits; fi
}

# --- inputs -> CLI arguments --------------------------------------------------

@test "passes the PR and repository, and nothing else, by default" {
  run_action
  assert_success
  assert_regex "$(cli_call)" '^gh-pr-todo 42 --repo owner/repo --json-file [^ ]+$'
}

@test "maps each input to its CLI flag, with extra-args after them" {
  INPUT_GROUP_BY=file INPUT_NAME_ONLY=true INPUT_COUNT=true \
    INPUT_SEVERITY=error=FIXME INPUT_IGNORE=NOTE INPUT_NO_CI_FAIL=true \
    INPUT_EXTRA_ARGS='--use-head-config' run_action
  assert_success
  local flag
  for flag in '--repo owner/repo' '--group-by file' --name-only --count \
    '--severity error=FIXME' '--ignore NOTE' --no-ci-fail; do
    assert_equal "$(passes "$flag") $flag" "passes $flag"
  done
  assert_regex "$(cli_call)" '^gh-pr-todo 42 .* --use-head-config --json-file [^ ]+$'
}

@test "boolean inputs accept the usual spellings of true" {
  local value
  for value in true TRUE True 1 yes Yes on ON y false no 0 ""; do
    : >"$FAKE_LOG"
    INPUT_COUNT="$value" run_action
    case "$value" in
      false | no | 0 | "") assert_equal "count: '$value' $status $(passes --count)" "count: '$value' 0 omits" ;;
      *) assert_equal "count: '$value' $status $(passes --count)" "count: '$value' 0 passes" ;;
    esac
  done
}

@test "extra-args are split on whitespace with no quote or glob processing" {
  INPUT_EXTRA_ARGS='--ignore-path vendor/**  "two words"' run_action
  assert_success
  assert_regex "$(cli_call)" ' --ignore-path vendor/\\\*\\\* \\"two words\\" --json-file '
}

@test "extra-args may span several lines" {
  INPUT_EXTRA_ARGS=$'--ignore-path vendor/**\n--use-head-config' run_action
  assert_success
  assert_regex "$(cli_call)" ' --use-head-config '
}

@test "whitespace-only extra-args add no arguments" {
  INPUT_EXTRA_ARGS=$' \n ' run_action
  assert_success
  assert_regex "$(cli_call)" '^gh-pr-todo 42 --repo owner/repo --json-file [^ ]+$'
  assert_equal "$(step_output exit-code)" 0
}

@test "fails without a PR number" {
  INPUT_PR_NUMBER="" run_action
  assert_failure
  assert_output --partial "Error: PR number, URL, or branch is required"
}

# --- outputs ------------------------------------------------------------------

@test "prints the CLI output and reports todo-count from one scan" {
  FAKE_TODOS=5 run_action
  assert_success
  assert_output --partial "Found 5 TODO-style comment(s)"
  assert_equal "$(step_output todo-count)" 5
  assert_equal "$(step_output exit-code)" 0
  assert_equal "$(call_count gh-pr-todo)" 1
}

@test "machine-readable output modes reach the log unchanged" {
  FAKE_TODOS=2 INPUT_EXTRA_ARGS=--json run_action
  assert_success
  assert_line '  "count": 2,'
  assert_equal "$(step_output todo-count)" 2
}

@test "error-level TODOs fail the step and still report the count" {
  local version
  for version in v2.0.0 v1.2.0; do
    : >"$GITHUB_OUTPUT"
    RESOLVED_VERSION="$version" FAKE_CI_FAIL=1 FAKE_TODOS=4 run_action
    assert_equal "$version: status $status, exit-code $(step_output exit-code), todo-count $(step_output todo-count)" \
      "$version: status 1, exit-code 1, todo-count 4"
  done
}

@test "no-ci-fail keeps error-level TODOs from failing the step" {
  INPUT_NO_CI_FAIL=true FAKE_CI_FAIL=1 run_action
  assert_success
  assert_equal "$(step_output exit-code)" 0
}

@test "todo-count is read by key, whatever the JSON layout or finding text" {
  FAKE_JSON_COMPACT=1 FAKE_TODOS=6 run_action
  assert_success
  assert_equal "$(step_output todo-count)" 6
}

@test "the --json-file report goes before a -- terminator" {
  FAKE_TODOS=7 INPUT_EXTRA_ARGS='--ignore NOTE --' run_action
  assert_success
  assert_equal "$(step_output todo-count)" 7
}

@test "a -- consumed as a flag value is not a terminator" {
  FAKE_TODOS=7 INPUT_EXTRA_ARGS='--ignore-path --' run_action
  assert_success
  assert_equal "$(step_output todo-count)" 7
}

@test "a trailing flag with no value still gets the CLI's own error" {
  INPUT_EXTRA_ARGS='--group-by' run_action
  assert_failure
  assert_output --partial "flag needs an argument: --group-by"
}

# gh-pr-todo's only short flags are -c (--count), -h (--help) and -R
# (--repo); -R takes the next argument only when it ends its cluster.
@test "flag values that look like --json-file are left alone" {
  local flag
  for flag in --ignore-path -R -cR; do
    : >"$GITHUB_OUTPUT" && : >"$FAKE_LOG"
    FAKE_TODOS=2 INPUT_EXTRA_ARGS="$flag --json-file=$BATS_TEST_TMPDIR/user.json" run_action
    assert_equal "$flag: status $status, todo-count $(step_output todo-count), scans $(call_count gh-pr-todo)" \
      "$flag: status 0, todo-count 2, scans 1"
  done
  assert [ ! -e "$BATS_TEST_TMPDIR/user.json" ]
}

@test "a value attached to -R does not take the next argument" {
  FAKE_TODOS=2 INPUT_EXTRA_ARGS="-Rowner/other --json-file $BATS_TEST_TMPDIR/user.json" run_action
  assert_success
  assert [ -s "$BATS_TEST_TMPDIR/user.json" ]
}

@test "a user --json-file report is written and counted" {
  local form
  for form in "--json-file $BATS_TEST_TMPDIR/report.json" "--json-file=$BATS_TEST_TMPDIR/report.json"; do
    rm -f "$BATS_TEST_TMPDIR/report.json"
    : >"$GITHUB_OUTPUT"
    : >"$FAKE_LOG"
    FAKE_TODOS=4 INPUT_EXTRA_ARGS="$form" run_action
    assert_equal "$form: status $status, report $([[ -s "$BATS_TEST_TMPDIR/report.json" ]] && echo written), todo-count $(step_output todo-count), scans $(call_count gh-pr-todo)" \
      "$form: status 0, report written, todo-count 4, scans 1"
  done
}

@test "a user --json-file that already exists is not counted when the scan fails" {
  printf '{\n  "count": 99,\n  "todos": []\n}\n' >"$BATS_TEST_TMPDIR/report.json"
  FAKE_EXIT=2 INPUT_EXTRA_ARGS="--json-file $BATS_TEST_TMPDIR/report.json" run_action
  assert_failure 2
  assert_equal "$(step_output todo-count)" ""
}

@test "a report that cannot be written fails the step with no count" {
  INPUT_EXTRA_ARGS="--json-file $BATS_TEST_TMPDIR/missing/report.json" run_action
  assert_failure 1
  assert_equal "$(step_output todo-count)" ""
  assert_equal "$(step_output exit-code)" 1
}

@test "v1.3.0 is the first release counted from a single scan" {
  RESOLVED_VERSION=v1.3.0 FAKE_TODOS=4 run_action
  assert_success
  assert_equal "$(step_output todo-count)" 4
  assert_equal "$(call_count gh-pr-todo)" 1
}

@test "releases before v1.3 get todo-count from a second, count-only scan" {
  RESOLVED_VERSION=v1.2.0 FAKE_TODOS=4 run_action
  assert_success
  assert_equal "$(step_output todo-count)" 4
  assert_equal "$(call_count gh-pr-todo)" 2
  assert_regex "$(cli_call 2)" ' --count --no-ci-fail$'
  refute_regex "$(calls gh-pr-todo)" '--json-file'
}

@test "a count-only scan that prints more than a number gives no todo-count" {
  RESOLVED_VERSION=v1.2.0 FAKE_COUNT_OUTPUT='4 TODOs' run_action
  assert_success
  assert_equal "$(step_output todo-count)" ""
  assert_equal "$(step_output exit-code)" 0
}

@test "on releases before v1.3, numeric file names are not taken for the count" {
  RESOLVED_VERSION=v1.2.0 INPUT_NAME_ONLY=true FAKE_FILES='src/a.go 2024' FAKE_TODOS=2 run_action
  assert_success
  assert_equal "$(step_output todo-count)" 2
  assert_equal "$(call_count gh-pr-todo)" 2
}

@test "on releases before v1.3, name-only output is not taken for the count even with count on" {
  RESOLVED_VERSION=v1.2.0 INPUT_COUNT=true INPUT_NAME_ONLY=true FAKE_FILES=2024 FAKE_TODOS=2 run_action
  assert_success
  assert_equal "$(step_output todo-count)" 2
  assert_equal "$(call_count gh-pr-todo)" 2
}

@test "on releases before v1.3, count output that is more than a number is not the count" {
  RESOLVED_VERSION=v1.2.0 INPUT_COUNT=true FAKE_COUNT_OUTPUT='4 TODOs' run_action
  assert_success
  assert_equal "$(step_output todo-count)" ""
  assert_equal "$(call_count gh-pr-todo)" 2
}

@test "on releases before v1.3, count takes todo-count from the scan itself" {
  RESOLVED_VERSION=v1.2.0 INPUT_COUNT=true FAKE_CI_FAIL=1 FAKE_TODOS=4 run_action
  assert_failure 1
  assert_line 4
  assert_equal "$(step_output todo-count)" 4
  assert_equal "$(call_count gh-pr-todo)" 1
}

@test "a scan that errors out fails the step with no count" {
  local version scans
  # Only releases without --json-file try a count-only scan afterwards.
  while read -r version scans; do
    : >"$GITHUB_OUTPUT" && : >"$FAKE_LOG"
    RESOLVED_VERSION="$version" FAKE_EXIT=2 run_action
    assert_equal "$version: status $status, exit-code $(step_output exit-code), todo-count $(step_output todo-count), scans $(call_count gh-pr-todo)" \
      "$version: status 2, exit-code 2, todo-count , scans $scans"
  done <<'RELEASES'
v2.0.0 1
v1.2.0 2
RELEASES
}

@test "prerelease tags at or above v1.3 use a single scan" {
  RESOLVED_VERSION=v2.1.0-rc.1 FAKE_TODOS=4 run_action
  assert_success
  assert_equal "$(step_output todo-count)" 4
  assert_equal "$(call_count gh-pr-todo)" 1
}

# --- binary download, verification and cache ----------------------------------

@test "downloads the release asset into the cache and runs it" {
  run_action
  assert_success
  assert_equal "$(calls curl)" "curl https://github.com/Suree33/gh-pr-todo/releases/download/v2.0.0/linux-amd64"
  assert_equal "$(sha256 "$CACHE_PATH/gh-pr-todo")" "${EXPECTED_DIGEST#sha256:}"
  assert_equal "$(call_count gh-pr-todo)" 1
}

@test "reuses a verified cached binary without downloading" {
  mkdir -p "$CACHE_PATH" && cp "$FAKE_CLI" "$CACHE_PATH/gh-pr-todo"
  run_action
  assert_success
  assert_output --partial "Using verified cached gh-pr-todo v2.0.0 (linux-amd64)"
  assert_equal "$(call_count curl)" 0
}

@test "makes a verified cached binary executable again" {
  mkdir -p "$CACHE_PATH" && cp "$FAKE_CLI" "$CACHE_PATH/gh-pr-todo"
  chmod -x "$CACHE_PATH/gh-pr-todo"
  run_action
  assert_success
  assert_equal "$(call_count curl)" 0
  assert_equal "$(call_count gh-pr-todo)" 1
}

@test "replaces a cached binary whose digest does not match" {
  mkdir -p "$CACHE_PATH" && printf 'tampered\n' >"$CACHE_PATH/gh-pr-todo"
  run_action
  assert_success
  assert_output --partial "Discarding cached binary with an invalid digest"
  assert_equal "$(sha256 "$CACHE_PATH/gh-pr-todo")" "${EXPECTED_DIGEST#sha256:}"
}

@test "never installs or runs a download whose digest does not match" {
  printf 'tampered\n' >"$BATS_TEST_TMPDIR/tampered"
  FAKE_RELEASE_ASSET="$BATS_TEST_TMPDIR/tampered" run_action
  assert_failure
  assert_output --partial "Error: downloaded binary failed integrity verification"
  assert [ ! -e "$CACHE_PATH/gh-pr-todo" ]
  assert_equal "$(call_count gh-pr-todo)" 0
}

@test "a failed download fails the step and names the URL" {
  FAKE_CURL_FAIL=1 run_action
  assert_failure
  assert_output --partial "Error: failed to download https://github.com/Suree33/gh-pr-todo/releases/download/v2.0.0/linux-amd64"
}

@test "without a cache path the binary is used once and removed" {
  CACHE_PATH="" run_action
  assert_success
  assert_equal "$(call_count gh-pr-todo)" 1
  assert_equal "$(find "$RUNNER_TEMP" -mindepth 1)" ""
}

@test "Windows releases install gh-pr-todo.exe" {
  RESOLVED_PLATFORM=windows-amd64 RESOLVED_ASSET=windows-amd64.exe run_action
  assert_success
  assert_equal "$(calls curl)" "curl https://github.com/Suree33/gh-pr-todo/releases/download/v2.0.0/windows-amd64.exe"
  assert [ -x "$CACHE_PATH/gh-pr-todo.exe" ]
}
