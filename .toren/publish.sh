#!/bin/sh
# Build the packages in .toren/stack that changed, and lay out the stack
# repository for publishing.
#
# Usage: .toren/publish.sh OUT_DIR [PUBLISHED_URL]
#
# Run as root in a privileged Void container, from the top of this repository
# (the toren-publish workflow does this). PUBLISHED_URL is the repository as
# it is published now: its packages are downloaded first, so a package whose
# version did not change is not built again, and the new repository keeps the
# previous version of each package beside the new one. Without it, or when
# nothing is published yet, every package in the stack is built.
#
# OUT_DIR gets the packages, the index and files.txt (the list of files, read
# by the next run). Signing is a separate step (.toren/sign.sh), after the
# stack has passed the configuration check.
set -eu

OUT_DIR=${1:?usage: publish.sh OUT_DIR [PUBLISHED_URL]}
PUBLISHED_URL=${2:-}
ARCH=x86_64
KEEP=2 # versions of each package kept in the repository

VP_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$OUT_DIR"
OUT_DIR=$(CDPATH='' cd -- "$OUT_DIR" && pwd)
cd "$VP_DIR"
[ -x ./xbps-src ] || { echo "publish: $VP_DIR has no xbps-src" >&2; exit 1; }

STACK=$(awk '!/^#/ && NF { print $1 }' .toren/stack)
BINPKGS="$VP_DIR/hostdir/binpkgs"
mkdir -p "$BINPKGS"

# 1. What is published now. files.txt lists every file of the repository; a
# repository without one (the first publish) is built from nothing.
if [ -n "$PUBLISHED_URL" ]; then
	if curl -fsSL "$PUBLISHED_URL/files.txt" -o "$OUT_DIR/.published"; then
		n=0
		while read -r f; do
			case $f in
			*.xbps | *.xbps.sig2) ;;
			*) continue ;;
			esac
			case $f in */* | .*) continue ;; esac # names only, never a path
			curl -fsSL "$PUBLISHED_URL/$f" -o "$OUT_DIR/$f"
			n=$((n + 1))
		done <"$OUT_DIR/.published"
		echo "publish: downloaded $n file(s) of the published repository"
	else
		echo "publish: nothing is published at $PUBLISHED_URL yet; building every package"
	fi
	rm -f "$OUT_DIR/.published"
fi

# xbps-src builds as a non-root user in the xbuilder group, with uchroot, as
# Void's own CI does (common/travis/prepare.sh).
cat >>etc/conf <<'CONF'
XBPS_BUILD_ENVIRONMENT=void-packages-ci
XBPS_ALLOW_RESTRICTED=yes
XBPS_CHROOT_CMD=uchroot
CONF
if [ "$(id -u)" = 0 ]; then
	id builder >/dev/null 2>&1 || useradd -G xbuilder -M builder
	chown -R builder:builder "$VP_DIR"
	as_builder() { sudo -Eu builder "$@"; }
else
	as_builder() { "$@"; }
fi

# A step's output goes to a log; on failure the log is printed and, in
# GitHub Actions, its last lines become an annotation (readable without
# signing in).
logged() {
	name=$1
	shift
	log="$VP_DIR/publish-$name.log"
	if ! "$@" >"$log" 2>&1; then
		cat "$log"
		echo "publish: $name failed" >&2
		if [ -n "${GITHUB_ACTIONS:-}" ]; then
			tail -n 25 "$log" | sed 's/%/%25/g' | awk -v n="$name" '
				{ msg = msg (NR > 1 ? "%0A" : "") $0 }
				END { print ""; print "::error title=publish failed on " n "::" msg }'
		fi
		exit 1
	fi
	tail -n 3 "$log"
}

logged binary-bootstrap as_builder ./xbps-src binary-bootstrap

# 2. The published packages go into xbps-src's local repository, so a package
# that depends on an unchanged one installs it instead of building it.
for f in "$OUT_DIR"/*.$ARCH.xbps "$OUT_DIR"/*.noarch.xbps; do
	[ -e "$f" ] && cp -f "$f" "$BINPKGS/"
done
if [ -n "$(find "$BINPKGS" -maxdepth 1 -name '*.xbps' -print -quit)" ]; then
	chown -R builder:builder "$BINPKGS" 2>/dev/null || true
	as_builder xbps-rindex -a "$BINPKGS"/*.xbps >/dev/null
fi

# 3. Build what is not published at the version its template names. A
# subpackage (hyprland-devel) follows its main package.
built=""
jobs=$(nproc 2>/dev/null || echo 2)
for pkg in $STACK; do
	[ -d "srcpkgs/$pkg" ] || { echo "publish: srcpkgs/$pkg is missing" >&2; exit 1; }
	# xbps-src show prints "version:" and "revision:" (there is no pkgver).
	info=$(as_builder ./xbps-src show "$pkg")
	ver=$(printf '%s\n' "$info" | sed -n 's/^version:[[:space:]]*//p' | head -n1)
	rev=$(printf '%s\n' "$info" | sed -n 's/^revision:[[:space:]]*//p' | head -n1)
	if [ -z "$ver" ] || [ -z "$rev" ]; then
		echo "publish: cannot read the version of $pkg" >&2
		printf '%s\n' "$info" | head -n 5 >&2
		exit 1
	fi
	pkgver="$pkg-${ver}_${rev}"
	if [ -e "$OUT_DIR/$pkgver.$ARCH.xbps" ] || [ -e "$OUT_DIR/$pkgver.noarch.xbps" ]; then
		echo "publish: $pkgver is published"
		continue
	fi
	# Built already in this run, as another package's dependency.
	if [ -n "$(find "$BINPKGS" -name "$pkgver.*.xbps" -print -quit)" ]; then
		built="$built $pkgver"
		continue
	fi
	echo "publish: building $pkgver"
	logged "$pkg" as_builder ./xbps-src -j"$jobs" pkg "$pkg"
	built="$built $pkgver"
done

# Everything xbps-src made (the packages above, their subpackages, and any
# dependency it had to build) joins the repository.
find "$BINPKGS" -name '*.xbps' -newer "$VP_DIR/etc/conf" -exec cp -f {} "$OUT_DIR/" \;

# 4. Keep the newest KEEP versions of each package (by xbps's own version
# order), drop the rest, and index what stays.
cd "$OUT_DIR"
rm -f ./*-repodata ./*-stagedata
for f in ./*.xbps; do
	[ -e "$f" ] || continue
	basename "$f" | sed -E 's/-[^-]+_[0-9]+\.[^.]+\.xbps$//'
done | sort -u >.names
while read -r name; do
	# This package's versions, oldest first ("1.2_1" sorts as a version).
	vers=$(for f in ./"$name"-*.xbps; do
		v=$(basename "$f" | sed -E 's/\.[^.]+\.xbps$//')
		[ "${v%-*}" = "$name" ] && echo "${v##*-}"
	done | sort -V)
	count=$(echo "$vers" | grep -c .)
	[ "$count" -gt "$KEEP" ] || continue
	for v in $(echo "$vers" | head -n $((count - KEEP))); do
		echo "publish: dropping $name-$v"
		rm -f ./"$name-$v".*.xbps ./"$name-$v".*.xbps.sig2
	done
done <.names
rm -f .names
xbps-rindex -a ./*.xbps >/dev/null
xbps-rindex -c . 2>/dev/null || true

# 5. A dependency that had to be built once does not stay when Void has it.
sh "$VP_DIR/.toren/prune.sh" "$OUT_DIR"

if [ -n "$built" ]; then
	echo "publish: built$built"
	echo "$built" | tr ' ' '\n' | sed '/^$/d' >"$OUT_DIR/.built"
else
	echo "publish: every package is published at its current version"
	: >"$OUT_DIR/.built"
fi
