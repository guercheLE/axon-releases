#!/usr/bin/env bash
# Copy the website, the install scripts and the public manuals into a gh-pages checkout.
#
#   update-site.sh <pages_dir> <axon_source_dir>
#
# <axon_source_dir> is a (sparse) checkout of guercheLE/axon holding docs/manuals/dist/.
# Only the manuals listed in PUBLIC_MANUALS are published: the admin manual stays private.
set -euo pipefail

pages="${1:?usage: update-site.sh <pages_dir> <axon_source_dir>}"
src="${2:?usage: update-site.sh <pages_dir> <axon_source_dir>}"
here="$(cd "$(dirname "$0")/.." && pwd)"
PUBLIC_MANUALS=(user installation)

cp "$here"/site/* "$pages/"
cp "$here/install.sh" "$here/install.ps1" "$pages/"
touch "$pages/.nojekyll"

rm -rf "$pages/manuals"
mkdir -p "$pages/manuals"
for name in "${PUBLIC_MANUALS[@]}"; do
  for ext in html pdf; do
    f="$src/docs/manuals/dist/$name.$ext"
    [[ -f "$f" ]] || { echo "update-site.sh: missing $f" >&2; exit 1; }
    cp "$f" "$pages/manuals/$name.$ext"
  done
done
echo "site updated: manuals/ ${PUBLIC_MANUALS[*]}"
