#!/usr/bin/env python3
"""Keeps the prompt of a board busy over the network and says whether it goes silent.

    python tools/prompt_load.py ADDRESS [SECONDS] [--transfers]

Every empty line is a new prompt, and with a screen a whole new picture. With --transfers it
sends 1 MB, 100,000 bytes and 4 MB in turn to `net recv` instead and compares the SHA-256
the board prints. When the board stops answering, the tool waits for it to start again and
prints what `last stop` says. Exit 0: it answered to the end and
every digest was right; 1: anything else.

What it is for: until build 598 a Raspberry Pi 4 froze while its counter read 477 to 636
seconds (docs/evidence/pi4-build-599-20261225). counterJump.pi4 in RaspberryPi4/Examples/
Diagnostics sets the counter to 470 s, and this keeps the board busy until it is past 636.

One program at a time talks to a board: take the lease first (tools/board_lease.py).
"""
import argparse, hashlib, os, re, socket, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import board_run

PROMPT = r'pmf>\s*$'


class Board:
    def __init__(self, address):
        self.address, self.console = address, None
        self.connect()

    def connect(self):
        if self.console:
            self.console.sock.close()
        self.console = board_run.NetConsole(self.address, board_run.DEFAULT_CONSOLE_PORT)
        self.console.settle(0.2, 2)

    def ask(self, line, until=PROMPT, seconds=6.0):
        if line:
            self.console.send(line)
        text, end = '', time.time() + seconds
        while time.time() < end and not re.search(until, text):
            text += self.console.settle(0.1, 1) or ''
        return text

    def alive(self):
        """a reply can be lost on the Wi-Fi: silent is who does not answer four times"""
        for _ in range(4):
            found = re.search(r'been up for (\d+) seconds', self.ask('uptime', r'been up for \d+ seconds'))
            if found:
                return int(found[1])
            self.connect()
        return None


def prompts(board):
    end = time.time() + 8
    while time.time() < end:
        board.console.send('')
        time.sleep(0.02)
    board.console.settle(0.3, 2)
    return 'prompts'


def transfer(board, number, blob):
    port, size = 5000 + number % 900, (1 << 20, 100000, 4 << 20)[number % 3]
    board.ask('net recv %d 40000000' % port, 'Any key stops it', 5)
    try:
        with socket.create_connection((board.address, port), 8) as s:
            s.sendall(blob[:size])
            s.shutdown(socket.SHUT_WR)
            s.settimeout(8)
            s.recv(1)
    except OSError as e:
        return 'transfer %d: %s' % (number, e)
    found = re.search('[0-9a-f]{64}', board.ask('', 'boot medium', 8))
    good = found and found[0] == hashlib.sha256(blob[:size]).hexdigest()
    return 'transfer %d' % number + ('' if good else ': no digest, or not the right one')


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('address')
    p.add_argument('seconds', nargs='?', type=float, default=60)
    p.add_argument('--transfers', action='store_true')
    a = p.parse_args()
    board, blob, begun, number, wrong, said = Board(a.address), os.urandom(4 << 20), time.time(), 0, 0, 0
    while time.time() - begun < a.seconds:
        number += 1
        what = transfer(board, number, blob) if a.transfers else prompts(board)
        wrong += ':' in what
        if a.transfers and ':' not in what and number % 25:
            continue
        up = board.alive()
        print('%s %s, up for %s s' % (time.strftime('%H:%M:%S'), what, up), flush=True)
        if up is None or up < said:
            print('SILENT' if up is None else 'IT STARTED AGAIN')
            for _ in range(20):
                board.connect()
                text = board.ask('last stop')
                if 'last stop' in text and re.search(PROMPT, text):
                    print(text.replace('\r', ''))
                    break
            return 1
        said = up
    print('it answered to the end' + (', %d transfers, %d not right' % (number, wrong) if a.transfers else ''))
    return 1 if wrong else 0


if __name__ == '__main__':
    sys.exit(main())
