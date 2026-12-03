# shellcheck shell=bash disable=SC2034 # the scripts that source this use the constants
# Shared by resolve.sh and run.sh. Sourced, not executed.
#
# Both scripts must run on macOS's bash 3.2: no mapfile, no negative array
# subscripts, guard empty arrays with ${a[@]+"${a[@]}"}, and no EXIT traps
# (bash 3.2 exits 0 when `set -u` aborts a script that has one).

REPO="Suree33/gh-pr-todo"

# Release tags: vMAJOR.MINOR.PATCH with an optional suffix. Each VERSION_PART
# is canonical (no leading zeros), so v01 or v1.03 fail before any API call.
VERSION_PART='(0|[1-9][0-9]*)'
TAG_PATTERN="^v${VERSION_PART}\\.${VERSION_PART}\\.${VERSION_PART}([.-][0-9A-Za-z.-]+)?\$"
STABLE_TAG_PATTERN="^v${VERSION_PART}\\.${VERSION_PART}\\.${VERSION_PART}\$"

fail() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

is_true() {
  case "$1" in
    true | TRUE | True | 1 | yes | YES | Yes | y | Y | on | ON | On) return 0 ;;
    *) return 1 ;;
  esac
}
