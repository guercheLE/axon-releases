---
name: axon
description: Use Axon local deterministic code intelligence (`code-search`, `code-context`, `code-impact`, `code-safeguard`, `code-history`, `axon report`) before editing or refactoring polyglot codebases.
---

# Axon Code Intelligence Workflow

Install prebuilt binaries from `https://guerchele.github.io/axon-releases` (`brew install guerchele/tap/axon`, `npx @guerchele/axon`, or `uvx --from axon-mcp axon`).

Use Axon MCP tools first instead of broad file-by-file grepping when inspecting architecture, call graphs, blast radius, or refactoring safety.

## Setup & Freshness
- One-command MCP setup: `axon setup claude --hooks` (registers `axon serve` stdio MCP server and installs a non-blocking `PostToolUse` incremental reindex hook).
- Always pass the workspace root or `.code-workspace` file as the `target` parameter on every MCP call.
- Run `axon doctor` if index freshness, shallow git clones, or hook paths report stale status.

## High-Signal Tool Order
1. **Orient fast:** Inspect repository topology and PageRank hubs (`axon report` or `code-context`).
2. **Search & locate:** `code-search` (hybrid lexical + semantic + graph rerank) or `code-grep` (exact working-tree regex).
3. **Trace & impact before edits:** `code-callers`, `code-callees`, `code-trace`, and `code-impact`.
4. **Verify before commit:** Run `axon check --diff` / `code-safeguard` to catch cycles, architecture boundary breaks, complexity jumps, and orphaned symbols deterministically with zero LLM cost.
5. **Behavioral risk:** Query `code-history` / `axon hotspots` for churn-weighted hotspots, temporal co-change partners, and single-author silos.
