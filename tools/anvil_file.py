#!/usr/bin/env python3
"""anvil_file.py - put a file on the board's medium, or fetch one, over the network console.

    python tools/anvil_file.py <board-ip> put <local file> <path on the board>
    python tools/anvil_file.py <board-ip> get <path on the board> <local file>

It works at the prompt and beside a running program (chapter 4), because neither command needs a place in the
board's memory: putfile writes what it receives, getfile sends what it reads (Anvil/Core/file_transfer_cmd.pbi has
the wire). A path is as at the prompt, 2:/folder/name for partition 2.

put has the board read what it stored back and compares the checksum before the file gets its new content. If anything goes wrong, the file on the medium is
what it was. get asks for the file in pieces, checks each one's count and CRC-32, and asks again for one that was
damaged on the way; the local file is written when all of it is here. Exit 0 when it is done, 1 when it is not.
"""
import base64
import os
import re
import socket
import struct
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from anvil_wifi import PORT, bound_udp_socket   # noqa: E402

CHUNK = 1024                    # file bytes in a datagram, behind its offset
PIECE = 0x40000                 # what getfile sends for one command at most
END, GIVEN_UP, OK, BAD = 0xFFFFFFFF, 0xFFFFFFFE, 0xF0F0F0F0, 0xE1E1E1E1
QUIET = 12.0                    # without an answer this long the transfer is over; the board waits longer
WORK_QUIET = 45.0               # while the board looks at what it stored: one step can wait this long for a program
WORK_MOST = 1800.0              # and all of that together


def frame(crc, offset, data=b""):
    """A datagram no console can take for typing (Anvil/Core/netconsole.pbi)."""
    return b"\0ANV" + struct.pack("<II", crc, offset) + data


def drain(s):
    s.settimeout(0)
    try:
        while True:
            s.recvfrom(4096)
    except OSError:
        pass


def text_until(s, done, seconds):
    """What the board says until done(text) is true or it has been quiet for so long."""
    buf, end = b"", time.time() + seconds
    s.settimeout(0.3)
    while time.time() < end:
        try:
            data = s.recvfrom(4096)[0]
        except socket.timeout:
            continue
        except ConnectionResetError:
            continue
        buf += data
        end = time.time() + seconds
        if done(buf):
            break
    return buf.decode("utf-8", "replace")


def ask(s, ip, line, done, seconds):
    drain(s)
    s.sendto((line + "\r").encode(), (ip, PORT))
    return text_until(s, done, seconds)


def prompt(buf):
    return b"pmf> " in buf[-16:]


def put(s, ip, local, path):
    with open(local, "rb") as f:
        data = f.read()
    n, crc = len(data), zlib.crc32(data) & 0xFFFFFFFF
    said = ask(s, ip, 'putfile "%s" %X %08X' % (path, n, crc), lambda b: re.search(rb"rdy framed\r?\n", b) is not None or prompt(b), 40.0)
    if re.search(r"rdy framed\r?\n", said) is None:
        print("the board did not take it:\n" + (said.strip() or "(it said nothing)"))
        return 1
    t0, off = time.monotonic(), 0
    s.settimeout(1.0)
    while off < n:
        packet, word, end = frame(crc, off, data[off:off + CHUNK]), None, time.monotonic() + QUIET
        while word != off and time.monotonic() < end:      # a step on the medium comes before some of the answers
            s.sendto(packet, (ip, PORT))
            word = answer(s, off)
            if word == BAD:                                # nothing of the file is sent after this
                print("the board stopped it:\n" + text_until(s, prompt, 3.0).replace("pmf> ", "").strip())
                return 1
        if word != off:
            for _ in range(3):
                s.sendto(frame(crc, GIVEN_UP), (ip, PORT))
            print("no answer for the bytes at %d in %d seconds. The file on the board is what it was." % (off, QUIET))
            return 1
        off += CHUNK
        if sys.stdout.isatty():
            sys.stdout.write("\r  %d of %d bytes" % (min(off, n), n))
    if sys.stdout.isatty():
        print()
    # The board reads all of it back before it answers, a step at a time beside a program, and says about once a second
    # that it is still at work. That is waited for, for WORK_MOST in all.
    begun = heard = time.monotonic()
    asked, done = 0.0, 0
    while time.monotonic() - heard < WORK_QUIET and time.monotonic() - begun < WORK_MOST:
        if time.monotonic() - asked > 5:
            s.sendto(frame(crc, END), (ip, PORT))
            asked = time.monotonic()
        word = answer(s, None, crc)
        if isinstance(word, tuple):
            heard, done = time.monotonic(), word[0]
            if sys.stdout.isatty():
                sys.stdout.write("\r  %d of %d bytes read back" % (done, n))
        elif word in (OK, BAD):
            print("\n" * sys.stdout.isatty() + text_until(s, prompt, 3.0).replace("pmf> ", "").strip())
            if word == OK:
                dt = max(time.monotonic() - t0, 1e-6)
                print("%d bytes in %.1f s, %.0f KB/s" % (n, dt, n / dt / 1000))
            return 0 if word == OK else 1
    if time.monotonic() - begun >= WORK_MOST:
        print("the board is still at work after %d minutes, with %d of %d bytes read back. It goes on by itself; look with "
              "ls later." % (WORK_MOST / 60, done, n))
    else:
        print("nothing was heard of the board for %d seconds, so whether the file is in place is not known. Look with ls."
              % WORK_QUIET)
    return 1


def answer(s, want, crc=None):
    """The board's next four-byte word that is a verdict or `want`, or None after a second without one. With `crc`
    also its word that it is still at work on that transfer, as a tuple with how far it is."""
    until = time.monotonic() + 1.0
    while time.monotonic() < until:
        try:
            r = s.recvfrom(4096)[0]
        except (socket.timeout, ConnectionResetError):
            continue
        if crc is not None and len(r) == 12 and r[:8] == frame(crc, 0)[:8]:
            return (struct.unpack_from("<I", r, 8)[0],)
        if len(r) == 4:
            word = struct.unpack("<I", r)[0]
            if word in (want, OK, BAD):
                return word
    return None


LAST = re.compile(rb"getfile (end|stopped after) (\d+) bytes crc32 ([0-9A-Fa-f]{8})")
HEAD = re.compile(r"getfile of (\d+) bytes, from (\d+), (\d+) bytes base64")


def get(s, ip, path, local):
    out, size, t0 = b"", None, time.monotonic()
    while size is None or len(out) < size:
        for attempt in range(5):
            said = ask(s, ip, 'getfile "%s" %X %X' % (path, len(out), PIECE),
                       lambda b: LAST.search(b) is not None or prompt(b), 40.0)
            head, last = HEAD.search(said), LAST.search(said.encode())
            if head is None:
                if "pmf>" in said:
                    print("the board did not send it:\n" + said.replace("pmf> ", "").strip())
                    return 1
                continue
            body = said[head.end():last.start() if last else len(said)]
            lines = [x for x in body.split() if re.fullmatch(r"[A-Za-z0-9+/]+=*", x)]
            try:
                part = base64.b64decode("".join(lines), validate=True)
            except ValueError:
                part = b""
            if last and last.group(1) == b"end" and len(part) == int(head.group(3)) == int(last.group(2)) \
                    and zlib.crc32(part) & 0xFFFFFFFF == int(last.group(3), 16):
                break
            time.sleep(0.3)
        else:
            print("the piece at %d did not arrive whole in five attempts. Nothing was written here." % len(out))
            return 1
        if size not in (None, int(head.group(1))):
            print("the file changed its length while it was fetched. Nothing was written here.")
            return 1
        size = int(head.group(1))
        out += part
        if sys.stdout.isatty():
            sys.stdout.write("\r  %d of %d bytes" % (len(out), size))
    if sys.stdout.isatty():
        print()
    with open(local, "wb") as f:
        f.write(out)
    dt = max(time.monotonic() - t0, 1e-6)
    print("%s: %d bytes, crc32 %08X, in %.1f s" % (local, len(out), zlib.crc32(out) & 0xFFFFFFFF, dt))
    return 0


def main():
    a = sys.argv[1:]
    if len(a) != 4 or a[1] not in ("put", "get"):
        print(__doc__)
        return 1
    s = bound_udp_socket(a[0])[0]
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
    return put(s, a[0], a[2], a[3]) if a[1] == "put" else get(s, a[0], a[2], a[3])


if __name__ == "__main__":
    sys.exit(main())
