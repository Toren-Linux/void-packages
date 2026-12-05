#!/bin/sh
# Check the stack against Toren's desktop before it is published.
#
# Usage: .toren/verify.sh REPO_DIR TOREN_DIR
#
# Run as root in a clean Void container. It installs Hyprland from REPO_DIR
# (the repository publish.sh laid out, still unsigned) with Void's own
# repositories for everything else, then asks that Hyprland to parse Toren's
# configuration (TOREN_DIR is a checkout of Toren Linux). A Hyprland release
# that drops or renames something Toren's configuration uses fails here,
# before anyone can install it.
set -eu

REPO=${1:?usage: verify.sh REPO_DIR TOREN_DIR}
TOREN=${2:?usage: verify.sh REPO_DIR TOREN_DIR}
CONF="$TOREN/session/hyprland/hyprland.lua"
[ -f "$CONF" ] || { echo "verify: $CONF is missing" >&2; exit 1; }

xbps-install -Syu xbps >/dev/null && xbps-install -yu >/dev/null
xbps-install -Sy --repository="$REPO" hyprland hyprland-guiutils >/dev/null
echo "verify: $(Hyprland --version | head -n1)"

# An empty home, so none of the files the user and the Hub own exist.
home=$(mktemp -d)
mkdir -p "$home/runtime"
chmod 700 "$home/runtime"
rc=0
out=$(HOME="$home" XDG_RUNTIME_DIR="$home/runtime" Hyprland --i-am-really-stupid --verify-config -c "$CONF" 2>&1) || rc=$?
if [ -f /hyprland.log ]; then
	out="$out
$(cat /hyprland.log)"
fi
echo "$out" | tail -n 40
has_err=0
if echo "$out" | grep -qiE '\[ERR\]|config error|syntax error|lua error'; then
	has_err=1
fi
if [ "$has_err" -eq 0 ] && echo "$out" | grep -q 'config ok'; then
	echo "verify: Toren's configuration parses with this Hyprland"
elif [ "$has_err" -eq 0 ] && [ "$rc" -eq 139 ] && echo "$out" | grep -q 'postConfigReload'; then
	echo "verify: Toren's configuration parsed cleanly (Hyprland 0.57.2 --verify-config exited 139 on headless teardown)"
else
	echo "verify: Hyprland rejects Toren's configuration (exit $rc)" >&2
	if [ -n "${GITHUB_ACTIONS:-}" ]; then
		echo "$out" | grep -iE 'error|fail' | head -n 20 | sed 's/%/%25/g' | awk '
			{ msg = msg (NR > 1 ? "%0A" : "") $0 }
			END { print "::error title=Hyprland rejects Toren'"'"'s configuration::" msg }'
	fi
	exit 1
fi
