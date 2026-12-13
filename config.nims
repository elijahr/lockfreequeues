import std/os

# begin Nimble config (version 2)
when withDir(thisDir(), system.fileExists("nimble.paths")):
  include "nimble.paths"
# end Nimble config

when not defined(windows) and not defined(wasm) and not defined(emscripten):
  let repoRoot = thisDir()
  switch("passC", "-ffile-prefix-map=" & repoRoot & "=/lockfreequeues")

  if getEnv("CCACHE_DISABLE") != "1" and getEnv("POLYFORM_NO_CCACHE") != "1":
    for dir in [
      "/opt/homebrew/opt/ccache/libexec", "/usr/local/opt/ccache/libexec",
      "/usr/lib/ccache", "/usr/lib64/ccache", "/usr/lib/ccache/bin",
    ]:
      if dirExists(dir):
        var wrapped = false
        if fileExists(dir / "clang"):
          switch("clang.exe", dir / "clang")
          wrapped = true
        if fileExists(dir / "clang++"):
          switch("clang.cpp.exe", dir / "clang++")
          wrapped = true
        if fileExists(dir / "gcc"):
          switch("gcc.exe", dir / "gcc")
          wrapped = true
        if fileExists(dir / "g++"):
          switch("gcc.cpp.exe", dir / "g++")
          wrapped = true
        if wrapped:
          if getEnv("CCACHE_BASEDIR").len == 0:
            putEnv("CCACHE_BASEDIR", repoRoot)
          if getEnv("CCACHE_NOHASHDIR").len == 0:
            putEnv("CCACHE_NOHASHDIR", "1")
          if getEnv("CCACHE_SLOPPINESS").len == 0:
            putEnv("CCACHE_SLOPPINESS", "pch_defines,locale")
          break
