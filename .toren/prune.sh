#!/bin/sh
# Drop the packages of a repository that are not in .toren/stack and that Void
# offers at the same version or a newer one.
#
# Usage: .toren/prune.sh DIR
#
# xbps-src sometimes has to build a dependency that Void has not built yet, and
# it joins the repository. Toren's repository comes before Void's, so once Void
# has it, a copy that stays here keeps new installs on the old version. When Void
# cannot be asked, nothing is dropped. VOID_URL replaces Void's repository.
set -eu
DIR=$(CDPATH='' cd -- "${1:?usage: prune.sh DIR}" && pwd)
STACK=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)/stack
VOID_URL=${VOID_URL:-https://repo-default.voidlinux.org/current}

here() { xbps-query -i --repository="$DIR" -p "$1" "$2" 2>/dev/null || true; }

cd "$DIR"
dropped=0
for name in $(xbps-query -i --repository="$DIR" -s '' | awk '{ print $2 }' | sed 's/-[^-]*$//'); do
	src=$(here sourcepkg "$name")
	[ -n "$src" ] || continue
	! awk '!/^#/ && NF { print $1 }' "$STACK" | grep -qxF "$src" || continue
	ours=$(here pkgver "$name")
	void=$(xbps-query -M -i --repository="$VOID_URL" -p pkgver "$name" 2>/dev/null || true)
	[ -n "$void" ] || continue
	# cmpver: 1 when the first is newer
	rc=0
	xbps-uhelper cmpver "$ours" "$void" || rc=$?
	[ "$rc" != 1 ] || continue
	echo "prune: dropping $name, Void has $void"
	for f in ./"$name"-*.xbps; do
		v=$(basename "$f" | sed -E 's/\.[^.]+\.xbps$//')
		[ "${v%-*}" = "$name" ] || continue
		rm -f "$f" "$f.sig2"
	done
	dropped=1
done
if [ "$dropped" = 1 ]; then
	rm -f ./*-repodata ./*-stagedata
	xbps-rindex -a ./*.xbps >/dev/null
fi
