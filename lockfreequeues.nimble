import std/[os, strutils]

# Package
version = "5.1.9"
author = "Elijah Shaw-Rutschman"
description = "Compatibility facade for lockfree — lock-free queues for Nim."
license = "MIT"
srcDir = "src"
entryPoints = @["tests/test.nim"]

# Dependencies
requires "nim >= 2.2.10"
requires "unittest2"
requires "lockfree >= 0.6.7 & < 0.7.0"
requires "typestates >= 0.14.1"

# Bounded test runner
#
# std/unittest has no per-test timeout, so every suite runs under a wall-clock
# bound enforced here. Compilation is unbounded; execution is wrapped in GNU
# `timeout --kill-after=10 <secs>` with stdin redirected from the null device so
# a suite can never block on a TTY read. Without GNU `timeout`/`gtimeout` (stock
# macOS, Windows) it falls back to scripts/bounded_run.nim, a portable Nim
# runner with the same semantics; `LOCKFREEQUEUES_FORCE_PORTABLE_TIMEOUT=1` forces
# that fallback. Override the budget with
# `LOCKFREEQUEUES_TEST_TIMEOUT=<secs>`; `=0` disables the bound for
# local debugging only.

const
  DefaultSuiteTimeoutSec = 300
  TimeoutEnvVar = "LOCKFREEQUEUES_TEST_TIMEOUT"
  ForcePortableEnvVar = "LOCKFREEQUEUES_FORCE_PORTABLE_TIMEOUT"

proc suiteTimeoutSec(default: int): int =
  if not existsEnv(TimeoutEnvVar):
    return default
  let raw = getEnv(TimeoutEnvVar).strip()
  try:
    result = parseInt(raw)
  except ValueError:
    quit("ERROR: " & TimeoutEnvVar & "='" & raw & "' is not an integer", 1)
  if result < 0:
    quit("ERROR: " & TimeoutEnvVar & " must be >= 0 (got " & raw & ")", 1)

proc gnuTimeoutExe(): string =
  ## Resolve a GNU-compatible `timeout` (empty when absent or when the portable
  ## runner is forced). Windows' `timeout.exe` fails the `--version` probe.
  if getEnv(ForcePortableEnvVar) == "1":
    return ""
  for candidate in ["gtimeout", "timeout"]:
    let exe = findExe(candidate)
    if exe.len > 0 and gorgeEx(quoteShell(exe) & " --version").exitCode == 0:
      return exe

var portableRunnerBuilt = false

proc portableRunner(): string =
  ## Compile scripts/bounded_run.nim once per nimble invocation (nim's own
  ## cache keeps repeat builds cheap): the fallback bound for hosts without GNU
  ## `timeout` (stock macOS, Windows).
  let
    src = thisDir() / "scripts" / "bounded_run.nim"
    dir = thisDir() / "nimcache" / "tools"
  result = dir / "bounded_run" & ExeExt
  if not portableRunnerBuilt:
    mkDir dir
    # Build under a unique name, then rename into place: concurrent nimble runs
    # (e.g. `just test` + `just test-fast`) never see a half-written binary.
    # NimScript has no pid/clock: take a per-process token from the shell
    # (`$$` is the pid of that shell; cmd.exe's %RANDOM% on Windows).
    when defined(windows):
      const tokenCmd = "echo %RANDOM%%RANDOM%%RANDOM%"
    else:
      const tokenCmd = "echo $$"
    let
      token = gorgeEx(tokenCmd).output.strip()
      tmp = dir / ("bounded_run_" & token & ExeExt)
    try:
      let (output, code) =
        gorgeEx("nim c --hints:off -o:" & quoteShell(tmp) & " " & quoteShell(src))
      if code != 0:
        quit(
          "ERROR: cannot build the portable bounded runner " & src &
            "; refusing to run test suites unbounded (install GNU coreutils, or set " &
            TimeoutEnvVar & "=0 to opt out for local debugging)\n" & output,
          1,
        )
      try:
        mvFile(tmp, result)
      except OSError:
        # Windows cannot replace a running binary; the existing one is equivalent.
        if not fileExists(result):
          quit("ERROR: cannot install the portable bounded runner at " & result, 1)
    finally:
      if fileExists(tmp):
        rmFile(tmp)
    portableRunnerBuilt = true

proc pruneTestBinaries() =
  ## Remove compiled test binaries without an extension left in tests/.
  for file in listFiles("tests"):
    let (_, _, ext) = splitFile(file)
    if ext.len == 0 and file.fileExists:
      try:
        rmFile(file)
      except OSError:
        discard

proc runSuite(
    file: string,
    timeoutSec = DefaultSuiteTimeoutSec,
    extraCompileFlags = "",
    backend = "c",
    variant = "",
    removeSourceAfterCompile = false,
) =
  ## Compile `file`, then execute it under a wall-clock bound. The compiled
  ## binary is removed afterwards whether the suite passes, fails, or times out.
  ## With `removeSourceAfterCompile` the generated source is deleted as soon as
  ## it is compiled, so it cannot outlive a killed or timed-out run.
  let
    secs = suiteTimeoutSec(timeoutSec)
    gnu =
      if secs == 0:
        ""
      else:
        gnuTimeoutExe()
    portable =
      if secs == 0 or gnu.len > 0:
        ""
      else:
        portableRunner()
    binName =
      if variant.len > 0:
        splitFile(file).name & "_" & variant
      else:
        splitFile(file).name
    bin = thisDir() / "nimcache" / "bin" / binName & ExeExt
  when defined(windows):
    const devNull = "NUL"
  else:
    const devNull = "/dev/null"
  try:
    var compileCmd = "nim " & backend & " --hints:off"
    if variant.len > 0:
      let cacheDir = thisDir() / "nimcache" / ("lockfreequeues_" & variant)
      compileCmd.add " --nimcache:" & quoteShell(cacheDir)
    if extraCompileFlags.len > 0:
      compileCmd.add " " & extraCompileFlags
    compileCmd.add " -o:" & quoteShell(bin) & " " & quoteShell(file)
    exec compileCmd
    if removeSourceAfterCompile and fileExists(file):
      rmFile(file)
    # No early `return` in this try: on Nim >= 2.4 a `return` inside try/finally
    # trips the NimScript VM assertion `savedPC < 0` (vm.nim), so branch instead.
    if secs == 0:
      echo "WARNING: " & TimeoutEnvVar & "=0; running " & file & " unbounded"
      exec quoteShell(bin) & " < " & devNull
    elif portable.len > 0:
      # No shell constructs: the helper nulls stdin, enforces the bound and
      # prints the TIMEOUT report itself.
      exec quoteShell(portable) & " " & $secs & " " & quoteShell(file) & " " &
        quoteShell(bin)
    else:
      let bounded =
        quoteShell(gnu) & " --kill-after=10 " & $secs & " " & quoteShell(bin) & " < " &
        devNull
      when defined(windows):
        exec bounded
      else:
        # The report is assembled by printf so the literal marker never appears in
        # the command text that nimscript echoes on any non-zero exit.
        exec bounded & " || { rc=$?; if [ $rc -eq 124 ] || [ $rc -eq 137 ]; then " &
          "printf '%sOUT: %s exceeded %ss\\n' TIME " & quoteShell(file) & " " & $secs &
          " >&2; fi; exit $rc; }"
  finally:
    if fileExists(bin):
      rmFile(bin)

# Tasks

task test, "Runs the test suite (each variant bounded by a wall-clock timeout)":
  try:
    # C with default MM (orc) and lock-free atomic enforcement (ensures no spinlock fallback)
    runSuite(
      "tests/test.nim",
      extraCompileFlags = "--mm:orc -d:nimEnforceLockFreeAtomics --threads:on",
      variant = "orc",
    )

    # C++
    runSuite(
      "tests/test.nim",
      extraCompileFlags = "--threads:on",
      backend = "cpp",
      variant = "cpp",
    )

    # Test with different memory managers (arc with lock-free atomic enforcement, refc)
    runSuite(
      "tests/test.nim",
      extraCompileFlags = "--mm:arc -d:nimEnforceLockFreeAtomics --threads:on",
      variant = "arc",
    )
    runSuite(
      "tests/test.nim", extraCompileFlags = "--mm:refc --threads:on", variant = "refc"
    )

    if getEnv("SANITIZE_THREADS") != "no":
      # C (with thread sanitization, requires atomicArc for thread-safe refcounting)
      runSuite(
        "tests/test.nim",
        extraCompileFlags =
          "--cc:clang --mm:atomicArc --passC:\"-fsanitize=thread\" --passL:\"-fsanitize=thread\" --threads:on",
        variant = "tsan",
      )

    if getEnv("SANITIZE_ADDRESS") != "no":
      # C (with address sanitization)
      runSuite(
        "tests/test.nim",
        extraCompileFlags =
          "--cc:clang --passC:\"-fsanitize=address\" --passL:\"-fsanitize=address\" --threads:on",
        variant = "asan",
      )
  finally:
    pruneTestBinaries()

task testFast, "Runs the default ORC test suite once (bounded timeout)":
  try:
    runSuite(
      "tests/test.nim",
      extraCompileFlags = "--mm:orc -d:nimEnforceLockFreeAtomics --threads:on",
      variant = "orc",
    )
  finally:
    pruneTestBinaries()

task examples, "Runs the examples":
  # Bounded queue examples
  exec "nim c --threads:on -r -f examples/sipsic.nim"
  exec "nim c --threads:on -r -f examples/sipmuc.nim"
  exec "nim c --threads:on -r -f examples/mupsic.nim"
  exec "nim c --threads:on -r -f examples/mupmuc.nim"
  # Advanced examples
  exec "nim c --threads:on -r -f examples/audio_buffer.nim"
  exec "nim c --threads:on -r -f examples/task_fanout.nim"
  exec "nim c --threads:on -r -f examples/event_collector.nim"
  exec "nim c --threads:on -r -f examples/job_scheduler.nim"
