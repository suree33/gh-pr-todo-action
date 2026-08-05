#!/usr/bin/env bash
set -Eeuo pipefail

REPO="Suree33/gh-pr-todo"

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

if [[ -z "${GITHUB_OUTPUT:-}" ]]; then
  fail "GITHUB_OUTPUT is not set"
fi

platform="$(detect_platform)"
asset="$platform"
if [[ "$platform" == windows-* ]]; then
  asset="${asset}.exe"
fi

if [[ -n "${INPUT_VERSION:-}" ]]; then
  if [[ ! "$INPUT_VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
    fail "version must be a release tag such as v1.1.7"
  fi
  endpoint="repos/${REPO}/releases/tags/${INPUT_VERSION}"
else
  endpoint="repos/${REPO}/releases/latest"
fi

release_info="$(gh api "$endpoint" --jq ".tag_name as \$tag | .assets[] | select(.name == \"${asset}\") | [\$tag, .name, .digest] | @tsv")" || fail "failed to resolve the gh-pr-todo release"

IFS=$'\t' read -r version resolved_asset digest <<<"$release_info"
if [[ -z "$version" || -z "$resolved_asset" ]]; then
  fail "release asset ${asset} was not found"
fi
if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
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
