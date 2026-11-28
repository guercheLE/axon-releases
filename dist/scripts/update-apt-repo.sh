#!/usr/bin/env bash
# Add new .deb files to a signed, flat-ish APT repository and regenerate its indexes.
#
#   update-apt-repo.sh <site_dir> <dir_with_new_debs>
#
# Layout produced under <site_dir>/apt:
#   pool/main/a/axon/*.deb
#   dists/stable/{Release,Release.gpg,InRelease}
#   dists/stable/main/binary-{amd64,arm64}/Packages{,.gz}
#   axon.asc            (public signing key users import)
#
# Env:
#   APT_GPG_KEY_ID   fingerprint/ID of an already-imported secret key (required)
#   APT_GPG_PASSPHRASE  passphrase, if the key has one
#   APT_KEEP         how many versions to keep per arch (default 5)
set -euo pipefail

site="${1:?usage: update-apt-repo.sh <site_dir> <new_debs_dir>}"
new="${2:?usage: update-apt-repo.sh <site_dir> <new_debs_dir>}"
: "${APT_GPG_KEY_ID:?APT_GPG_KEY_ID is required}"
keep="${APT_KEEP:-5}"
archs=(amd64 arm64)

apt_dir="$site/apt"
pool="$apt_dir/pool/main/a/axon"
mkdir -p "$pool"
cp -f "$new"/*.deb "$pool/"

# Keep only the newest N versions per architecture (the site is a git branch; don't let it grow forever).
for arch in "${archs[@]}"; do
  mapfile -t old < <(find "$pool" -name "*_${arch}.deb" -printf '%f\n' | sort -V | head -n "-$keep")
  for f in "${old[@]}"; do rm -f "$pool/$f"; done
done

cd "$apt_dir"
for arch in "${archs[@]}"; do
  d="dists/stable/main/binary-$arch"
  mkdir -p "$d"
  apt-ftparchive --arch "$arch" packages pool > "$d/Packages"
  gzip -9nkf "$d/Packages"
done

apt-ftparchive \
  -o APT::FTPArchive::Release::Origin="axon" \
  -o APT::FTPArchive::Release::Label="axon" \
  -o APT::FTPArchive::Release::Suite="stable" \
  -o APT::FTPArchive::Release::Codename="stable" \
  -o APT::FTPArchive::Release::Components="main" \
  -o APT::FTPArchive::Release::Architectures="${archs[*]}" \
  release dists/stable > dists/stable/Release.tmp
mv dists/stable/Release.tmp dists/stable/Release

gpg_args=(--batch --yes --local-user "$APT_GPG_KEY_ID")
if [[ -n "${APT_GPG_PASSPHRASE:-}" ]]; then
  gpg_args+=(--pinentry-mode loopback --passphrase "$APT_GPG_PASSPHRASE")
fi
gpg "${gpg_args[@]}" --armor --detach-sign -o dists/stable/Release.gpg dists/stable/Release
gpg "${gpg_args[@]}" --clearsign -o dists/stable/InRelease dists/stable/Release
gpg --armor --export "$APT_GPG_KEY_ID" > axon.asc

echo "apt repo updated: $(find pool -name '*.deb' | wc -l) package file(s)"
