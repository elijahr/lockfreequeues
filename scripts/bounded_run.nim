## Portable bounded runner: `bounded_run <secs> <label> <exe>`.
##
## Fallback for hosts without GNU `timeout` (stock macOS and Windows runners).
## Runs `<exe>` with stdin from the null device, inherits stdout/stderr, and
## exits with the child's exit code. On timeout it terminates the child, kills
## it after a 10s grace (like `--kill-after=10`), prints
## `TIMEOUT: <label> exceeded <secs>s` to stderr and exits 124.
import std/[monotimes, os, osproc, strutils, times]
when defined(windows):
  import std/winlean
else:
  import std/posix

const KillGraceMs = 10_000

proc nullStdin() =
  when defined(windows):
    var sa = SECURITY_ATTRIBUTES(
      nLength: int32(sizeof(SECURITY_ATTRIBUTES)), bInheritHandle: 1
    )
    let h = createFileW(
      newWideCString("NUL"),
      GENERIC_READ,
      FILE_SHARE_READ or FILE_SHARE_WRITE,
      addr sa,
      OPEN_EXISTING,
      0,
      Handle(0),
    )
    if h == INVALID_HANDLE_VALUE or setStdHandle(STD_INPUT_HANDLE, h) == 0:
      quit("ERROR: bounded_run: cannot redirect stdin to NUL", 1)
  else:
    # dup2 rather than freopen: freopen'd descriptors are not inherited on macOS.
    let fd = posix.open("/dev/null", O_RDONLY)
    if fd < 0 or dup2(fd, 0) < 0:
      quit("ERROR: bounded_run: cannot redirect stdin to /dev/null", 1)
    if fd != 0:
      discard posix.close(fd)

proc main() =
  if paramCount() != 3:
    quit("usage: bounded_run <secs> <label> <exe>", 2)
  var secs = 0
  try:
    secs = parseInt(paramStr(1))
  except ValueError:
    discard
  if secs <= 0:
    quit("ERROR: bounded_run: <secs> must be a positive integer", 2)
  let label = paramStr(2)
  nullStdin()
  let p = startProcess(paramStr(3), options = {poParentStreams})
  # Poll rather than waitForExit(timeout): on POSIX that kills the child itself
  # on expiry, which would skip the terminate-then-kill grace.
  proc waitUpTo(ms: int): bool =
    let deadline = getMonoTime() + initDuration(milliseconds = ms)
    while p.running:
      if getMonoTime() >= deadline:
        return false
      sleep(25)
    true

  if waitUpTo(secs * 1000):
    let rc = p.waitForExit()
    p.close()
    quit(rc)
  p.terminate()
  if not waitUpTo(KillGraceMs):
    p.kill()
    discard p.waitForExit()
  p.close()
  stderr.writeLine "TIMEOUT: " & label & " exceeded " & $secs & "s"
  quit(124)

main()
