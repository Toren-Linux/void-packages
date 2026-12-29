#!/bin/sh
# Install the programs of .toren/stack (not the desktop) from a repository and
# run each one: it must start and be the version its package says.
#
# Usage: .toren/run-programs.sh REPO_DIR
#
# Run as root in a clean Void container.
set -eu
REPO=${1:?usage: run-programs.sh REPO_DIR}
STACK=$(dirname -- "$0")/stack
programs=$(awk '/^# Programs people notice/ { on = 1 } on && !/^#/ && NF { print $1 }' "$STACK")
[ -n "$programs" ] || { echo "run-programs: none in $STACK" >&2; exit 1; }

xbps-install -Syu xbps >/dev/null && xbps-install -yu >/dev/null
# shellcheck disable=SC2086 # a list
xbps-install -Sy --repository="$REPO" $programs >/dev/null
bad=0
for p in $programs; do
	version=$(xbps-query -p pkgver "$p" | sed 's/.*-//; s/_.*//')
	said=$("$p" --version 2>&1 | head -n 3 | tr '\n' ' ') || true
	case $said in
	*"$version"*) echo "run-programs: $p $version runs" ;;
	*) echo "run-programs: $p should be $version and says: $said" >&2; bad=1 ;;
	esac
done
exit "$bad"
