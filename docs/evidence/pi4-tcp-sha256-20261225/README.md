# TCP and SHA-256 at the speed of the network, on the Raspberry Pi 4, 2026-12-25

The network of this board carried 8 to 10 MB/s of datagrams since the day before, and TCP 1.2 to 2.5. A transfer was then
checked at 1.6 MB/s, slower than it had come.

| 5 GHz radio, 16 MB each way, every byte compared | build 594 | build 595 |
| --- | --- | --- |
| TCP to the board | 1.8 to 2.5 MB/s | 8.7 to 9.2 MB/s |
| TCP from the board | 1.2 MB/s | 7.9 to 8.0 MB/s |
| both at once, to / from | 2.1 / 0.95 MB/s | 5.5 to 6.9 / 3.9 to 4.7 MB/s |
| SHA-256 on the board | 1.6 MB/s | 128 MB/s |

`speed-before.txt` and `speed-after.txt` are `tools/tcp_speed.py` with `tcpSpeed.pi4` on the board. The digest for boards
without the assembly makes 17.7 MB/s on this one.

## What was slow

- The window was 16,384 bytes and could not be scaled, so no more than that was on its way in a round trip, and half of it
  as soon as the peer kept an acknowledgment back. The board offers 262,144 now and keeps 131,072 of its own.
- A segment out of order was kept once, in a buffer of its own; a second one was thrown away. What comes ahead goes to its
  place in the ring now, and the peer hears which pieces are there (RFC 2018).
- A loss waited for the timer, a second at least. Three segments behind a hole say it now (RFC 5681, 6675).
- Every segment was answered by one of its own. Every second is, or the end of what had come at once.
- The digest read its message byte by byte and kept its schedule in memory.

## How it is known to be right

- `loop.txt`: `tcpLoopProof.pi4` runs two sockets of this code against each other through a network it makes up: lost,
  doubled and overtaken frames, small queues, a peer without the extensions, a reader that sleeps. 214 runs, 110 MB, every
  byte compared; then 60 visits one after the other, more than there are sockets.
- `frames.txt`: `tools/a64/a64_tcp_check.py --board`, which compares every frame the board sends with one it computes, field
  by field, and then breaks the code in 33 ways to see that it notices.
- `transfers.txt`: `net recv` of 16 MB from Windows and from Linux, over IPv4 and IPv6, with nothing lost and with 1 % and
  5 % of what Linux sends lost and 3 % out of order. The digests agree. The one connection over IPv6 took seven seconds
  before its first byte; 14 others after it took 6 to 31 ms.
- `sha256.txt`: 881 digests, with the assembly and without: messages of every length up to 129 bytes and others up to 2,000,
  each whole and in pieces of up to 200 bytes, and one of a million bytes, against Python's.

The A64 model of `a64_tcp_check.py` does not run while the board is connected, so the check ran on the board only.

Found while this was measured, and put right after build 595: a connection whose last bytes nobody read held its socket for
four minutes, so sixteen impatient visitors shut the web server. A program that is done with a connection says so now
(`TcpRelease`), and the loop above has such visitors.

Not there: CUBIC, pacing, and the repair of a repair that was lost too before the timer (RFC 8985).
