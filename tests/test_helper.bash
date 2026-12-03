# Shared setup for the bats suites. Each test gets a private GITHUB_OUTPUT,
# call log, and fake release download, so tests never depend on each other.

bats_require_minimum_version 1.5.0
load lib/bats-support/load
load lib/bats-assert/load

# shellcheck disable=SC2034 # read by the .bats files
REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
FAKE_CLI="$BATS_TEST_DIRNAME/fakes/gh-pr-todo"

common_setup() {
  PATH="$BATS_TEST_DIRNAME/fakes:$PATH"
  export FAKE_FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  export FAKE_LOG="$BATS_TEST_TMPDIR/calls"
  export FAKE_RELEASE_ASSET="$FAKE_CLI"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/github-output"
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/runner-temp"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  export FAKE_UNAME_S=Linux FAKE_UNAME_M=x86_64
  : >"$FAKE_LOG"
  : >"$GITHUB_OUTPUT"
  mkdir -p "$RUNNER_TEMP" "$TMPDIR"
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

step_output() {
  sed -n "s/^$1=//p" "$GITHUB_OUTPUT"
}

# Lines of the call log written by fakes/gh, fakes/curl and fakes/gh-pr-todo.
calls() {
  if [[ $# -eq 0 ]]; then
    cat "$FAKE_LOG"
  else
    grep -- "^$1 " "$FAKE_LOG" || true
  fi
}

call_count() {
  calls "$1" | grep -c . || true
}
