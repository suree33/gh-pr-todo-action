#!/usr/bin/env bash
# Resolve the `version` input to one gh-pr-todo release asset for this runner.
# Outputs: version, platform, asset, digest, and cache-path (empty when the
# `cache` input is off).
set -Eeuo pipefail
# shellcheck source=scripts/lib.sh
source "${BASH_SOURCE[0]%/*}/lib.sh"

STABLE_TAG_PATTERN="^v${VERSION_PART}\\.${VERSION_PART}\\.${VERSION_PART}\$"
MAJOR_PATTERN="^v${VERSION_PART}\$"
MINOR_PATTERN="^v${VERSION_PART}\\.${VERSION_PART}\$"

detect_platform() {
  local os arch

  case "$(uname -s)" in
    Linux*) os=linux ;;
    Darwin*) os=darwin ;;
    MINGW* | MSYS* | CYGWIN*) os=windows ;;
    *) fail "unsupported OS: $(uname -s)" ;;
  esac

  case "$(uname -m)" in
    x86_64 | amd64) arch=amd64 ;;
    aarch64 | arm64) arch=arm64 ;;
    armv6* | armv7* | arm) arch=arm ;;
    i386 | i686) arch=386 ;;
    *) fail "unsupported architecture: $(uname -m)" ;;
  esac

  printf '%s-%s\n' "$os" "$arch"
}

# Print the newest stable (non-draft, non-prerelease) release in the range $1
# (vMAJOR or vMAJOR.MINOR), comparing each version part numerically. Pure bash:
# on Windows, `sort` can resolve to System32's sort.exe, which has no -k.
resolve_range() {
  local range="$1" tags tag newest="" minor patch best_minor=0 best_patch=0

  # gh applies --jq per page, so this is one tag per line across all pages.
  tags="$(gh api --paginate "repos/${REPO}/releases?per_page=100" \
    --jq '.[] | select(.draft == false and .prerelease == false) | .tag_name')" ||
    fail "failed to list gh-pr-todo releases"

  # Every tag in the range has the same major, so minor and patch decide.
  while IFS= read -r tag; do
    [[ "$tag" =~ $STABLE_TAG_PATTERN && "$tag" == "$range".* ]] || continue
    minor="${BASH_REMATCH[2]}" patch="${BASH_REMATCH[3]}"
    if [[ -z "$newest" ]] || ((minor > best_minor || (minor == best_minor && patch > best_patch))); then
      newest="$tag" best_minor="$minor" best_patch="$patch"
    fi
  done <<<"$tags"
  [[ -n "$newest" ]] || fail "no stable gh-pr-todo release matches ${range}"
  printf '%s\n' "$newest"
}

platform="$(detect_platform)"
asset="$platform"
[[ "$platform" != windows-* ]] || asset="${platform}.exe"

requested="${INPUT_VERSION:-latest}"
range_tag=""
if [[ "$requested" == latest ]]; then
  endpoint="repos/${REPO}/releases/latest"
elif [[ "$requested" =~ $TAG_PATTERN ]]; then
  endpoint="repos/${REPO}/releases/tags/${requested}"
elif [[ "$requested" =~ $MAJOR_PATTERN || "$requested" =~ $MINOR_PATTERN ]]; then
  range_tag="$(resolve_range "$requested")"
  endpoint="repos/${REPO}/releases/tags/${range_tag}"
else
  printf -v shown '%q' "$requested"
  fail "version must be 'latest', an exact tag such as v2.0.0, a major range such as v2, or a minor range such as v2.0 (got ${shown})"
fi

release="$(gh api "$endpoint" \
  --jq ".tag_name as \$tag | .assets[] | select(.name == \"${asset}\") | [\$tag, .digest] | @tsv")" ||
  fail "failed to resolve the gh-pr-todo release for '${requested}'${range_tag:+ (range resolved to ${range_tag})}"

IFS=$'\t' read -r version digest <<<"$release"
[[ -n "$version" ]] || fail "release asset ${asset} was not found"
# `latest` returns whatever tag upstream published, and run.sh and the cache
# path are built from it.
[[ "$version" =~ $TAG_PATTERN ]] || fail "resolved release has an unsupported tag: ${version}"
[[ "$digest" =~ ^sha256:[0-9a-fA-F]{64}$ ]] ||
  fail "release asset ${asset} does not provide a valid SHA-256 digest"

cache_path=""
if is_true "${INPUT_CACHE:-true}"; then
  cache_path="${RUNNER_TEMP}/gh-pr-todo/${version}/${platform}"
fi

{
  printf 'version=%s\n' "$version"
  printf 'platform=%s\n' "$platform"
  printf 'asset=%s\n' "$asset"
  printf 'digest=%s\n' "$(printf '%s' "$digest" | tr '[:upper:]' '[:lower:]')"
  printf 'cache-path=%s\n' "$cache_path"
} >>"$GITHUB_OUTPUT"

printf 'Resolved gh-pr-todo %s (%s)\n' "$version" "$platform" >&2
