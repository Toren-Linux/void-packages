#!/bin/sh
# Update every package in .toren/stack that has a newer upstream release, the
# way a maintainer would, and commit each change in Void's style:
#
#   pkg: update to X.                  the template (version, revision 1,
#                                      checksum) and, when the release changes
#                                      its library's soname, its common/shlibs
#                                      line
#   dep: rebuild for pkg X             revision+1 of each stack package built
#                                      against a library whose soname changed
#
# The soname is the SOVERSION in the release's top CMakeLists.txt, compared
# with the package's line in common/shlibs. A package whose soname cannot be
# read that way is named in $TOREN_BUMP_NOTES, for a person to check.
#
#   sh .toren/bump.sh           update the working tree and commit
#   TOREN_BUMP_DRY=1 sh ...     update the working tree, commit nothing
#
# It prints one "pkg:old:new:upstream" line per update to $TOREN_BUMP_OUT
# (default /tmp/toren-bump.changes) and exits 0 with nothing there when the
# stack is current. A release that cannot be downloaded is noted and skipped; it
# only fails the run when nothing else was updated. Run it on a clean tree: each
# commit takes the index.
set -eu

ROOT=$(git rev-parse --show-toplevel)
cd "$ROOT"
OUT=${TOREN_BUMP_OUT:-/tmp/toren-bump.changes}
NOTES=${TOREN_BUMP_NOTES:-/tmp/toren-bump.notes}
DRY=${TOREN_BUMP_DRY:-}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
: >"$OUT"
: >"$NOTES"

stack() { grep -v '^[[:space:]]*\(#\|$\)' .toren/stack; }

commit() {
	[ -n "$DRY" ] && return 0
	git add -- "$@"
	git commit -q -s -m "$MSG"
}

# --- 1. new releases ---------------------------------------------------------
stack | while read -r pkg upstream series; do
	tmpl="srcpkgs/$pkg/template"
	cur=$(sed -n 's/^version=//p' "$tmpl")
	latest=$(git ls-remote --tags --refs "https://github.com/$upstream" |
		sed 's#.*refs/tags/##' | sed -n 's/^v\{0,1\}\([0-9][0-9.]*\)$/\1/p' |
		{ if [ -n "${series:-}" ]; then grep "^$series\." || true; else cat; fi; } |
		sort -V | tail -1)
	if [ -z "$latest" ]; then
		echo "$pkg: no release tags" >&2
		continue
	fi
	if [ "$(printf '%s\n%s\n' "$cur" "$latest" | sort -V | tail -1)" = "$cur" ]; then
		echo "$pkg: $cur is current" >&2
		continue
	fi
	# "URL>NAME" saves the file under another name: only the URL is wanted
	url=$(sed -n 's/^distfiles="\([^">]*\).*"$/\1/p' "$tmpl" | sed "s/\${version}/$latest/g")
	# one package that cannot be fetched must not hold back the others
	if ! curl -fsSL --retry 3 -o "$WORK/$pkg.tar" "$url"; then
		echo "::warning::$pkg $latest could not be downloaded: $url" >&2
		echo "- $pkg $latest could not be downloaded, so it stays at $cur: $url" >>"$NOTES"
		touch "$WORK/failed"
		continue
	fi
	sum=$(sha256sum "$WORK/$pkg.tar" | cut -d' ' -f1)
	sed -i -e "s/^version=.*/version=$latest/" -e "s/^revision=.*/revision=1/" \
		-e "s/^checksum=.*/checksum=$sum/" "$tmpl"
	echo "$pkg: $cur -> $latest" >&2
	files=$tmpl

	# the library's soname, when the package has one line in common/shlibs
	lines=$(grep -c "^lib[^ ]*\.so\.[0-9][0-9]* $pkg-[0-9]" common/shlibs || true)
	if [ "$lines" = 1 ]; then
		so=$(tar -xOf "$WORK/$pkg.tar" --wildcards '*/CMakeLists.txt' 2>/dev/null |
			sed -n 's/.*SOVERSION[[:space:]]\{1,\}\([0-9][0-9]*\).*/\1/p' | head -1)
		line=$(grep "^lib[^ ]*\.so\.[0-9][0-9]* $pkg-[0-9]" common/shlibs)
		lib=${line%% *}
		old_so=${lib##*.so.}
		if [ -z "$so" ]; then
			echo "- $pkg $latest: its soname could not be read; check $lib in common/shlibs by hand." >>"$NOTES"
		elif [ "$so" != "$old_so" ]; then
			new_lib="${lib%.so.*}.so.$so"
			sed -i "s|^$lib $pkg-[0-9][^ ]*\$|$new_lib $pkg-${latest}_1|" common/shlibs
			echo "$pkg: soname $lib -> $new_lib" >&2
			echo "$pkg" >>"$WORK/soname"
			files="$files common/shlibs"
		fi
	elif [ "$lines" -gt 1 ]; then
		echo "- $pkg $latest: it has $lines libraries in common/shlibs; check their sonames by hand." >>"$NOTES"
	fi

	MSG="$pkg: update to $latest."
	# shellcheck disable=SC2086 # files is a list
	commit $files
	echo "$pkg:$cur:$latest:$upstream" >>"$OUT"
done

# --- 2. rebuilds for changed sonames -----------------------------------------
# With no update there is no pull request to carry the notes: fail, to be seen.
if [ ! -s "$OUT" ]; then
	[ ! -e "$WORK/failed" ] || exit 1
	exit 0
fi
updated=$(cut -d: -f1 "$OUT")
touch "$WORK/soname"
stack | while read -r dep _; do
	case " $(echo $updated) " in *" $dep "*) continue ;; esac
	tmpl="srcpkgs/$dep/template"
	mdeps=$(awk '/^makedepends="/{flag=1} flag{print; if (/"$/) flag=0}' "$tmpl")
	why=""
	while read -r lib; do
		printf '%s\n' "$mdeps" | grep -Eq "(^|[[:space:]\"])$lib(-devel)?([[:space:]\"]|\$)" || continue
		ver=$(sed -n "s/^$lib:[^:]*:\([^:]*\):.*/\1/p" "$OUT")
		why="${why:+$why, }$lib $ver"
	done <"$WORK/soname"
	# Void's repo still ships hyprpicker against an older libhyprutils soname;
	# Check build's check-install pulls it unless hyprpicker is rebuilt too.
	if [ -z "$why" ] && [ "$dep" = hyprpicker ]; then
		case " $(echo $updated) " in
		*" hyprutils "*)
			ver=$(sed -n 's/^hyprutils:[^:]*:\([^:]*\):.*/\1/p' "$OUT")
			why="hyprutils $ver"
			;;
		esac
	fi
	[ -n "$why" ] || continue
	rev=$(sed -n 's/^revision=//p' "$tmpl")
	sed -i "s/^revision=$rev\$/revision=$((rev + 1))/" "$tmpl"
	echo "$dep: revision $rev -> $((rev + 1)) (rebuild for $why)" >&2
	MSG="$dep: rebuild for $why"
	commit "$tmpl"
done
