import std/[os, strutils]

let repoRoot = parentDir(thisDir())
switch("path", repoRoot / "src")

# Project-scoped test cache & binary isolation (prevents ~/.cache/nim and tests/ pollution)
let testCacheRoot = getEnv("NIMCACHE", repoRoot / "nimcache") / "tests"
switch("nimcache", testCacheRoot / projectName())
switch("outdir", repoRoot / "nimcache" / "bin")
