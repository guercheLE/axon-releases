# `@guerchele/axon` (`npx`)

Checksum-verified Node.js binary wrapper for [`axon`](https://guerchele.github.io/axon-releases). Downloads the matching release archive from `guercheLE/axon-releases`, verifies SHA-256 against `SHA256SUMS`, caches the binary locally, and forwards all CLI and MCP stdio arguments.

```bash
npx @guerchele/axon setup claude
npx @guerchele/axon serve
```
