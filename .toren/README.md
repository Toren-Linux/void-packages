# Toren's branch of Void's package recipes

This repository is a fork of void-linux/void-packages.

- `master` is always identical to Void's master. Never commit to it.
- `Toren` is Void's master merged with the recipes Toren maintains: the Hyprland stack
  (listed in `.toren/stack`) and the rebuilds their library changes need.
  All Toren work and every pull request targets `Toren`.

Workflows (on `Toren`):

- `toren-sync`: daily, fast-forwards `master` from Void and merges it into
  `Toren` (the same as GitHub's "Sync fork" button, so either can be used).
  History is never rewritten. If the merge conflicts it pushes nothing and
  fails, so the conflict is fixed by hand. After each sync, it checks for library
  soname bumps in Void that affect the stack and opens a rebuild PR.
- `toren-bump`: daily, runs `.toren/bump.sh`: each package in `.toren/stack`
  with a newer upstream release gets its new version and checksum; when the
  release changes its library's soname (the SOVERSION in its CMakeLists.txt),
  its `common/shlibs` line changes in the same commit and every stack package
  built against it is rebuilt (revision+1) in a commit of its own. It opens
  one pull request into `Toren` and never merges. A branch that already
  exists for the same releases is left alone, so fixes pushed to an open
  bump pull request are never overwritten. `TOREN_BUMP_DRY=1 sh
  .toren/bump.sh` shows what it would do without committing.
- Void's own `Check build` workflow lints and builds every package a pull
  request changes.

Toren Linux's main repository (mohitjoer/Toren-Linux) builds the stack from
`Toren`, tests it against Toren's desktop, and publishes it in Toren's signed
package repository.

When a library's soname changes and the bump could not tell (it says so in
the pull request), add its new line to `common/shlibs` and bump `revision=` of
every package built against it (xbps-src names them).

## Setup (once, by an owner)

- The default branch of this fork is `Toren`: GitHub runs scheduled workflows
  only from the default branch.
- Secret `TOREN_BOT_TOKEN` (the older name `ASURA_BOT_TOKEN` is still read): a fine-grained token for this repository with
  Contents, Pull requests and Workflows set to read and write. The sync needs
  it to push when a merge from Void changes Void's workflow files, and the
  bump needs it so its pull requests start Check build.
- Void's own workflows that only make sense in Void's repository (Stale
  Cleanup, Build buildroot containers) run their jobs only there: in this
  fork they show as skipped. Nothing to disable by hand.
