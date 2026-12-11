#!/usr/bin/env python3
"""The gallery lock's holder: one gallery run at a time per repository (scripts/snapshot-gallery.sh).

    scripts/gallery-lock.py LOCK WAIT COMMAND [ARG ...]

Takes an exclusive flock(2) on LOCK (created when missing), waiting up to WAIT seconds, then runs COMMAND as its child
and holds the lock until that child has ended: its cleanup included, whatever signal started it. The lock is this
process's own descriptor, never passed on to the child, so nothing the child leaves running keeps it.

- Held by someone else: prints `snapshot-gallery: waiting for another gallery run (up to WAIT s): <holder>` on stderr,
  then, if it is still held after WAIT seconds, `snapshot-gallery: another gallery run still holds the lock after WAIT
  s: <holder>` and exits 75 without running COMMAND. <holder> is the first line of LOCK when it names a live process
  (`pid <n> · <checkout> · since <time>`, written by the run that holds it), else `holder not recorded` (an older copy of
  the script, a bare lockf, a line a killed run left). The pid is only read (kill -0), never signalled.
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
import signal
import subprocess
import sys
import time

STATUS = {signal.SIGINT: 130, signal.SIGTERM: 143, signal.SIGHUP: 129}


def holder(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            line = f.readline().rstrip("\n")
    except OSError:
        line = ""
    if line.startswith("pid "):
        pid = line[4:].split(" ", 1)[0]
        if pid.isdigit():
            try:
                os.kill(int(pid), 0)
                return line
            except PermissionError:
                return line
            except OSError:
                pass
    return "holder not recorded"


def try_lock(fd):
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return True
    except OSError as e:
        if e.errno in (errno.EWOULDBLOCK, errno.EAGAIN):
            return False
        raise


def main():
    if len(sys.argv) < 4:
        sys.exit("usage: gallery-lock.py LOCK WAIT COMMAND [ARG ...]")
    path, wait, command = sys.argv[1], float(sys.argv[2]), sys.argv[3:]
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
    sys.exit(128 - status if status < 0 else status)


if __name__ == "__main__":
    main()
