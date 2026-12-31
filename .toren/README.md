# Toren's branch of Void's package recipes

This repository is a fork of void-linux/void-packages.

- `master` is always identical to Void's master. Never commit to it.
- `Toren` is Void's master merged with the recipes Toren maintains: the Hyprland stack
  and a few programs kept newer than Void has them (all listed in `.toren/stack`), and the
  rebuilds their library changes need. Where Void changed the same recipe, the newer version
  is taken (`.toren/merge.sh`).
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
  request changes, here for x86_64 glibc only, the one Toren ships.

- `toren-try`: on a push to a branch named `try/...`, builds and checks what
  `toren-publish` would, runs the programs, and publishes nothing.
- `toren-publish`: on every push to `Toren`, `.toren/publish.sh` builds the
  packages in `.toren/stack` whose version or revision changed (the rest come
  from the repository as it is published), `.toren/verify.sh` installs the
  new Hyprland in a clean container and has it parse Toren Linux's
  configuration (`session/hyprland/hyprland.lua` on `dev-unstable`), and only
  then `.toren/sign.sh` signs it and it is published by GitHub Pages:

      https://toren-linux.github.io/void-packages/current

  If the check fails, nothing is published and machines keep the stack they
  have. Run it by hand with "rebuild" set to build every package again.

This is the stack repository. Toren Linux's own repository (the `toren`
package) is published by mohitjoer/Toren-Linux and requires
`hyprland>=0.57`; `/etc/xbps.d/toren.conf` on every Toren machine lists
both, signed with the same key. A change on `Toren` reaches machines on
their next `toren update` without waiting for a Toren Linux commit.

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
- Secret `XBPS_SIGNING_KEY`: the private key (PEM) Toren Linux's repository
  is signed with, the same value as that repository's secret of the same
  name. Without it the stack is built and checked but not published.
- Pages: Settings, Pages, Source "GitHub Actions"; and in Settings,
  Environments, github-pages, allow deployments from `Toren`.
- Void's own workflows that only make sense in Void's repository (Stale
  Cleanup, Build buildroot containers) run their jobs only there: in this
  fork they show as skipped. Nothing to disable by hand.
