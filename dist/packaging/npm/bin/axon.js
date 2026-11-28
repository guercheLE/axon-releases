#!/usr/bin/env node
"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const http = require("node:http");
const https = require("node:https");
const os = require("node:os");
const path = require("node:path");
const { execFileSync, spawnSync } = require("node:child_process");

const PKG_VERSION = require("../package.json").version;
const VERSION = process.env.AXON_VERSION || (PKG_VERSION.startsWith("@") ? "5.3.0" : PKG_VERSION);
const DEFAULT_BASE = "https://github.com/guercheLE/axon-releases/releases/download";

function targetTriple(platform = process.platform, arch = process.arch) {
  if (platform === "darwin" && arch === "arm64") return { triple: "aarch64-apple-darwin", ext: "tar.gz", bin: "axon" };
  if (platform === "darwin" && arch === "x64") return { triple: "x86_64-apple-darwin", ext: "tar.gz", bin: "axon" };
  if (platform === "linux" && arch === "x64") return { triple: "x86_64-unknown-linux-gnu", ext: "tar.gz", bin: "axon" };
  if (platform === "linux" && arch === "arm64") return { triple: "aarch64-unknown-linux-gnu", ext: "tar.gz", bin: "axon" };
  if (platform === "win32" && arch === "x64") return { triple: "x86_64-pc-windows-msvc", ext: "zip", bin: "axon.exe" };
  throw new Error(`Unsupported platform/arch: ${platform}/${arch}`);
}

function cacheDir() {
  if (process.env.AXON_SHIM_CACHE) return process.env.AXON_SHIM_CACHE;
  return path.join(os.homedir(), ".cache", "axon-shim", `v${VERSION}`);
}

function fetchBuffer(url) {
  return new Promise((resolve, reject) => {
    const client = url.startsWith("https:") ? https : http;
    client.get(url, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        res.resume();
        resolve(fetchBuffer(res.headers.location));
        return;
      }
      if (res.statusCode !== 200) {
        res.resume();
        reject(new Error(`HTTP ${res.statusCode} fetching ${url}`));
        return;
      }
      const chunks = [];
      res.on("data", (chunk) => chunks.push(chunk));
      res.on("end", () => resolve(Buffer.concat(chunks)));
    }).on("error", reject);
  });
}

function parseChecksum(manifestText, filename) {
  for (const line of manifestText.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    const match = trimmed.match(/^([a-fA-F0-9]{64})\s+\*?(.+)$/);
    if (match && path.basename(match[2].trim()) === filename) {
      return match[1].toLowerCase();
    }
  }
  throw new Error(`Checksum entry not found for ${filename}`);
}

async function ensureBinary() {
  const { triple, ext, bin } = targetTriple();
  const baseUrl = (process.env.AXON_RELEASE_BASE_URL || DEFAULT_BASE).replace(/\/+$/, "");
  const archiveName = `axon-${triple}.${ext}`;
  const destDir = path.join(cacheDir(), triple);
  const binPath = path.join(destDir, bin);

  if (fs.existsSync(binPath)) {
    return binPath;
  }

  fs.mkdirSync(destDir, { recursive: true });
  const archiveUrl = `${baseUrl}/v${VERSION}/${archiveName}`;
  const sumsUrl = `${baseUrl}/v${VERSION}/SHA256SUMS`;

  const [sumsBuf, archiveBuf] = await Promise.all([fetchBuffer(sumsUrl), fetchBuffer(archiveUrl)]);
  const expected = parseChecksum(sumsBuf.toString("utf8"), archiveName);
  const actual = crypto.createHash("sha256").update(archiveBuf).digest("hex").toLowerCase();
  if (actual !== expected) {
    fs.rmSync(destDir, { recursive: true, force: true });
    throw new Error(`SHA-256 mismatch for ${archiveName}: expected ${expected}, got ${actual}`);
  }

  const tmpArchive = path.join(destDir, archiveName);
  fs.writeFileSync(tmpArchive, archiveBuf);
  try {
    if (ext === "tar.gz") {
      execFileSync("tar", ["-xzf", tmpArchive, "--strip-components=1", "-C", destDir], { stdio: "pipe" });
    } else {
      execFileSync("powershell", ["-NoProfile", "-Command", `Expand-Archive -Path '${tmpArchive}' -DestinationPath '${destDir}' -Force`], { stdio: "pipe" });
    }
    if (process.platform !== "win32" && fs.existsSync(binPath)) {
      fs.chmodSync(binPath, 0o755);
    }
  } catch (err) {
    fs.rmSync(destDir, { recursive: true, force: true });
    throw err;
  } finally {
    if (fs.existsSync(tmpArchive)) fs.unlinkSync(tmpArchive);
  }
  if (!fs.existsSync(binPath)) {
    fs.rmSync(destDir, { recursive: true, force: true });
    throw new Error(`Extracted archive missing expected binary ${bin}`);
  }
  return binPath;
}

ensureBinary()
  .then((binPath) => {
    const res = spawnSync(binPath, process.argv.slice(2), { stdio: "inherit" });
    process.exit(res.status === null ? 1 : res.status);
  })
  .catch((err) => {
    console.error(`axon npm shim error: ${err.message}`);
    process.exit(1);
  });
