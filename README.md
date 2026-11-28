# Axon — releases

**Semantic code intelligence for AI agents and humans.** This repository hosts the public builds of
[Axon](https://guerchele.github.io/axon-releases). Builds are published automatically by CI, so please
don't open pull requests here.

**Website:** https://guerchele.github.io/axon-releases · **All install options:** https://guerchele.github.io/axon-releases/install.html

| Platform | Command |
|---|---|
| macOS / Linux | `curl -fsSL https://guerchele.github.io/axon-releases/install.sh \| sh` |
| Windows (PowerShell) | `irm https://guerchele.github.io/axon-releases/install.ps1 \| iex` |
| Homebrew | `brew install guerchele/tap/axon` |
| winget | `winget install Guerchele.Axon` |
| Scoop | `scoop bucket add axon https://github.com/guercheLE/axon-releases` then `scoop install axon/axon` |
| Debian / Ubuntu | signed APT repository, see the [install page](https://guerchele.github.io/axon-releases/install.html#apt) |
| Fedora / RHEL | `.rpm` files on each [release](https://github.com/guercheLE/axon-releases/releases) |

Linux builds need glibc 2.38+ (Ubuntu 24.04+, Debian 13+, Fedora 39+). Every release includes `SHA256SUMS`.

How releases are built and published: [docs/maintaining.md](docs/maintaining.md).
