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
  assert_regex "$(cli_call)" '^gh-pr-todo 42 --repo owner/repo --group-by file --name-only --count --severity error=FIXME --ignore NOTE --no-ci-fail --use-head-config --json-file [^ ]+$'
}

@test "boolean inputs accept the usual spellings of true" {
  local value
  for value in true TRUE True 1 yes Yes on ON y; do
    INPUT_COUNT="$value" run_action
    assert_success
  done
  for value in false no 0 ""; do
    INPUT_COUNT="$value" run_action
    assert_success
  done
  assert_equal "$(calls gh-pr-todo | grep -c -- ' --count')" 9
}

@test "extra-args are split on whitespace with no quote or glob processing" {
  INPUT_EXTRA_ARGS='--ignore-path vendor/**  "two words"' run_action
  assert_success
  assert_regex "$(cli_call)" ' --ignore-path vendor/\\\*\\\* \\"two words\\" --json-file '
}

@test "requires a PR number" {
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
    assert_failure 1
    assert_equal "$version: $(step_output exit-code) $(step_output todo-count)" "$version: 1 4"
  done
}

@test "no-ci-fail keeps error-level TODOs from failing the step" {
  INPUT_NO_CI_FAIL=true FAKE_CI_FAIL=1 run_action
  assert_success
  assert_equal "$(step_output exit-code)" 0
}

@test "the JSON sidecar goes before a -- terminator" {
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

@test "flag values that look like --json-file are left alone" {
  local extra
  for extra in "--ignore-path --json-file=$BATS_TEST_TMPDIR/a.json" \
    "-R --json-file=$BATS_TEST_TMPDIR/a.json" "-cR --json-file=$BATS_TEST_TMPDIR/a.json"; do
    FAKE_TODOS=2 INPUT_EXTRA_ARGS="$extra" run_action
    assert_success
    assert_equal "$(step_output todo-count | tail -n 1)" 2
  done
  assert [ ! -e "$BATS_TEST_TMPDIR/a.json" ]
  assert_equal "$(call_count gh-pr-todo)" 3
}

@test "a user --json-file report is written and counted" {
  local form
  for form in "--json-file $BATS_TEST_TMPDIR/report.json" "--json-file=$BATS_TEST_TMPDIR/report.json"; do
    rm -f "$BATS_TEST_TMPDIR/report.json"
    : >"$GITHUB_OUTPUT"
    FAKE_TODOS=4 INPUT_EXTRA_ARGS="$form" run_action
    assert_success
    assert [ -s "$BATS_TEST_TMPDIR/report.json" ]
    assert_equal "$(step_output todo-count)" 4
  done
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
  refute_regex "$(calls gh-pr-todo)" '--json-file'
}

@test "a scan that errors out fails the step with no count" {
  local version
  for version in v2.0.0 v1.2.0; do
    : >"$GITHUB_OUTPUT"
    RESOLVED_VERSION="$version" FAKE_EXIT=2 run_action
    assert_failure 2
    assert_equal "$version: $(step_output exit-code) $(step_output todo-count)" "$version: 2 "
  done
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

@test "reports a failed download" {
  FAKE_CURL_FAIL=1 run_action
  assert_failure
  assert_output --partial "Error: failed to download https://github.com/Suree33/gh-pr-todo/releases/download/v2.0.0/linux-amd64"
}

@test "with cache off the binary is used once and removed" {
  INPUT_CACHE=false run_action
  assert_success
  assert_equal "$(call_count gh-pr-todo)" 1
  assert [ ! -e "$CACHE_PATH" ]
  assert_equal "$(find "$TMPDIR" -mindepth 1)" ""
}

@test "Windows releases install gh-pr-todo.exe" {
  RESOLVED_PLATFORM=windows-amd64 RESOLVED_ASSET=windows-amd64.exe run_action
  assert_success
  assert_equal "$(calls curl)" "curl https://github.com/Suree33/gh-pr-todo/releases/download/v2.0.0/windows-amd64.exe"
  assert [ -x "$CACHE_PATH/gh-pr-todo.exe" ]
}
