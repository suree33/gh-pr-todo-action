#!/usr/bin/env bash
set -Eeuo pipefail

REPO="Suree33/gh-pr-todo"

# Accepted `version` input forms: empty or `latest` (newest release), an exact
# tag, a major range, or a minor range. Ranges are opt-in pins; version numbers
# are canonical (no leading zeros), so v01 or v1.03 fail before any API call
# instead of resolving to a surprising tag.
NUMBER='(0|[1-9][0-9]*)'
TAG_PATTERN="^v${NUMBER}\\.${NUMBER}\\.${NUMBER}([.-][0-9A-Za-z.-]+)?\$"
MAJOR_PATTERN="^v${NUMBER}\$"
MINOR_PATTERN="^v${NUMBER}\\.${NUMBER}\$"

fail() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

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

# True when release tag $1 is newer than release tag $2. Both are vX.Y.Z, so
# the parts compare numerically (base 10, so a leading zero is not octal):
# v1.10.0 is newer than v1.9.0.
version_gt() {
  local left_major left_minor left_patch
  local right_major right_minor right_patch
  local newer=1

  IFS=. read -r left_major left_minor left_patch right_major right_minor right_patch \
    <<<"${1#v}.${2#v}"

  if ((10#$left_major != 10#$right_major)); then
    ((10#$left_major > 10#$right_major)) && newer=0
  elif ((10#$left_minor != 10#$right_minor)); then
    ((10#$left_minor > 10#$right_minor)) && newer=0
  else
    ((10#$left_patch > 10#$right_patch)) && newer=0
  fi

  return "$newer"
}

# Print the highest stable (non-draft, non-prerelease) release tag inside the
# requested vMAJOR or vMAJOR.MINOR range.
resolve_range() {
  local range="$1"
  local pattern=""
  local tag=""
  local best=""
  local tags=""

  if [[ "$range" =~ ^v([0-9]+)$ ]]; then
    pattern="^v${BASH_REMATCH[1]}\\.${NUMBER}\\.${NUMBER}$"
  elif [[ "$range" =~ ^v([0-9]+)\.([0-9]+)$ ]]; then
    pattern="^v${BASH_REMATCH[1]}\\.${BASH_REMATCH[2]}\\.${NUMBER}$"
  else
    fail "version range must look like v2 or v2.0 (got '${range}')"
  fi

  # gh applies --jq to each page and prints the results in page order, so this
  # yields one tag per line across all release pages.
  tags="$(gh api --paginate "repos/${REPO}/releases?per_page=100" \
    --jq '.[] | select(.draft == false and .prerelease == false) | .tag_name')" ||
    fail "failed to list gh-pr-todo releases"

  while IFS= read -r tag; do
    [[ "$tag" =~ $pattern ]] || continue
    if [[ -z "$best" ]] || version_gt "$tag" "$best"; then
      best="$tag"
    fi
  done <<<"$tags"

  if [[ -z "$best" ]]; then
    fail "no stable gh-pr-todo release matches ${range}"
  fi

  printf '%s\n' "$best"
}

if [[ -z "${GITHUB_OUTPUT:-}" ]]; then
  fail "GITHUB_OUTPUT is not set"
fi

platform="$(detect_platform)"
asset="$platform"
if [[ "$platform" == windows-* ]]; then
  asset="${asset}.exe"
fi

requested="${INPUT_VERSION:-}"
if [[ -z "$requested" ]]; then
  requested="latest"
fi

resolved_tag=""
if [[ "$requested" == "latest" ]]; then
  endpoint="repos/${REPO}/releases/latest"
elif [[ "$requested" =~ $TAG_PATTERN ]]; then
  endpoint="repos/${REPO}/releases/tags/${requested}"
elif [[ "$requested" =~ $MAJOR_PATTERN ]] || [[ "$requested" =~ $MINOR_PATTERN ]]; then
  resolved_tag="$(resolve_range "$requested")"
  endpoint="repos/${REPO}/releases/tags/${resolved_tag}"
else
  printf -v shown '%q' "$requested"
  fail "version must be 'latest', an exact tag such as v2.0.0, a major range such as v2, or a minor range such as v2.0 (got ${shown})"
fi

if ! release_info="$(gh api "$endpoint" --jq ".tag_name as \$tag | .assets[] | select(.name == \"${asset}\") | [\$tag, .name, .digest] | @tsv")"; then
  if [[ -n "$resolved_tag" ]]; then
    fail "failed to resolve the gh-pr-todo release for '${requested}' (range resolved to ${resolved_tag})"
  fi
  fail "failed to resolve the gh-pr-todo release for '${requested}'"
fi

IFS=$'\t' read -r version resolved_asset digest <<<"$release_info"
if [[ -z "$version" || -z "$resolved_asset" ]]; then
  fail "release asset ${asset} was not found"
fi
if [[ ! "$version" =~ $TAG_PATTERN ]]; then
  fail "resolved release has an unsupported tag: ${version}"
fi
if [[ "$resolved_asset" != "$asset" ]]; then
  fail "resolved release returned an unexpected asset: ${resolved_asset}"
fi
if [[ ! "$digest" =~ ^sha256:[0-9a-fA-F]{64}$ ]]; then
  fail "release asset ${asset} does not provide a valid SHA-256 digest"
fi

{
  printf 'version=%s\n' "$version"
  printf 'platform=%s\n' "$platform"
  printf 'asset=%s\n' "$resolved_asset"
  printf 'digest=%s\n' "$(printf '%s' "$digest" | tr '[:upper:]' '[:lower:]')"
} >>"$GITHUB_OUTPUT"

printf 'Resolved gh-pr-todo %s (%s)\n' "$version" "$platform" >&2
