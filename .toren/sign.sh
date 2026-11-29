#!/bin/sh
# Sign the stack repository and every package in it, and write files.txt.
#
# Usage: XBPS_SIGNING_KEY=key.pem .toren/sign.sh REPO_DIR
#
# The key is the one Toren Linux signs its own repository with, so a machine
# that trusts one trusts both. Packages kept from the previous publish are
# signed again; that changes nothing for them.
set -eu

REPO=${1:?usage: sign.sh REPO_DIR}
: "${XBPS_SIGNING_KEY:?XBPS_SIGNING_KEY names the private key (PEM)}"
cd "$REPO"
xbps-rindex --sign --signedby "Toren Linux" --privkey "$XBPS_SIGNING_KEY" "$PWD"
for p in ./*.xbps; do
	[ -e "$p" ] || continue
	xbps-rindex --sign-pkg --privkey "$XBPS_SIGNING_KEY" "$p"
done
# What the next publish downloads (names only).
ls -1 | grep -vE '^(\.|files\.txt$)' >files.txt
rm -f .built
echo "sign: $(grep -c '\.xbps$' files.txt) package file(s) signed"
