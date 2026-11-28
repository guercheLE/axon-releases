# Maintaining axon-releases

This public repository builds and publishes Axon. The source lives in the **private** `guercheLE/axon`;
the workflow here reads it with a read-only deploy key and publishes only compiled builds.
Actions minutes are free for public repositories.

```
guercheLE/axon (private) ── tag v5.4.0
        ▲ read-only deploy key
        │
guercheLE/axon-releases (public) ── .github/workflows/release.yml  (hourly + manual)
   ├─ GitHub Release: tar.gz / zip / .deb / .rpm / SHA256SUMS
   ├─ bucket/axon.json                              (Scoop)
   ├─ gh-pages → https://guerchele.github.io/axon-releases
   │     index.html (landing) · install.html · install.sh · install.ps1 · apt/ · latest.json
   │     manuals/ user + installation (HTML, PDF) from docs/manuals/dist of the release
   ├─► guercheLE/homebrew-tap  Formula/axon.rb      (write deploy key)
   └─► microsoft/winget-pkgs PR                     (optional WINGET_TOKEN)
```

## Releasing

1. In the private repo, add a `## vX.Y.Z - Title` section to `CHANGELOG.md`, tag and push:
   `git tag v5.4.0 && git push origin v5.4.0`
2. Within an hour, the scheduled run here sees the new stable tag and publishes it.
   To publish right away: **Actions → Release → Run workflow** (or `gh workflow run release.yml --repo guercheLE/axon-releases -f tag=v5.4.0`).

- The release title and notes come from that CHANGELOG section, and they're public. The run fails if the section is missing.
- Pre-releases (`v5.4.0-beta.1`) are only published when you run them manually. They become GitHub pre-releases
  and skip Homebrew, Scoop, winget and the stable APT suite.
- **force** re-publishes an existing tag and replaces its assets.
- **site_only** refreshes the website, the install scripts and the manuals without building or releasing,
  in about a minute. Combine it with **docs_ref** = `main` to publish manuals that changed after the last tag:
  `gh workflow run release.yml --repo guercheLE/axon-releases -f site_only=true -f docs_ref=main`.
- GitHub disables scheduled workflows after 60 days without commits to this repo. Each release commits to
  `gh-pages` and `main`, so this only happens if you go two months without releasing. Re-enable it in the Actions tab if needed.

## Files

| Path | Purpose |
|---|---|
| `.github/workflows/release.yml` | The pipeline |
| `dist/install.sh`, `dist/install.ps1` | Installers. They verify SHA-256 and support `AXON_VERSION`, `AXON_INSTALL_DIR` and `AXON_BASE_URL` (mirror) |
| `dist/site/index.html` | Landing page |
| `dist/site/install.html` | Install & releases page |
| `dist/packaging/` | Homebrew formula, Scoop manifest, winget manifests and nfpm (.deb/.rpm) templates |
| `dist/scripts/render.sh` | Fills templates with version + checksums |
| `dist/scripts/update-apt-repo.sh` | Rebuilds and signs the APT repo |
| `dist/scripts/update-site.sh` | Copies the site, scripts and public manuals into `gh-pages` |
| `bucket/axon.json` | Scoop manifest, updated by the workflow |

Changes to the website or scripts go live on the next release run, or right away with **site_only**.

## Manuals

The website publishes the **User** and **Installation** manuals (`manuals/user.html`, `.pdf`,
`manuals/installation.html`, `.pdf`) from `docs/manuals/dist/` of `guercheLE/axon` at the released tag,
or at **docs_ref**. The **Admin** manual is never published: `update-site.sh` copies only the names in
`PUBLIC_MANUALS`. Rebuild the manuals in the private repo with `scripts/build-manuals.sh` (it needs Python
with Playwright, for example `uv run --no-project --with playwright python scripts/build_manuals.py`)
and commit `docs/manuals/dist/` before tagging.

## Secrets (this repo)

| Secret | What |
|---|---|
| `AXON_SOURCE_DEPLOY_KEY` | private key of the read-only deploy key "axon-releases build (read-only)" on `guercheLE/axon` |
| `TAP_DEPLOY_KEY` | private key of the write deploy key "axon-releases publisher" on `guercheLE/homebrew-tap` |
| `APT_GPG_PRIVATE_KEY`, `APT_GPG_PASSPHRASE` | APT signing key. Its GnuPG home is `~/.axon-apt-gnupg` on Luciano's Mac. **Keep a backup**, because changing it breaks `apt update` for users |
| `WINGET_TOKEN` | optional, see below |

To rotate a deploy key, delete it under the target repo's Settings → Deploy keys. Then add a new one with
`gh repo deploy-key add` and update the secret with `gh secret set`.

## Privacy

- The source is checked out only inside build jobs. Only compiled archives are uploaded as artifacts (kept 3 days).
- No build cache is used, because a public repo's caches can be read by workflows in pull requests.
- Outside contributors' pull requests need approval before any workflow runs, and secrets are never
  passed to fork pull requests.
- Build logs are public. They show compiler output (crate names, warnings), not source files.

## Targets

| Target | Runner | Notes |
|---|---|---|
| x86_64-unknown-linux-gnu | ubuntu-24.04 | glibc ≥ 2.38 (prebuilt ONNX Runtime) |
| aarch64-unknown-linux-gnu | ubuntu-24.04-arm | glibc ≥ 2.38 |
| aarch64-apple-darwin | macos-latest | |
| x86_64-apple-darwin | macos-latest (cross) | no semantic search (no ONNX Runtime prebuilt) |
| x86_64-pc-windows-msvc | windows-latest | Windows on ARM installs this x64 build (emulated) |

## winget: first submission

1. After the first release, download the `rendered-manifests` artifact from its workflow run.
2. On Windows: `winget install Microsoft.WingetCreate`, then
   `wingetcreate submit --token <classic PAT with public_repo> .\rendered\winget`
3. Once Microsoft merges it (usually 1–3 days), save that PAT here as `WINGET_TOKEN`. Later releases then update winget automatically.

## Caveats

- **macOS Gatekeeper:** binaries installed by `curl` or Homebrew aren't quarantined. A browser-downloaded tarball would need
  `xattr -d com.apple.quarantine` or Developer ID signing and notarization.
- **Windows SmartScreen** may warn about an unsigned `axon.exe` downloaded in a browser. winget and the script are fine.
- **Pages size:** the APT repo keeps the newest 5 versions (`APT_KEEP`), and `gh-pages` is force-pushed as one commit.
