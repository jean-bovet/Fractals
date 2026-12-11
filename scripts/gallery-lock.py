#!/usr/bin/env python3
"""The gallery lock's holder: one gallery run at a time per repository (scripts/snapshot-gallery.sh).

    scripts/gallery-lock.py [--no-wait] LOCK WAIT COMMAND [ARG ...]

Takes an exclusive flock(2) on LOCK (created when missing), waiting up to WAIT seconds, then runs COMMAND as its child
and holds the lock until that child has ended: its cleanup included, whatever signal started it. The lock is this
process's own descriptor, never passed on to the child, so nothing the child leaves running keeps it.

- Held by someone else: prints `snapshot-gallery: waiting for another gallery run (up to WAIT s): <holder>` on stderr,
  then, if it is still held after WAIT seconds, `snapshot-gallery: another gallery run still holds the lock after WAIT
  s: <holder>` and exits 75 without running COMMAND. <holder> is the first line of LOCK (`pid <n> · <checkout> · since
  <start>`, written by the run that holds it, <start> being that pid's `LC_ALL=C ps -o lstart=`) when that pid is alive
  and its start time still matches the note's (a reused pid is not the holder), else `holder unknown` (an older copy of
  the script, a bare lockf, a line a killed run left). The pid is only read (ps), never signalled.
- --no-wait (the caller passed SIMULATOR_UDID: it holds a lease the script cannot give back): a held lock is exit 75 at
  once, `snapshot-gallery: another gallery run holds the lock; SIMULATOR_UDID given, so not waiting: <holder>`.
- 75 is this lock's status alone: a child that exits 75 (a pool or a build slot that gave up) makes the holder exit 1.
- INT, TERM or HUP while waiting: exits 130, 143 or 129, nothing run.
- INT, TERM or HUP while COMMAND runs: TERM is passed on to the child (a background child ignores INT), the holder keeps
  the lock until the child has ended, then exits 130, 143 or 129. A signal to the whole process group (Ctrl-C, a closed
  terminal) reaches the child directly too; the holder no longer lets go first, as a bare lockf in that group did on a
  HUP or TERM.
- The child killed outright (KILL): the holder sees it end at once and frees the lock.
- Otherwise exits with the child's status (128 + n for a child ended by signal n). Before letting go it empties LOCK, so
  the next waiter never reads a line of a run that is over.
"""
import errno
import fcntl
import os
import re
import signal
import subprocess
import sys
import time

STATUS = {signal.SIGINT: 130, signal.SIGTERM: 143, signal.SIGHUP: 129}


def start_time(pid):
    """The process's start time as `LC_ALL=C ps -o lstart=` prints it, whitespace normalised; "" when it is gone."""
    try:
        done = subprocess.run(["/bin/ps", "-o", "lstart=", "-p", pid], capture_output=True, text=True,
                              env={**os.environ, "LC_ALL": "C"})
    except OSError:
        return ""
    return " ".join(done.stdout.split()) if done.returncode == 0 else ""


def holder(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            line = f.readline().rstrip("\n")
    except OSError:
        line = ""
    match = re.fullmatch(r"pid ([0-9]+) · .* · since (.+)", line)
    if match:
        started = start_time(match.group(1))
        if started and started == " ".join(match.group(2).split()):
            return line
    return "holder unknown"


def try_lock(fd):
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return True
    except OSError as e:
        if e.errno in (errno.EWOULDBLOCK, errno.EAGAIN):
            return False
        raise


def main():
    argv = sys.argv[1:]
    no_wait = bool(argv) and argv[0] == "--no-wait"
    if no_wait:
        argv = argv[1:]
    if len(argv) < 3:
        sys.exit("usage: gallery-lock.py [--no-wait] LOCK WAIT COMMAND [ARG ...]")
    path, wait, command = argv[0], float(argv[1]), argv[2:]
    received = []
    child = None
    starting = False   # from the moment the child may exist: a signal is only recorded, then passed on to it

    def on_signal(signum, _frame):
        if not received:
            received.append(signum)
        if child is not None and child.poll() is None:
            try:
                child.send_signal(signal.SIGTERM)
            except OSError:
                pass
        elif child is None and not starting:
            sys.exit(STATUS[signum])   # still waiting for the lock: nothing to clean up

    for signum in STATUS:
        signal.signal(signum, on_signal)

    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o644)   # not inheritable (PEP 446): the child never holds it
    if not try_lock(fd):
        if no_wait:
            print("snapshot-gallery: another gallery run holds the lock; SIMULATOR_UDID given, so not waiting: "
                  f"{holder(path)}", file=sys.stderr, flush=True)
            sys.exit(75)
        print(f"snapshot-gallery: waiting for another gallery run (up to {wait:g} s): {holder(path)}", file=sys.stderr, flush=True)
        deadline = time.monotonic() + wait
        while not try_lock(fd):
            if time.monotonic() >= deadline:
                print(f"snapshot-gallery: another gallery run still holds the lock after {wait:g} s: {holder(path)}",
                      file=sys.stderr, flush=True)
                sys.exit(75)
            time.sleep(0.2)

    starting = True
    child = subprocess.Popen(command)
    if received:   # a signal that came between the lock and the start
        child.send_signal(signal.SIGTERM)
    while True:
        try:
            status = child.wait()
            break
        except InterruptedError:
            continue
    try:
        os.ftruncate(fd, 0)
    except OSError:
        pass
    os.close(fd)   # the lock goes with the descriptor
    if received:
        sys.exit(STATUS[received[0]])
    if status == 75:   # not the lock: a pool or a build slot that gave up later in the run
        sys.exit(1)
    sys.exit(128 - status if status < 0 else status)


if __name__ == "__main__":
    main()
