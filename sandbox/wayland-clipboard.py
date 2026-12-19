#!/usr/bin/env python3
"""A Wayland clipboard for OpenCode that copies through sbx's clipboard scripts.

OpenCode's TUI (OpenTUI) copies by owning the Wayland selection through the wlr data-control
protocol; it never runs wl-copy or xclip. sbx's own Wayland bridge reads that selection but
doesn't put it on the host clipboard, while its sbx-clipboard-write script does. This server
speaks the slice of the protocol OpenTUI uses and turns each copy into a sbx-clipboard-write
call. Pastes read through sbx-clipboard, which serves images from the host (sbx passes no text
in; text pastes come from the terminal). launch.sh starts it and points OpenCode at its socket.

Usage: wayland-clipboard.py <socket path>
"""
import os
import select
import socket
import struct
import subprocess
import sys

BIN = os.environ.get("AGENT_SANDBOX_CLIPBOARD_BIN", "/usr/local/bin")
WRITE = os.path.join(BIN, "sbx-clipboard-write")
READ = os.path.join(BIN, "sbx-clipboard")
TEXT_TYPES = ("text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "STRING", "TEXT")

# The globals offered: (name, interface, version).
SEAT, MANAGER = 1, 2
GLOBALS = [(SEAT, "wl_seat", 2), (MANAGER, "zwlr_data_control_manager_v1", 1)]


def pack_string(s):
    b = s.encode() + b"\0"
    return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def uint(self):
        (v,) = struct.unpack_from("<I", self.data, self.pos)
        self.pos += 4
        return v

    def string(self):
        n = self.uint()
        s = self.data[self.pos:self.pos + n - 1].decode(errors="replace")
        self.pos += n + (-n % 4)
        return s


def host_types():
    """The MIME types sbx says the host clipboard holds, one per line."""
    try:
        out = subprocess.run([READ, ""], capture_output=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    return [t for t in out.decode(errors="replace").split() if t]


def copy_to_host(text):
    try:
        subprocess.run([WRITE], input=text, timeout=10,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        pass


class Client:
    def __init__(self, server, sock):
        self.server, self.sock = server, sock
        self.buf, self.fds = b"", []
        self.objects = {1: ("wl_display", None)}
        self.next_server_id = 0xFF000000
        self.devices = {}  # device id -> MIME types last announced to it

    def send(self, obj, opcode, payload=b"", fds=()):
        msg = struct.pack("<II", obj, ((8 + len(payload)) << 16) | opcode) + payload
        try:
            if fds:
                socket.send_fds(self.sock, [msg], list(fds))
            else:
                self.sock.sendall(msg)
        except OSError:
            self.server.drop(self)

    def delete(self, obj):
        self.objects.pop(obj, None)
        self.devices.pop(obj, None)
        if obj < 0xFF000000:
            self.send(1, 1, struct.pack("<I", obj))  # wl_display.delete_id

    def receive(self):
        try:
            data, fds, _, _ = socket.recv_fds(self.sock, 65536, 28)
        except OSError:
            data, fds = b"", []
        if not data:
            self.server.drop(self)
            return
        self.buf += data
        self.fds += fds
        while len(self.buf) >= 8:
            obj, word = struct.unpack_from("<II", self.buf)
            size = word >> 16
            if size < 8 or len(self.buf) < size:
                break
            body, self.buf = self.buf[8:size], self.buf[size:]
            self.dispatch(obj, word & 0xFFFF, Reader(body))

    def announce(self, device):
        """Offer the host clipboard's current types to a data device, when they changed."""
        types = host_types()
        if types == self.devices.get(device):
            return
        self.devices[device] = types
        if not types:
            self.send(device, 1, struct.pack("<I", 0))  # selection(null)
            return
        offer = self.next_server_id
        self.next_server_id += 1
        self.objects[offer] = ("offer", None)
        self.send(device, 0, struct.pack("<I", offer))  # data_offer
        for t in types:
            self.send(offer, 0, pack_string(t))  # offer.offer
        self.send(device, 1, struct.pack("<I", offer))  # selection

    def dispatch(self, obj, op, r):
        kind, data = self.objects.get(obj, (None, None))
        if kind == "wl_display":
            new = r.uint()
            if op == 0:  # sync: a client waits on it before reading the selection
                for device in list(self.devices):
                    self.announce(device)
                self.send(new, 0, struct.pack("<I", 0))  # wl_callback.done
                self.send(1, 1, struct.pack("<I", new))  # delete_id
            elif op == 1:  # get_registry
                self.objects[new] = ("registry", None)
                for name, iface, version in GLOBALS:
                    self.send(new, 0, struct.pack("<I", name) + pack_string(iface) + struct.pack("<I", version))
        elif kind == "registry" and op == 0:  # bind
            name, _, version, new = r.uint(), r.string(), r.uint(), r.uint()
            if name == SEAT:
                self.objects[new] = ("seat", None)
                self.send(new, 0, struct.pack("<I", 0))  # capabilities: none
                if version >= 2:
                    self.send(new, 1, pack_string("seat0"))  # name
            elif name == MANAGER:
                self.objects[new] = ("manager", None)
        elif kind == "seat" and op == 3:  # release
            self.delete(obj)
        elif kind == "manager":
            if op == 0:  # create_data_source
                self.objects[r.uint()] = ("source", [])
            elif op == 1:  # get_data_device
                device = r.uint()
                self.objects[device] = ("device", None)
                self.announce(device)
            elif op == 2:
                self.delete(obj)
        elif kind == "device":
            if op == 0:  # set_selection
                source = r.uint()
                if source:
                    self.server.select(self, source)
            elif op == 1:
                self.delete(obj)
        elif kind == "source":
            if op == 0:  # offer
                data.append(r.string())
            elif op == 1:
                self.delete(obj)
        elif kind == "offer":
            if op == 0:  # receive: write the host's data for this type into the client's fd
                mime = r.string()
                fd = self.fds.pop(0) if self.fds else None
                if fd is not None:
                    try:
                        subprocess.Popen([READ, mime], stdout=fd, stderr=subprocess.DEVNULL)
                    except OSError:
                        pass
                    os.close(fd)
            elif op == 1:
                self.delete(obj)


class Server:
    def __init__(self, path):
        self.listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.listener.bind(path)
        self.listener.listen(16)
        self.clients = {}  # socket fd -> Client
        self.pipes = {}  # pipe fd -> bytes read so far
        self.selection = None  # (client, source id) owning the selection

    def drop(self, client):
        if self.clients.pop(client.sock.fileno(), None) is None:
            return
        for fd in client.fds:
            os.close(fd)
        if self.selection and self.selection[0] is client:
            self.selection = None
        client.sock.close()

    def select(self, client, source):
        """A client copied: read its text through a pipe, then hand it to sbx."""
        if self.selection and self.selection != (client, source):
            old_client, old_source = self.selection
            if old_source in old_client.objects:
                old_client.send(old_source, 1)  # cancelled
        self.selection = (client, source)
        mimes = client.objects.get(source, (None, []))[1]
        mime = next((t for t in TEXT_TYPES if t in mimes), None)
        if mime is None:
            return
        r, w = os.pipe()
        client.send(source, 0, pack_string(mime), fds=[w])  # send(mime, fd)
        os.close(w)
        self.pipes[r] = b""

    def run(self):
        while True:
            watched = [self.listener] + [c.sock for c in self.clients.values()] + list(self.pipes)
            ready, _, _ = select.select(watched, [], [])
            for item in ready:
                if item is self.listener:
                    sock, _ = self.listener.accept()
                    self.clients[sock.fileno()] = Client(self, sock)
                elif isinstance(item, int):
                    chunk = os.read(item, 65536)
                    if chunk:
                        self.pipes[item] += chunk
                    else:
                        os.close(item)
                        text = self.pipes.pop(item)
                        if text:
                            copy_to_host(text)
                else:
                    client = self.clients.get(item.fileno())
                    if client:
                        client.receive()


def main():
    if len(sys.argv) != 2:
        print("usage: wayland-clipboard.py <socket path>", file=sys.stderr)
        return 2
    path = sys.argv[1]
    if os.path.exists(path):
        probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            probe.connect(path)
            return 0  # one already serves this socket (another opencode in this sandbox)
        except OSError:
            os.unlink(path)  # left by one that has exited
        finally:
            probe.close()
    Server(path).run()


if __name__ == "__main__":
    sys.exit(main())
