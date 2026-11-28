#!/usr/bin/env bash
# Fill the packaging templates with a release's version and checksums.
#
#   VERSION=1.4.0 REPO=guerchele/axon-releases HOMEPAGE=https://guerchele.github.io/axon-releases \
#     dist/scripts/render.sh path/to/SHA256SUMS out/
#
# Writes: out/homebrew/axon.rb, out/scoop/axon.json, out/winget/*.yaml
set -euo pipefail

sums="${1:?usage: render.sh <SHA256SUMS> <outdir>}"
out="${2:?usage: render.sh <SHA256SUMS> <outdir>}"
: "${VERSION:?VERSION is required (without the leading v)}"
: "${REPO:?REPO is required (owner/name of the public releases repo)}"
: "${HOMEPAGE:?HOMEPAGE is required}"
TAG="${TAG:-v$VERSION}"
DATE="${DATE:-$(date -u +%Y-%m-%d)}"

here="$(cd "$(dirname "$0")/.." && pwd)"
targets=(
  x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu
  x86_64-apple-darwin aarch64-apple-darwin
  x86_64-pc-windows-msvc
)

sed_args=(-e "s|@VERSION@|$VERSION|g" -e "s|@TAG@|$TAG|g" -e "s|@REPO@|$REPO|g"
          -e "s|@HOMEPAGE@|$HOMEPAGE|g" -e "s|@DATE@|$DATE|g")
for t in "${targets[@]}"; do
  case "$t" in *windows*) f="axon-$t.zip" ;; *) f="axon-$t.tar.gz" ;; esac
  h=$(awk -v f="$f" '$2 == f || $2 == "*" f { print $1 }' "$sums")
  [[ "$h" =~ ^[0-9a-f]{64}$ ]] || { echo "render.sh: no sha256 for $f in $sums" >&2; exit 1; }
  sed_args+=(-e "s|@SHA_${t}@|$h|g")
done

mkdir -p "$out/homebrew" "$out/scoop" "$out/winget" "$out/npm/bin" "$out/pypi/src/axon_cli_shim" "$out/skill" "$out/registries"
sed "${sed_args[@]}" "$here/packaging/homebrew/axon.rb"  > "$out/homebrew/axon.rb"
sed "${sed_args[@]}" "$here/packaging/scoop/axon.json"   > "$out/scoop/axon.json"
for f in "$here"/packaging/winget/*.yaml; do
  sed "${sed_args[@]}" "$f" > "$out/winget/$(basename "$f")"
done
sed "${sed_args[@]}" "$here/packaging/npm/package.json" > "$out/npm/package.json"
cp "$here/packaging/npm/bin/axon.js" "$out/npm/bin/axon.js"
cp "$here/packaging/npm/README.md" "$out/npm/README.md"
sed "${sed_args[@]}" "$here/packaging/pypi/pyproject.toml" > "$out/pypi/pyproject.toml"
cp "$here/packaging/pypi/src/axon_cli_shim/__init__.py" "$out/pypi/src/axon_cli_shim/__init__.py"
cp "$here/packaging/pypi/src/axon_cli_shim/cli.py" "$out/pypi/src/axon_cli_shim/cli.py"
cp "$here/packaging/skill/SKILL.md" "$out/skill/SKILL.md"
for f in "$here"/packaging/registries/*.json; do
  sed "${sed_args[@]}" "$f" > "$out/registries/$(basename "$f")"
done

if grep -rn '@[A-Za-z_][A-Za-z0-9_-]*@' "$out" >/dev/null; then
  echo "render.sh: unrendered placeholders left:" >&2
  grep -rn '@[A-Za-z_][A-Za-z0-9_-]*@' "$out" >&2
  exit 1
fi
echo "rendered packaging for $TAG into $out"
