# SPDX-License-Identifier: MIT
"""Walks the memory map that memoryMapProof.pi4 copied out of the running monitor, as the
processor walks it, and holds it against the board: every address translates to itself;
memory below $FC000000 is Normal, the peripherals above it are Device; the PCIe range has
the 64 MB of the USB controller's window and not a block more; nothing else is mapped; and
NO DEVICE BLOCK MAY BE EXECUTED (bit 54): the processor may fetch instructions ahead from
one that can be, and a fetch from where nobody answers freezes the chip.

    python memoryMapProofCheck.py result.bin"""
import struct, sys

data = open(sys.argv[1], 'rb').read()
q = lambda at: struct.unpack_from('<Q', data, at)[0]
assert data[:4] == b'MMAP', 'not a report of memoryMapProof'
count, tcr, mair = struct.unpack_from('<I', data, 32)[0], q(72), q(80)
tables = {q(640 + n * 8): 4096 + n * 4096 for n in range(count)}
wrong, seen = [], {'Normal cached': 0, 'Normal uncached': 0, 'Device': 0}
MB = 1 << 20


def block(address):
    """(descriptor, size) of the block that translates `address`, or None where nothing is mapped"""
    slot = address >> 30
    d = q(128 + slot * 8)
    if d & 3 == 1:
        return d, 1024 * MB
    if d & 3 == 3:
        d = q(tables[slot] + ((address >> 21) & 511) * 8)
        if d & 3 == 1:
            return d, 2 * MB
    return None


def say(text):
    wrong.append(text)


if tcr & 0x3F != 28: say('the map spans 2^%d bytes, not 64 GB' % (64 - (tcr & 0x3F)))
address = 0
while address < 64 << 30:
    got = block(address)
    want = 'Normal' if address < 0xFC000000 else 'Device' if address < 1 << 32 or 0x600000000 <= address < 0x604000000 else None
    if got is None:
        if want: say('$%X is not mapped' % address)
        address += 2 * MB
        continue
    d, size = got
    kind = {0x00: 'Device', 0x44: 'Normal uncached', 0xFF: 'Normal cached'}.get(mair >> ((d >> 2 & 7) * 8) & 0xFF, 'unknown')
    seen[kind] = seen.get(kind, 0) + 2 * MB
    if want is None: say('$%X is mapped (%s), and nobody answers there' % (address, kind))
    elif not kind.startswith(want): say('$%X is %s, not %s' % (address, kind, want))
    if d & ((1 << 48) - 1) & ~(size - 1) != address & ~(size - 1): say('$%X does not translate to itself' % address)
    if not d >> 10 & 1: say('$%X has no access flag' % address)
    if kind == 'Device' and not d >> 54 & 1: say('$%X is a device and may be executed' % address)
    address += 2 * MB
print('  ' + ', '.join('%s %d MB' % (k, v // MB) for k, v in seen.items()), 'in %d level-2 tables' % count)
for text in wrong[:6]: print('  WRONG:', text)
if len(wrong) > 6: print('  ... and %d more' % (len(wrong) - 6))
print('memoryMapProof:', 'FAIL, %d findings' % len(wrong) if wrong else 'PASS, all 32768 blocks of 2 MB')
sys.exit(1 if wrong else 0)
