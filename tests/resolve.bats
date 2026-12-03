#!/usr/bin/env bats
# scripts/resolve.sh: `version` input + host platform -> release outputs.

setup() {
  load test_helper
  common_setup
}

resolve() {
  INPUT_VERSION="$1" run bash "$REPO_ROOT/scripts/resolve.sh"
}

resolves() {
  resolve "$1"
  assert_success
  assert_equal "$(step_output version)" "$2"
}

@test "empty version resolves the latest release" { resolves "" v2.1.0; }
@test "latest resolves the latest release" { resolves latest v2.1.0; }
@test "major range picks the newest stable release in that major" { resolves v2 v2.1.0; }
@test "major range compares numerically and skips drafts and prereleases" { resolves v1 v1.10.0; }
@test "minor range reads every page of releases" { resolves v1.3 v1.3.10; }
@test "minor range resolves to its only release" { resolves v2.0 v2.0.0; }
@test "exact tag resolves itself" { resolves v1.3.9 v1.3.9; }
@test "exact prerelease tag resolves itself" { resolves v2.0.0-rc.1 v2.0.0-rc.1; }

@test "outputs the asset and its digest for the host platform" {
  resolve v2.0.0
  assert_success
  assert_equal "$(step_output platform)" linux-amd64
  assert_equal "$(step_output asset)" linux-amd64
  assert_equal "$(step_output digest)" \
    "$(jq -r '.[] | select(.tag_name == "v2.0.0") | .assets[0].digest' "$FAKE_FIXTURES/releases-page-1.json")"
}

@test "caches by resolved version and platform unless cache is off" {
  local value
  for value in true yes on 1 ""; do
    : >"$GITHUB_OUTPUT"
    INPUT_CACHE="$value" resolve v2
    assert_equal "cache: '$value' -> $status $(step_output cache-path)" \
      "cache: '$value' -> 0 $RUNNER_TEMP/gh-pr-todo/v2.1.0/linux-amd64"
  done
  for value in false no off 0; do
    : >"$GITHUB_OUTPUT"
    INPUT_CACHE="$value" resolve v2
    assert_equal "cache: '$value' -> $status $(step_output cache-path)" "cache: '$value' -> 0 "
  done
}

@test "lowercases the release digest" {
  resolve v1.1.7
  assert_success
  assert_equal "$(step_output digest)" \
    "$(jq -r '.[] | select(.tag_name == "v1.1.7") | .assets[0].digest | ascii_downcase' "$FAKE_FIXTURES"/releases-page-*.json)"
  refute_regex "$(step_output digest)" '[A-F]'
}

@test "maps each supported host to its release asset" {
  while read -r os arch platform asset; do
    : >"$GITHUB_OUTPUT"
    FAKE_UNAME_S="$os" FAKE_UNAME_M="$arch" resolve latest
    assert_equal "$os $arch -> $status $(step_output platform) $(step_output asset)" "$os $arch -> 0 $platform $asset"
  done <<'HOSTS'
Linux x86_64 linux-amd64 linux-amd64
Linux aarch64 linux-arm64 linux-arm64
Linux armv7l linux-arm linux-arm
Linux armv6l linux-arm linux-arm
Linux i686 linux-386 linux-386
Darwin arm64 darwin-arm64 darwin-arm64
Darwin x86_64 darwin-amd64 darwin-amd64
MINGW64_NT-10.0-26100 x86_64 windows-amd64 windows-amd64.exe
MSYS_NT-10.0-26100 arm64 windows-arm64 windows-arm64.exe
CYGWIN_NT-10.0 i686 windows-386 windows-386.exe
HOSTS
}

@test "rejects an unsupported OS" {
  FAKE_UNAME_S=SunOS resolve latest
  assert_failure
  assert_output --partial "Error: unsupported OS: SunOS"
}

@test "rejects an unsupported architecture" {
  FAKE_UNAME_M=riscv64 resolve latest
  assert_failure
  assert_output --partial "Error: unsupported architecture: riscv64"
}

@test "rejects malformed versions before calling the API" {
  local version
  for version in 1.3.0 v1.3.0- v1.x main LATEST " v1" v01 v1.03 v01.2.3 v2.0.0- v1.2.3.4; do
    resolve "$version"
    assert_equal "'$version': status $status, $(grep -c "version must be 'latest', an exact tag such as v2.0.0, a major range such as v2, or a minor range such as v2.0" <<<"$output") usage error" \
      "'$version': status 1, 1 usage error"
  done
  assert_equal "$(call_count gh)" 0
}

@test "quotes untrusted input so it cannot forge a workflow command" {
  resolve $'v1\n::error::forged'
  assert_failure
  refute_line --regexp '^::error::'
}

@test "reports a range with no stable release" {
  resolve v9
  assert_failure
  assert_output --partial "Error: no stable gh-pr-todo release matches v9"
}

@test "reports a failed release listing" {
  FAKE_GH_FAIL='*/releases?per_page=100' resolve v2
  assert_failure
  assert_output --partial "Error: failed to list gh-pr-todo releases"
}

@test "names the tag a range resolved to when fetching it fails" {
  FAKE_GH_FAIL='*/releases/tags/*' resolve v1.3
  assert_failure
  assert_output --partial "range resolved to v1.3.10"
}

@test "reports an unknown exact tag" {
  resolve v3.0.0
  assert_failure
  assert_output --partial "Error: failed to resolve the gh-pr-todo release for 'v3.0.0'"
}

@test "reports a release without an asset for the host" {
  resolve v1.0.0
  assert_failure
  assert_output --partial "Error: release asset linux-amd64 was not found"
}

@test "reports a release asset without a digest" {
  resolve v1.0.1
  assert_failure
  assert_output --partial "Error: release asset linux-amd64 does not provide a valid SHA-256 digest"
}
