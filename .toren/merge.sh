#!/bin/sh
# Merge a commit of Void into the current branch.
#
# Usage: .toren/merge.sh COMMIT
#
# Void updates some packages of .toren/stack too, and the two recipes then
# conflict. The one with the newer version (then revision) is taken; ours when
# they are equal. A conflict in any other file is for a person: the merge is
# undone and the exit status is 1.
set -eu
VOID=${1:?usage: merge.sh COMMIT}
cd "$(git rev-parse --show-toplevel)"
MSG="Merge Void's master into Toren"

git merge --no-edit -m "$MSG" "$VOID" && exit 0

undo() {
	echo "merge: $1" >&2
	git merge --abort || true
	exit 1
}
# "1.2.3_4" of a recipe on one side
version() {
	git show "$1" 2>/dev/null | sed -n 's/^version=//p; s/^revision=/_/p' | tr -d '"\n'
}
files=$(git diff --name-only --diff-filter=U)
[ -n "$files" ] || undo "it failed without a conflict"
for f in $files; do
	pkg=${f#srcpkgs/}
	pkg=${pkg%/template}
	[ "$f" = "srcpkgs/$pkg/template" ] && awk '!/^#/ && NF { print $1 }' .toren/stack | grep -qxF "$pkg" ||
		undo "$f conflicts"
	ours=$(version "HEAD:$f")
	void=$(version "$VOID:$f")
	[ -n "$ours" ] && [ -n "$void" ] || undo "$f conflicts and has no version on one side"
	if [ "$ours" != "$void" ] && [ "$(printf '%s\n%s\n' "$ours" "$void" | sort -V | tail -n 1)" = "$void" ]; then
		echo "merge: $pkg: Void's $void instead of $ours"
		git checkout -q --theirs -- "$f"
	else
		echo "merge: $pkg: keeping $ours, Void has $void"
		git checkout -q --ours -- "$f"
	fi
	git add -- "$f"
done
git commit -q --no-edit -m "$MSG"
