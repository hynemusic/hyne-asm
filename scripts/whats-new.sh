#!/bin/sh
# Prints a version's list from WHATSNEW.md for the release text; fails when there is none, so no release goes out without.
#   scripts/whats-new.sh 1.2.3
set -eu
LIST="$(awk -v v="## ${1:?version}" '{ sub(/\r$/, "") } $0 == v { on = 1; next } /^## / { on = 0 } on && /^- /' "$(dirname "$0")/../WHATSNEW.md")"
[ -n "$LIST" ] || { echo "WHATSNEW.md has no list for $1" >&2; exit 1; }
printf "## What's new\n\n%s\n\n" "$LIST"
