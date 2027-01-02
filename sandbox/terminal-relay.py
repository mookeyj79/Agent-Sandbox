#!/usr/bin/env python3
"""Runs an agent in a terminal of its own and drops ctrl-z on the way in.

An agent that reads ctrl-z suspends itself and waits for a shell to continue it. In the sandbox
there is no shell above it, so the session would hang. Everything else passes through unchanged,
both ways (docs/adr/0007-our-own-terminal-relay.md). launch.sh starts it when there's a terminal.

Usage: terminal-relay.py <command> [args...]
"""
import errno
import fcntl
import os
import re
import select
import signal
import sys
import termios
import time
import tty

# The forms of ctrl-z: the plain byte, CSI 122;5u (kitty keyboard protocol, which may add the
# shifted key, the event type and the text) and CSI 27;5;122~ (xterm's modifyOtherKeys).
CTRL_Z = re.compile(rb"\x1a|\x1b\[122(?::[0-9:]*)?;([0-9]+)(?::[0-9]+)?(?:;[0-9:]*)?u|\x1b\[27;([0-9]+);122~")
# An escape sequence that a read may have cut short.
UNFINISHED = re.compile(rb"\x1b(?:\[[0-9;:]*)?\Z")
# How long to wait for the rest of one: too short to notice on the Escape key.
WAIT = 0.05
# Modifiers are sent as 1 + these bits. Shift, Caps Lock and Num Lock don't matter.
ALT, CTRL, SUPER, HYPER, META = 2, 4, 8, 16, 32
# Stop reading from one side while this much waits to be written to the other.
FULL = 1 << 18


def drop_ctrl_z(data):
    def replace(match):
        mods = match[1] or match[2]
        if mods is None:
            return b""
        held = (int(mods) - 1) & (ALT | CTRL | SUPER | HYPER | META)
        return b"" if held == CTRL else match[0]
    return CTRL_Z.sub(replace, data)


def agent_env():
    """The environment as it was: Python adds LC_CTYPE when the locale is C."""
    env = dict(os.environ)
    try:
        with open("/proc/self/environ", "rb") as f:
            if not any(v.startswith(b"LC_CTYPE=") for v in f.read().split(b"\0")):
                env.pop("LC_CTYPE", None)
    except OSError:
        pass
    return env


def run(command):
    """Becomes the command, with the signals Python ignores back at their defaults."""
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    signal.signal(signal.SIGXFSZ, signal.SIG_DFL)
    try:
        os.execvpe(command[0], command, agent_env())
    except OSError as e:
        print(f"[X] Couldn't start {command[0]}: {e.strerror}", file=sys.stderr, flush=True)
        os._exit(127 if e.errno == errno.ENOENT else 126)


def copy_size(master):
    try:
        fcntl.ioctl(master, termios.TIOCSWINSZ, fcntl.ioctl(0, termios.TIOCGWINSZ, bytes(8)))
    except OSError:
        pass


def open_output():
    """The user's terminal, opened again so that writes to it never block. Setting that on fd 1
    would set it for every process sharing it."""
    try:
        return os.open("/dev/tty", os.O_WRONLY | os.O_NOCTTY | os.O_NONBLOCK | os.O_CLOEXEC)
    except OSError:
        return 1


def relay(master, child, wake, out):
    """Copies both ways until the agent exits; returns its exit status."""
    to_agent, to_user, held = b"", b"", b""
    held_since = 0.0
    user_here = agent_here = True
    while True:
        reads = [wake]
        if user_here and len(to_agent) < FULL:
            reads.append(0)
        if agent_here and len(to_user) < FULL:
            reads.append(master)
        writes = ([master] if to_agent and agent_here else []) + ([out] if to_user else [])
        timeout = max(0, held_since + WAIT - time.monotonic()) if held else None
        ready, writable, _ = select.select(reads, writes, [], timeout)

        if wake in ready:
            for number in os.read(wake, 512):
                if number == signal.SIGWINCH:
                    copy_size(master)
                elif number != signal.SIGCHLD:
                    os.kill(child, number)
            pid, status = os.waitpid(child, os.WNOHANG)
            if pid:
                finish(master, to_user, out)
                return status
        if 0 in ready:
            try:
                data = os.read(0, 65536)
            except OSError:
                data = b""
            if data:
                data = drop_ctrl_z(held + data)
                cut = UNFINISHED.search(data)
                held = cut[0] if cut else b""
                held_since = time.monotonic()
                to_agent += data[:len(data) - len(held)]
            else:
                # The user's terminal is gone, so the agent's goes too.
                user_here = False
                os.kill(child, signal.SIGHUP)
        elif held and time.monotonic() >= held_since + WAIT:
            to_agent, held = to_agent + held, b""
        if master in ready:
            try:
                to_user += os.read(master, 65536)
            except BlockingIOError:
                pass
            except OSError:
                agent_here = False   # nothing has its terminal open any more; its exit follows
        if master in writable:
            try:
                to_agent = to_agent[os.write(master, to_agent):]
            except BlockingIOError:
                pass
            except OSError:
                to_agent = b""
        if out in writable:
            try:
                to_user = to_user[os.write(out, to_user):]
            except BlockingIOError:
                pass
            except OSError:
                to_user = b""


def finish(master, to_user, out):
    """Writes what the agent printed last."""
    try:
        while data := os.read(master, 65536):
            to_user += data
    except OSError:
        pass
    while to_user:
        select.select([], [out], [])
        try:
            to_user = to_user[os.write(out, to_user):]
        except BlockingIOError:
            pass
        except OSError:
            return


def main(command):
    try:
        mode = termios.tcgetattr(0)
        master, agent_tty = os.openpty()
        termios.tcsetattr(agent_tty, termios.TCSANOW, mode)
        copy_size(master)
        os.set_blocking(master, False)
        wake, woken = os.pipe()
        os.set_blocking(wake, False)
        os.set_blocking(woken, False)
        child = os.fork()
    except (OSError, termios.error) as e:
        print(f"[!] Couldn't set up the terminal relay ({e}), so ctrl-z will hang the agent: don't press it",
              file=sys.stderr, flush=True)
        run(command)
    if child == 0:
        os.login_tty(agent_tty)
        run(command)
    os.close(agent_tty)
    signal.set_wakeup_fd(woken, warn_on_full_buffer=False)
    for number in (signal.SIGCHLD, signal.SIGWINCH, signal.SIGTERM, signal.SIGHUP, signal.SIGINT, signal.SIGQUIT):
        signal.signal(number, lambda *_: None)
    os.write(woken, bytes([signal.SIGWINCH, signal.SIGCHLD]))   # for any that came before the handlers
    try:
        tty.setraw(0, termios.TCSANOW)
        status = relay(master, child, wake, open_output())
    finally:
        try:
            termios.tcsetattr(0, termios.TCSADRAIN, mode)
        except termios.error:
            pass
    code = os.waitstatus_to_exitcode(status)
    return code if code >= 0 else 128 - code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
