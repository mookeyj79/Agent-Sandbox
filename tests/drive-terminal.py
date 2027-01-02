#!/usr/bin/env python3
"""Runs a command in a terminal and plays a script against it, for terminal-relay.bats.

Usage: drive-terminal.py <step>... -- <command> [args...]
Steps: expect:<text>  wait up to 10 s for new output holding the text (\\x1b and so on work)
       send:<text>    type it
       size:<rows>x<cols>, signal:<NAME>, hangup (close the terminal), pause:<seconds>,
       stall:<seconds> (a pause in which the terminal reads nothing)
Gives up after 30 s.
Prints everything the command wrote, then "exit status <n>".
"""
import fcntl
import os
import pty
import select
import signal
import struct
import sys
import termios
import time

at = sys.argv.index("--")
steps, command = sys.argv[1:at], sys.argv[at + 1:]
child, master = pty.fork()
if child == 0:
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    os.execvp(command[0], command)
seen, new = b"", b""
signal.signal(signal.SIGALRM, lambda *_: fail("still going after 30 s"))
signal.alarm(30)


def read(seconds):
    global seen, new
    if not select.select([master], [], [], seconds)[0]:
        return True
    try:
        data = os.read(master, 65536)
    except OSError:
        return False
    seen, new = seen + data, new + data
    return bool(data)


def fail(why):
    os.kill(child, signal.SIGKILL)
    print(seen.decode(errors="replace"))
    sys.exit(f"drive-terminal: {why}")


for step in steps:
    what, _, value = step.partition(":")
    text = value.encode().decode("unicode_escape").encode("latin-1")
    if what == "expect":
        end = time.monotonic() + 10
        while text not in new:
            if time.monotonic() > end or not read(0.1) and text not in new:
                fail(f"never saw {value!r}")
        new = new[new.index(text) + len(text):]
    elif what == "send":
        os.write(master, text)
    elif what == "size":
        rows, cols = map(int, value.split("x"))
        fcntl.ioctl(master, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    elif what == "signal":
        os.kill(child, getattr(signal, value))
    elif what == "pause":
        end = time.monotonic() + float(value)
        while (left := end - time.monotonic()) > 0 and read(left):
            pass
    elif what == "stall":
        time.sleep(float(value))
    elif what == "hangup":
        os.close(master)
        master = None
        break
    else:
        fail(f"unknown step {step!r}")

end = time.monotonic() + 10
while master is not None and time.monotonic() < end and read(0.1):
    pass
while time.monotonic() < end:
    pid, status = os.waitpid(child, os.WNOHANG)
    if pid:
        print(seen.decode(errors="replace"))
        print("exit status", os.waitstatus_to_exitcode(status))
        sys.exit(0)
    time.sleep(0.05)
fail("the command didn't exit")
