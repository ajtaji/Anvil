"""Exercise the built-in Forge on the real ROM-booted Zentaji monitor."""
import argparse
import hashlib
import json
import queue
import re
import socket
import struct
import subprocess
import sys
import threading
import time
import zlib
from pathlib import Path

import zentaji_exfat_oracle as exfat

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (
    "Procedure.q Main()\r\n"
    "  Protected base.q = 7 ; case-insensitive lookup\r\n"
    "  Base = (base + 1) * 6\r\n"
    "  ProcedureReturn base - 6\r\n"
    "EndProcedure"
).encode("ascii")


CONTROL_SOURCE = b"""Procedure.q Main()
Protected count.q = 0
Protected total.q = 0
While count < 130
 count = count + 1
 Repeat
  total = total + 1
  Continue
  total = -1
 Until 1
 If count = 2
  Continue
 ElseIf count >= 130
  Break
 Else
  total = total + 1
 EndIf
Wend
If Inkey() = 0
 ProcedureReturn total
EndIf
ProcedureReturn -3
EndProcedure
"""
STOP_SOURCE = b"""Procedure.q Main()
Repeat
 While 1
  Continue
 Wend
ForEver
ProcedureReturn -2
EndProcedure
"""
BAD_SOURCE = b"""Procedure.q Main()
If 1
 Wend
EndIf
ProcedureReturn 0
EndProcedure
"""


DELAY_SOURCE = b"""Procedure.q Main()
Protected n.q = 0
Delay(0)
Repeat
 Delay((1+2)*2+1)
 n = n + 1
Until n = 3
ProcedureReturn n + 39
EndProcedure
"""
WAIT_SOURCE = b"""Procedure.q Main()
Delay(30000)
ProcedureReturn 42
EndProcedure
"""
BAD_DELAY_SOURCE = b"""Procedure.q Main()
Delay(-1)
ProcedureReturn 42
EndProcedure
"""


PROCEDURES_SOURCE = b"""Procedure.q Bump(value.q)
 Protected local.q = value + 1
 ProcedureReturn Add(local,2)
EndProcedure
Procedure.q Main()
 Protected local.q = 39
 ProcedureReturn Bump(local) + Add(-1,0) + 1
EndProcedure
Procedure.q Add(first.q,second.q)
 If second = 0
  ProcedureReturn first
 EndIf
 ProcedureReturn first + second
EndProcedure
"""
NESTED_WAIT_SOURCE = b"""Procedure.q Main()
 ProcedureReturn Pause(30000)+50
EndProcedure
Procedure.q Pause(milliseconds.q)
 Delay(milliseconds)
 ProcedureReturn 42
EndProcedure
"""


ARRAY_SOURCE = b"""Global Dim values.q[4]
Global Dim calls.q[3]
Procedure.q SelectIndex()
 calls[0] = calls[0]*10+1
 ProcedureReturn values[0]
EndProcedure
Procedure.q Value(value.q)
 calls[0] = calls[0]*10+2
 values[0] = 1
 ProcedureReturn value
EndProcedure
Procedure.q Main()
 If values[3] <> 0
  ProcedureReturn -10
 EndIf
 If calls[0] <> 0
  ProcedureReturn -11
 EndIf
 values[0] = 3
 values[SelectIndex()] = Value(40)
 ProcedureReturn values[values[0]+2] + calls[0] - 10
EndProcedure
"""

LARGE_ARRAY_SOURCE = b"""Global Dim values.q[4096]
Procedure.q Main()
 values[0] = 40
 values[4095] = 2
 ProcedureReturn values[0] + values[4095]
EndProcedure
"""

TYPED_BUFFER_SOURCE = b"""Global Dim text.a[3]
Global Dim signedByte.b[1]
Global Dim word.u[1]
Procedure.q Main()
 text[0] = 70
 text[1] = 111
 text[2] = 114
 signedByte[0] = 200
 word[0] = -1
 If word[0] <> 65535
  ProcedureReturn -20
 EndIf
 ProcedureReturn text[2]-text[0]+signedByte[0]+54
EndProcedure
"""

LARGE_BUFFER_SOURCE = b"""Global Dim bytes.a[32768]
Procedure.q Main()
 bytes[32767] = 42
 ProcedureReturn bytes[0]+bytes[32767]
EndProcedure
"""

BAD_STORE_SOURCE = b"""Global Dim values.q[2]
Procedure.q Main()
 ProcedureReturn Bad()+100
EndProcedure
Procedure.q Bad()
 values[2] = 42
 ProcedureReturn 0
EndProcedure
"""


def check_container(container, encode):
    magic, version, header, load, entry, size, bss, bss_size, flags, reserved = (
        struct.unpack_from("<8sIIQQQQQII", container)
    )
    code = container[header:]
    assert (magic, version, header, size) == (b"PMFBOOT\0", 2, 128, len(code))
    assert (load % 8, entry, bss, bss_size, flags, reserved) == (0, load, load + size, 0, 1, 0)
    assert hashlib.sha256(code).digest() == container[64:96]
    arch, target, stack, extension = struct.unpack_from("<IIQ16s", container, 96)
    assert (arch, target, stack, extension) == (2, 1, ((load + size + 15) & -16) + 16384, bytes(16))
    # A separately assembled sequence verifies each emitted instruction.
    words = [
        encode("LIQ", rd=48), 7,
        encode("ADD", rd=16, ra=48, rb=0),
        encode("ADD", rd=48, ra=16, rb=0),
        encode("LIQ", rd=49), 1,
        encode("ADD", rd=48, ra=48, rb=49),
        encode("LIQ", rd=49), 6,
        encode("MUL", rd=48, ra=48, rb=49),
        encode("ADD", rd=16, ra=48, rb=0),
        encode("ADD", rd=48, ra=16, rb=0),
        encode("LIQ", rd=49), 6,
        encode("SUB", rd=48, ra=48, rb=49),
        encode("ADD", rd=1, ra=48, rb=0),
        encode("JR", ra=254),
    ]
    assert code == struct.pack(f"<{len(words)}Q", *words)


FILE_SOURCE = b"""Global Dim data.a[8]
Global Dim path.a[9]
Procedure.q Main()
 Protected n.q = FileSize("SOURCE.ZEN")
 If n <> SOURCE_BYTES
  ProcedureReturn -21
 EndIf
 If FileSize("MISSING.ZEN") <> -9
  ProcedureReturn -22
 EndIf
 If FileRead("SOURCE.ZEN", data, 1, 2) <> 2
  ProcedureReturn -23
 EndIf
 If data[0] <> 114
  ProcedureReturn -24
 EndIf
 If data[1] <> 111
  ProcedureReturn -25
 EndIf
 If FileRead("SOURCE.ZEN", data, n - 1, 8) <> 1
  ProcedureReturn -26
 EndIf
 If data[0] <> 101
  ProcedureReturn -27
 EndIf
 If FileRead("SOURCE.ZEN", data, n, 8) <> 0
  ProcedureReturn -28
 EndIf
 If FileRead("SOURCE.ZEN", data, -1, 1) <> -8
  ProcedureReturn -29
 EndIf
 If FileRead("SOURCE.ZEN", data, 0, 9) <> -8
  ProcedureReturn -30
 EndIf
 If FileSize(path) <> -8
  ProcedureReturn -31
 EndIf
 path[0] = 79
 path[1] = 85
 path[2] = 84
 path[3] = 66
 path[4] = 46
 path[5] = 66
 path[6] = 73
 path[7] = 78
 data[0] = 0
 data[1] = 255
 data[2] = 42
 If FileWrite(path, data, 3) <> 3
  ProcedureReturn -32
 EndIf
 If FileSize(path) <> 3
  ProcedureReturn -33
 EndIf
 If FileRead(path, path, 0, 3) <> 3
  ProcedureReturn -34
 EndIf
 If path[1] <> 255
  ProcedureReturn -35
 EndIf
 ProcedureReturn path[0] + path[2]
EndProcedure
""".replace(b"SOURCE_BYTES", str(len(SOURCE)).encode("ascii"))


PACKED_SOURCE = b"""Global Dim buffer.a[10]
Procedure.q Main()
 Protected value.q = $FEDCBA9876543210
 Protected i.q = 0
 While i < 8
  buffer[i] = (value >> (i * 8)) & %11111111
  i = i + 1
 Wend
 buffer[8] = (-17 % 3) & $FF
 buffer[9] = 2 * 3 ! 1
 If FileWrite("PACK.BIN", buffer, 10) <> 10
  ProcedureReturn -1
 EndIf
 ProcedureReturn (1 << 3 + 2) + (54 / 5)
EndProcedure
"""


INCLUDE_SOURCES = {
    "PROJECT/ROOT.ZEN": b""" XIncludeFile "lib/MATH.PBI" ; load the helper
Procedure.q Main()
 ProcedureReturn Answer()
EndProcedure
XIncludeFile "./common.pbi"
""",
    "PROJECT/lib/MATH.PBI": b"""XIncludeFile "../COMMON.PBI"
Procedure.q Answer()
 ProcedureReturn Base() + 2
EndProcedure
""",
    "PROJECT/COMMON.PBI": b"""Procedure.q Base()
 ProcedureReturn 40
EndProcedure
""",
    "PROJECT/CYCLE.ZEN": b'XIncludeFile "./cycle.zen"\n',
    "PROJECT/MISSING.ZEN": b'XIncludeFile "NOT THERE.PBI"\n',
    "PROJECT/SYNTAX.ZEN": b'XIncludeFile "BAD.PBI"\n',
    "PROJECT/LIMIT.ZEN": (b'XIncludeFile "/FULL1.ZEN"\nXIncludeFile "/FULL2.ZEN"\n'
                          + (b";" + b" " * 79 + b"\n") * 7),
    "PROJECT/BAD.PBI": b"""Procedure.q Main()
 ProcedureReturn Missing()
EndProcedure
""",
}

LARGE_SOURCE_WRITER = b"""Global Dim data.a[131072]
Global Dim tail.a[256]
Procedure.q Main()
 Protected i.q = 1
 Protected n.q = FileRead("SOURCE.ZEN", tail, 0, 256)
 If n <> FileSize("SOURCE.ZEN")
  ProcedureReturn -1
 EndIf
 data[0] = 59
 While i < 8750
  data[i] = 32
  i = i + 1
 Wend
 data[8750] = 10
 i = 0
 While i < n
  data[8751 + i] = tail[i]
  i = i + 1
 Wend
 If FileWrite("BIG.ZEN", data, 8751 + n) <> 8751 + n
  ProcedureReturn -2
 EndIf
 data[0] = 255
 If FileWrite("NONASCII.ZEN", data, 1) <> 1
  ProcedureReturn -3
 EndIf
 data[0] = 59
 i = 1
 While i < 131072
  data[i] = 32
  i = i + 1
 Wend
 If FileWrite("FULL1.ZEN", data, 131072) <> 131072
  ProcedureReturn -4
 EndIf
 If FileWrite("FULL2.ZEN", data, 131072) <> 131072
  ProcedureReturn -5
 EndIf
 ProcedureReturn 42
EndProcedure
"""


PMF_GENERATOR = b"""Global Dim text.a[32]
Global Dim code.a[16]
Procedure.q LoadWord(offset.q, count.q)
 Protected at.q = 0
 Protected value.q = 0
 While at < count
  value = value | (text[offset + at] << (at * 8))
  at = at + 1
 Wend
 ProcedureReturn value
EndProcedure
Procedure.q StoreWord(offset.q, value.q)
 Protected at.q = 0
 While at < 8
  code[offset + at] = (value >> (at * 8)) & $FF
  at = at + 1
 Wend
 ProcedureReturn 0
EndProcedure
Procedure.q Main()
 Protected bytes.q = FileRead("INPUT.ASM", text, 0, 32)
 Protected at.q = 7
 Protected digit.q = 0
 Protected value.q = 0
 Protected ignored.q = 0
 If bytes < 17
  ProcedureReturn -20
 EndIf
 Select LoadWord(0, 7)
  Case $202C317220494C
  Default
   ProcedureReturn -21
 EndSelect
 While at < bytes
  digit = text[at] - 48
  If digit < 0
   Break
  EndIf
  If digit > 9
   Break
  EndIf
  value = value * 10 + digit
  If value > 2147483647
   ProcedureReturn -22
  EndIf
  at = at + 1
 Wend
 If at = 7
  ProcedureReturn -23
 EndIf
 If bytes - at <> 9
  ProcedureReturn -24
 EndIf
 If LoadWord(at, 8) <> $3435327220524A0A
  ProcedureReturn -25
 EndIf
 If text[at + 8] <> 10
  ProcedureReturn -25
 EndIf
 ignored = StoreWord(0, $128 | (value << 32))
 ignored = StoreWord(8, $FE9C)
 If PmfWrite("TARGET.PMF", code, 16) <> 16
  ProcedureReturn -26
 EndIf
 If PmfWrite("TARGET.PMF", code, 15) <> -8
  ProcedureReturn -27
 EndIf
 If PmfWrite("TARGET.PMF", code, 24) <> -8
  ProcedureReturn -28
 EndIf
 If PmfWrite("TARGET.PMF", code, 0) <> -8
  ProcedureReturn -29
 EndIf
 If PmfWrite("BAD.BIN", code, 16) <> -8
  ProcedureReturn -30
 EndIf
 ProcedureReturn value
EndProcedure
"""


SELECT_SOURCE = b"""Global Dim hits.q[2]
Procedure.q Main()
 Protected n.q = 0
 Protected total.q = 0
 Select Probe()
  Case 0, FileSize("SOURCE.ZEN") - 3 To FileSize("SOURCE.ZEN") + 3, Never()
   total = 40
  Default
   ProcedureReturn -41
 EndSelect
 Select hits[0]
  Case 1
   Select hits[1]
    Case 0
     total = total + 2
    Default
     ProcedureReturn -42
   EndSelect
  Default
   ProcedureReturn -43
 EndSelect
 Repeat
  n = n + 1
  Select n
   Case 1
    Continue
   Case 2
    Break
   Default
    ProcedureReturn -44
  EndSelect
 Until n > 10
 If n <> 2
  ProcedureReturn -45
 EndIf
 ProcedureReturn total
EndProcedure
Procedure.q Probe()
 hits[0] = hits[0] + 1
 ProcedureReturn FileSize("SOURCE.ZEN") + 1
EndProcedure
Procedure.q Never()
 hits[1] = 1
 ProcedureReturn 0
EndProcedure
"""

BAD_SELECT_SOURCE = b"""Procedure.q Main()
Select 1
Case 1
Default
Case 2
EndSelect
ProcedureReturn 42
EndProcedure
"""


COUNTED_SOURCE = b"""Global Dim hits.q[2]
Procedure.q Main()
 Protected i.q = 0
 Protected total.q = 0
 Protected limit.q = 4
 Protected flag.q = 0
 For i = 1 To limit
  If i = 2 And (FileSize("SOURCE.ZEN") > 0 Or Skipped())
   limit = 3
   Continue
  EndIf
  total = total + i
 Next
 If i <> 4 Or total <> 4
  ProcedureReturn -21
 EndIf
 For i = 6 To 2 Step -(1+1)
  Select i
   Case 4
    Continue
   Case 2
    Break
  EndSelect
  total = total + i
 Next
 If i <> 2 Or total <> 10
  ProcedureReturn -22
 EndIf
 flag = Bool(FileSize("SOURCE.ZEN") And (0 XOr Touch()))
 If Not flag Or hits[0] <> 1 Or hits[1] <> 0
  ProcedureReturn -23
 EndIf
 ProcedureReturn total + 32
EndProcedure
Procedure.q Skipped()
 hits[1] = hits[1] + 1
 ProcedureReturn 0
EndProcedure
Procedure.q Touch()
 hits[0] = hits[0] + 1
 ProcedureReturn -7
EndProcedure
"""

COUNTED_STOP = b"""Procedure.q Main()
 Protected i.q = 0
 For i = 0 To 0 Step 0
 Next
 ProcedureReturn 42
EndProcedure
"""


ENCODER_SOURCE = b"""XIncludeFile "OPCODES.PBI"
#WordBytes = -~7
#Capacity = #WordBytes << 2
#First = (3 + 10) * 2
#FIRST = $1A
#Wrapped = $7FFFFFFFFFFFFFFF + 1
#WRAPPED = $8000000000000000
Global Dim output.a[#Capacity]
Global Dim used.q[1]
Procedure.q ZfEmit(word.q)
 Protected byte.q = 0
 If used[0] + #WordBytes > #Capacity
  ProcedureReturn 0
 EndIf
 For byte = 0 To #WordBytes - 1
  output[used[0] + byte] = (word >> (byte * 8)) & $FF
 Next
 used[0] = used[0] + #WordBytes
 ProcedureReturn 1
EndProcedure
XIncludeFile "ALU.PBI"
#Second = (49 + Bool(%10 And Not 0)) - 34
Procedure.q Main()
 If FileSize("1:/SOURCE.ZEN") <= 0 : ProcedureReturn -9 : EndIf ; : ignored
 If Not ZfEmit(#ZF_LI | (2 << 8) | (#First << 32))
  ProcedureReturn -1
 EndIf
 If Not ZfEmit(#ZF_LI | (3 << 8) | (#second << 32))
  ProcedureReturn -2
 EndIf
 If Not ZfAlu(#ZF_ADD, 1, 2, 3)
  ProcedureReturn -3
 EndIf
 If Not ZfEmit(#ZF_JR | (254 << 8))
  ProcedureReturn -4
 EndIf
 ProcedureReturn PmfWrite("ARITH.PMF", output, used[0])
EndProcedure
"""


LEXER_SOURCE = b"""XIncludeFile "LEXICAL.PBI"
Global Dim pad.a[3]
Global admitted.i=-5, folded.i=4, scanned.i, runs.q
Global marker.q=$F102030405060708
Global Dim tail.a[3]
Procedure.i ScanNames(first.i, last.i)
 Protected c.i, previous.q, one.i=1
 For scanned = first To last
  c = scanned
  If ZfNameByte(c)
   admitted = admitted + one
   If ZfLower(c) <> c
    folded = folded + 1
   EndIf
  EndIf
  previous = c
 Next
 ProcedureReturn previous
EndProcedure
Procedure.i Shadow(admitted.i)
 admitted = admitted + 1
 ProcedureReturn admitted
EndProcedure
Procedure.i Main()
 If runs <> 0 Or marker <> $F102030405060708
  ProcedureReturn -1
 EndIf
 runs = runs + 1
 If ScanNames(0, 127) <> 127
  ProcedureReturn -2
 EndIf
 If admitted <> 58 Or folded <> 30 Or scanned <> 128
  ProcedureReturn -3
 EndIf
 pad[2] = ZfLower(95)
 tail[2] = Shadow(13)
 ProcedureReturn admitted - folded + tail[2] + pad[2] - 95
EndProcedure
"""


TRUTH_SOURCE = b"""XIncludeFile "OPCODES.PBI"
#ZF_TEMP_FIRST=48
Global Dim zfTruthValues.a[4]
Global Dim zfConstValues.q[4]
Global zfConstantMode.i=1, emitted.q
Procedure.i ZfEmit(word.q)
 emitted=word
 ProcedureReturn 1
EndProcedure
XIncludeFile "TRUTH.PBI"
Procedure.i Main()
 zfConstValues[0]=-7
 If ZfTruth(49,48)<>1 Or zfConstValues[1]<>1 Or zfTruthValues[1]<>1
  ProcedureReturn -1
 EndIf
 If ZfTruth(50,48,1)<>1 Or zfConstValues[2]<>0 Or zfTruthValues[2]<>1
  ProcedureReturn -2
 EndIf
 zfConstantMode=0
 If ZfTruth(49,48)<>1 Or emitted<>$0000000100303123
  ProcedureReturn -3
 EndIf
 If ZfTruth(51,48,1)<>1 Or emitted<>$0000000000303323
  ProcedureReturn -4
 EndIf
 If Wide(1,2,3,4,5,6,7)<>1240
  ProcedureReturn -5
 EndIf
 If Wide(1,2,3,4,5,6,7,8,9,10,11,12,13,14,15)<>1240
  ProcedureReturn -6
 EndIf
 ProcedureReturn 42
EndProcedure
#FirstDefault = 2*4
Procedure.i Wide(a.i,b.i,c.i,d.i,e.i,f.i,g.i,h.i=#FirstDefault,i.i=9,j.i=10,k.i=11,l.i=12,m.i=13,n.i=14,o.i=15)
 ProcedureReturn a+b*2+c*3+d*4+e*5+f*6+g*7+h*8+i*9+j*10+k*11+l*12+m*13+n*14+o*15
EndProcedure
"""


WIDE_WRITER = b"""XIncludeFile "OPCODES.PBI"
#WideBytes=98304
Global Dim output.a[#WideBytes]
Procedure.q StoreWord(offset.q, value.q)
 Protected at.q=0
 For at=0 To 7
  output[offset+at]=(value>>(at*8))&$FF
 Next
 ProcedureReturn 1
EndProcedure
Procedure.q Main()
 If Not StoreWord(0, #ZF_LI | (1<<8) | (42<<32))
  ProcedureReturn -1
 EndIf
 If Not StoreWord(8, #ZF_JR | (254<<8))
  ProcedureReturn -2
 EndIf
 output[#WideBytes-1]=$A5
 ProcedureReturn PmfWrite("WIDE.PMF", output, #WideBytes)
EndProcedure
"""


def capacity_sources():
    units = {}
    for group in range(4):
        rows = []
        for part in range(group * 24 + 1, (group + 1) * 24 + 1):
            rows.extend((f"Procedure.i Part{part}()", " Protected total.i=0"))
            rows.extend(f" total = total + {part * item}" for item in range(1, 65))
            rows.extend((" ProcedureReturn total", "EndProcedure"))
        units[f"PART{group}.PBI"] = ("\n".join(rows) + "\n").encode("ascii")
    root = [f'XIncludeFile "{name}"' for name in units]
    root.extend(("Procedure.i Main()", " Protected total.i=0"))
    root.extend(f" total=total+Part{part}()" for part in range(1, 97))
    root.extend((" ProcedureReturn total", "EndProcedure"))
    units["CAPACITY.ZEN"] = ("\n".join(root) + "\n").encode("ascii")
    return units, sum(range(1, 97)) * sum(range(1, 65))


RECORD_SOURCE = br"""XIncludeFile "LEXICAL.PBI"
#ZF_VARIABLES=8
Global Dim letters.a[4]
Procedure.i ZfSameName(first.i, second.i, bytes.i)
 Protected n.i=0
 For n=0 To bytes-1
  If ZfLower(letters[first+n])<>ZfLower(letters[second+n])
   ProcedureReturn 0
  EndIf
 Next
 ProcedureReturn 1
EndProcedure
XIncludeFile "VARIABLES.PBI"
#ExpectedRow=SizeOf(ZfVariable)
Procedure.i Main()
 If #ExpectedRow<>16 Or zfVariableCount<>0 Or zfVariables[4]\length<>0
  ProcedureReturn -1
 EndIf
 letters[0]=65 : letters[1]=66 : letters[2]=97 : letters[3]=98
 zfVariables[4]\start=0
 zfVariables[4]\length=2
 zfVariableCount=5
 If ZfFind(2,2)<>20 Or ZfFind(1,1)<>0
  ProcedureReturn -2
 EndIf
 ProcedureReturn ZfFind(2,2)+22
EndProcedure
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zen-tools", type=Path, required=True)
    parser.add_argument("--keep", type=Path, required=True)
    parser.add_argument("--network-cancel", action="store_true")
    args = parser.parse_args()
    tools = args.zen_tools.resolve()
    out = args.keep.resolve()
    out.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(tools))
    from zen_native_fixture import Fixture
    from zen_console import Console
    from opcodes import encode

    image = ROOT / "build/zentaji/anvil.zex"
    raw = image.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    metadata = json.loads(Path(str(image) + ".boot.json").read_text())
    assert digest == metadata["image_sha256"]

    # Keep all proof files in the root cluster read by the independent oracle.
    disk = exfat.build(4096, cluster_shift=5)
    exfat.seed_file(disk, SOURCE, "SOURCE.ZEN")
    fixture = Fixture(
        ram_size=128 << 20,
        cores=2,
        hostfiles=[["anvil.zex", bytearray(raw), False]],
        disks={0: (disk, False)},
        display_modes=[(1024, 768, 60000)],
    )
    port = None
    if args.network_cancel:
        fixture.net_attached = True
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        fixture.directives.append(f"forward udp {port} 5555 127.0.0.1")
    fixture.power_on(0, 0)
    machine = fixture.write(out)
    machine.write_text(machine.read_text().replace("disk-memory 0 ", "disk 0 "), encoding="utf-8")

    executable = tools / ("zenwin.exe" if sys.platform == "win32" else "zenwin")
    process = subprocess.Popen(
        [str(executable), str(machine), "--headless", "--live", "--mute", "--max", "-1",
         "--live-seconds", "240", "--serial-listen", "0", "--screenshot", str(out / "frame.png")],
        cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace",
    )
    listener = queue.Queue()
    lines, transcript = [], []
    delay_millis = None
    client = None

    def collect():
        for line in process.stdout:
            lines.append(line)
            if line.startswith("SERIAL_LISTEN "):
                listener.put(line)
        listener.put("")

    def command(text, expected, prompt=b"pmf> "):
        if prompt == b"pmf> ":
            reply = client.command(text).decode("ascii")
        else:
            client.socket.sendall(text.encode("ascii") + b"\r")
            deadline = time.monotonic() + client.timeout
            data = bytearray()
            while not data.endswith(b"\n" + prompt):
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError(f"Forge prompt did not return for {text!r}")
                client.socket.settimeout(remaining)
                part = client.socket.recv(65536)
                if not part:
                    raise ConnectionError(f"UART closed while waiting for {text!r}")
                data.extend(part)
            reply = data.decode("ascii")
        transcript.append(reply)
        if expected:
            assert expected in reply.splitlines(), reply
        return reply

    def set_editor(source):
        command("forge new", None)
        for line in source.decode("ascii").splitlines():
            command(f"forge add {line}", None)

    def start_binary_command(text, ready):
        client.socket.sendall(text.encode("ascii") + b"\r")
        deadline = time.monotonic() + client.timeout
        data = bytearray()
        while ready not in data:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError(f"UART command did not reach {ready!r}")
            client.socket.settimeout(remaining)
            part = client.socket.recv(65536)
            if not part:
                raise ConnectionError(f"UART closed while waiting for {text!r}")
            data.extend(part)
            assert not data.endswith(b"\npmf> "), data
        return bytes(data)

    def stage_binary_file(name, source, scratch):
        header = f"receive {scratch:X} {len(source):X} {zlib.crc32(source):08X}"
        reply = start_binary_command(header, b"rdy\r\n")
        client.socket.sendall(source)
        reply = (reply + client.prompt()).decode("ascii")
        transcript.append(reply)
        assert "ok" in reply.splitlines(), reply
        reply = command(f"save {name} {scratch:X} {len(source):X}", None)
        assert "!!" not in reply, reply

    def stage_forge_source(name, scratch):
        source = (ROOT / "Zentaji/Forge" / name).read_bytes()
        stage_binary_file(name.upper(), source, scratch)

    def interrupt(text, ready, expected):
        client.history = start_binary_command(text, ready)
        client.socket.sendall(b"\x03")
        reply = client.prompt().decode("ascii")
        assert expected in reply.splitlines(), reply
        transcript.append(reply)

    thread = threading.Thread(target=collect, daemon=True)
    thread.start()
    try:
        uart_port = int(re.fullmatch(r"SERIAL_LISTEN 127\.0\.0\.1 (\d+) UART0\n",
                                listener.get(timeout=30))[1])
        client = Console(uart_port, 40)
        startup = client.prompt().decode("ascii")
        assert "Zentaji boot ROM v1" in startup
        transcript.append(startup)
        command("forge print 2+2*3", "Forge result 8")
        command("forge print -(2+3)*--4", "Forge result -20")
        command("forge print $7FFFFFFFFFFFFFFF+1", "Forge result -9223372036854775808")
        command("forge print -9223372036854775808", "Forge result -9223372036854775808")
        command("forge print $FEDCBA9876543210", "Forge result -81985529216486896")
        command("forge print Inkey() + 8 * iNkEy ( )", "Forge result 0")
        for expression in ("(1+2", "2(3)", "missing", "9223372036854775808", "Inkey(1)", "Inkey("):
            reply = command("forge print " + expression, None)
            assert "!! Forge line 1," in reply and "Forge result" not in reply, reply

        command("forge", "Zentaji PureMetal Forge. Type help for commands.", b"forge> ")
        for line in ("Procedure.q Main()", "  Protected test.q = 7", "  test = test * 6",
                     "  ProcedureReturn test", "EndProcedure"):
            command(line, None, b"forge> ")
        command("run", "Forge result 42", b"forge> ")
        command("save SAVED.ZEN", "Forge source saved", b"forge> ")
        command("new", None, b"forge> ")
        command("exit", None)
        command("forge load SOURCE.ZEN", f"Forge loaded {len(SOURCE)} bytes")
        command("forge add ; appended after a source with no final newline", None)
        listing = command("forge list", None).splitlines()
        assert "  ProcedureReturn base - 6" in listing
        assert listing[-3:-1] == ["EndProcedure", "; appended after a source with no final newline"], listing
        command("forge run", "Forge result 42")
        reply = command("forge load MISSING.ZEN", None)
        assert "!! Forge storage:" in reply, reply
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile OUT.PMF", None)
        command("forge new", None)
        assert "!! Forge line 1," in command("forge compile OUT.PMF", None)
        assert "LASTRUN 00000000 00 00 00" in command("last run", None)
        command("boot OUT.PMF", "The payload returned, r1 = $000000000000002A")

        command("forge add Procedure.q Main()", None)
        command("forge add Protected Inkey.q = 42", None)
        command("forge add ProcedureReturn Inkey + Inkey() + Inkey()", None)
        command("forge add EndProcedure", None)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile KEYS.PMF", None)
        command("boot KEYS.PMF", "The payload returned, r1 = $000000000000002A")
        command("echo INPUT RESTORED", "INPUT RESTORED")

        command("forge print (2+3*4 = 14) * ($8000000000000000 < 0)", "Forge result 1")
        set_editor(CONTROL_SOURCE)
        command("forge run", "Forge result 258")
        assert "Forge wrote " in command("forge compile CONTROL.PMF", None)
        command("boot CONTROL.PMF", "The payload returned, r1 = $0000000000000102")
        set_editor(BAD_SOURCE)
        assert "loop terminator does not match" in command("forge run", None)
        set_editor(STOP_SOURCE)
        assert "Forge wrote " in command("forge compile STOP.PMF", None)
        interrupt("forge run", b"forge run\r\n", "Forge run cancelled.")
        interrupt("boot STOP.PMF", b"come back when it is finished.", "The payload returned, r1 = $FFFFFFFFFFFFFFFF")
        command("echo LOOP INPUT RESTORED", "LOOP INPUT RESTORED")

        if args.network_cancel:
            from anvil_wifi_update import recv_text
            assert "already has a tracked DHCP lease" in command("dhcp", None)
            target = ("127.0.0.1", port)
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as owner, \
                 socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as other:
                owner.sendto(b"forge run\r", target)
                assert "forge run" in recv_text(owner, "forge run\r\n", 15)
                other.sendto(b"\x03", target)
                assert recv_text(other, "BUSY\r\n", 15) == "BUSY\r\n"
                owner.sendto(b"\x03", target)
                reply = recv_text(owner, "pmf> ", 15)
                assert "Forge run cancelled." in reply.splitlines() and reply.endswith("pmf> "), reply
                transcript.append("UDP owner cancelled its Forge run. Other peer received BUSY.\n" + reply)
            assert b"Forge run cancelled." in client.prompt()
            command("echo NETWORK INPUT RESTORED", "NETWORK INPUT RESTORED")

        set_editor(DELAY_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile DELAY.PMF", None)
        command("boot DELAY.PMF", "The payload returned, r1 = $000000000000002A")
        last = next(line.split() for line in command("last run", None).splitlines() if line.startswith("LASTRUN "))
        delay_millis = int(last[7], 16)
        assert 21 <= delay_millis < 1000, last
        set_editor(BAD_DELAY_SOURCE)
        command("forge run", "!! Forge Delay expects 0 to 86400000 milliseconds.")
        set_editor(WAIT_SOURCE)
        assert "Forge wrote " in command("forge compile WAIT.PMF", None)
        interrupt("forge run", b"forge run\r\n", "Forge run cancelled.")
        interrupt("boot WAIT.PMF", b"come back when it is finished.", "The payload returned, r1 = $FFFFFFFFFFFFFFFF")
        command("echo DELAY INPUT RESTORED", "DELAY INPUT RESTORED")

        set_editor(PROCEDURES_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile PROC.PMF", None)
        command("boot PROC.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(NESTED_WAIT_SOURCE)
        assert "Forge wrote " in command("forge compile NESTED.PMF", None)
        interrupt("forge run", b"forge run\r\n", "Forge run cancelled.")
        interrupt("boot NESTED.PMF", b"come back when it is finished.", "The payload returned, r1 = $FFFFFFFFFFFFFFFF")
        command("echo PROCEDURE INPUT RESTORED", "PROCEDURE INPUT RESTORED")

        set_editor(ARRAY_SOURCE)
        command("forge run", "Forge result 42")
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile ARRAY.PMF", None)
        for _ in range(2):
            command("boot ARRAY.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(LARGE_ARRAY_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile LARGE.PMF", None)
        command("boot LARGE.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(BAD_STORE_SOURCE)
        command("forge run", "Forge result -7")
        assert "Forge wrote " in command("forge compile BOUNDS.PMF", None)
        command("boot BOUNDS.PMF", "The payload returned, r1 = $FFFFFFFFFFFFFFF9")
        command("echo ARRAY INPUT RESTORED", "ARRAY INPUT RESTORED")

        set_editor(TYPED_BUFFER_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile TYPED.PMF", None)
        command("boot TYPED.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(LARGE_BUFFER_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile BUFFER.PMF", None)
        command("boot BUFFER.PMF", "The payload returned, r1 = $000000000000002A")
        command("echo BUFFER INPUT RESTORED", "BUFFER INPUT RESTORED")

        set_editor(FILE_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile FILES.PMF", None)
        command("boot FILES.PMF", "The payload returned, r1 = $000000000000002A")
        command("echo FILE INPUT RESTORED", "FILE INPUT RESTORED")

        command("forge print 2 << 1 & %11", "Forge result 4")
        command("forge print -8 >> 64", "Forge result -1")
        command("forge print ~%1010 & $FF", "Forge result 245")
        for expression, problem in (
            ("%102", "invalid integer literal"),
            ("%1" + "0" * 64, "binary literal exceeds 64 bits"),
            ("3 < < 2", "expected an integer, variable, or parenthesis"),
        ):
            assert problem in command(f"forge print {expression}", None)
        set_editor(PACKED_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile PACKED.PMF", None)
        command("boot PACKED.PMF", "The payload returned, r1 = $000000000000002A")

        for path in ("PROJECT", "PROJECT/lib"):
            command(f"mkdir {path}", None)
        for path, source in INCLUDE_SOURCES.items():
            set_editor(source)
            command(f"forge save {path}", "Forge source saved")
        set_editor(LARGE_SOURCE_WRITER)
        command("forge run", "Forge result 42")
        assert "Forge loaded " in command("forge load data:/PROJECT/ROOT.ZEN", None)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile EDITOR.PMF", None)
        assert "Forge wrote " in command("forge build PROJECT/ROOT.ZEN INCLUDE.PMF", None)
        command("boot EDITOR.PMF", "The payload returned, r1 = $000000000000002A")
        command("boot INCLUDE.PMF", "The payload returned, r1 = $000000000000002A")
        reply = command("forge build PROJECT/MISSING.ZEN INCLUDE.PMF", None)
        assert "in 1:/PROJECT/MISSING.ZEN: could not read XIncludeFile 1:/PROJECT/NOT THERE.PBI" in reply
        reply = command("forge build PROJECT/CYCLE.ZEN INCLUDE.PMF", None)
        assert "in 1:/PROJECT/CYCLE.ZEN: cyclic XIncludeFile" in reply
        reply = command("forge build PROJECT/SYNTAX.ZEN INCLUDE.PMF", None)
        assert re.search(r"!! Forge line 2, column \d+ in 1:/PROJECT/BAD\.PBI: unknown procedure", reply)
        assert "must use ASCII" in command("forge build NONASCII.ZEN INCLUDE.PMF", None)
        reply = command("forge build PROJECT/LIMIT.ZEN INCLUDE.PMF", None)
        assert "exceeds the remaining source capacity" in reply
        assert "in 1:/PROJECT/LIMIT.ZEN: could not read XIncludeFile 1:/FULL2.ZEN" in reply
        assert "exceeds the remaining source capacity" in command("forge load BIG.ZEN", None)
        command("forge run", "Forge result 42")
        command("boot INCLUDE.PMF", "The payload returned, r1 = $000000000000002A")
        assert "Forge wrote " in command("forge build BIG.ZEN BIG.PMF", None)
        command("boot BIG.PMF", "The payload returned, r1 = $000000000000002A")
        for path in INCLUDE_SOURCES:
            assert "!!" not in command(f"rm {path}", None)
        for path in ("PROJECT/lib", "PROJECT"):
            assert "!!" not in command(f"rmdir {path}", None)

        set_editor(b"LI r1, 73\nJR r254\n")
        command("forge save INPUT.ASM", "Forge source saved")
        set_editor(PMF_GENERATOR)
        command("forge run", "Forge result 73")
        command("boot TARGET.PMF", "The payload returned, r1 = $0000000000000049")
        assert "!!" not in command("rename TARGET.PMF EDIT73.PMF", None)
        assert "Forge wrote " in command("forge compile GENERATE.PMF", None)

        set_editor(b"LI r1, 42\nJR r254\n")
        command("forge save INPUT.ASM", "Forge source saved")
        command("boot GENERATE.PMF", "The payload returned, r1 = $000000000000002A")
        command("boot TARGET.PMF", "The payload returned, r1 = $000000000000002A")

        set_editor(b"LI r1, 2147483648\nJR r254\n")
        command("forge save INPUT.ASM", "Forge source saved")
        command("boot GENERATE.PMF", "The payload returned, r1 = $FFFFFFFFFFFFFFEA")
        command("boot TARGET.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(SELECT_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile SELECT.PMF", None)
        command("boot SELECT.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(BAD_SELECT_SOURCE)
        reply = command("forge run", None)
        assert re.search(r"!! Forge line 5, column \d+: Case or Default cannot follow Default", reply), reply
        command("boot SELECT.PMF", "The payload returned, r1 = $000000000000002A")
        command("forge print Bool(2 And -7)", "Forge result 1")
        assert "use Bool()" in command("forge print 2 And 1", None)
        set_editor(COUNTED_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile COUNTED.PMF", None)
        command("boot COUNTED.PMF", "The payload returned, r1 = $000000000000002A")
        set_editor(b"Procedure.q Main()\n Next\nEndProcedure\n")
        reply = command("forge run", None)
        assert re.search(r"!! Forge line 2, column \d+: Next requires an open For", reply), reply
        set_editor(COUNTED_STOP)
        assert "Forge wrote " in command("forge compile FORSTOP.PMF", None)
        interrupt("forge run", b"forge run\r\n", "Forge run cancelled.")
        interrupt("boot FORSTOP.PMF", b"come back when it is finished.", "The payload returned, r1 = $FFFFFFFFFFFFFFFF")
        command("echo FOR INPUT RESTORED", "FOR INPUT RESTORED")

        loaded = command("load SOURCE.ZEN", None)
        scratch = int(re.search(r"filling ([0-9A-F]+)", loaded)[1], 16)
        for name in ("opcodes.pbi", "alu.pbi"):
            stage_forge_source(name, scratch)
        set_editor(ENCODER_SOURCE)
        command("forge save ENCODE.ZEN", "Forge source saved")
        assert "Forge wrote " in command("forge build ENCODE.ZEN ENCODER.PMF", None)
        command("boot ENCODER.PMF", "The payload returned, r1 = $0000000000000020")
        command("boot ARITH.PMF", "The payload returned, r1 = $000000000000002A")

        set_editor(b"#zf_add = 1\n")
        command("forge save WRONG.PBI", "Forge source saved")
        set_editor(b'XIncludeFile "OPCODES.PBI"\nXIncludeFile "WRONG.PBI"\n'
                   b'Procedure.q Main()\n ProcedureReturn 42\nEndProcedure\n')
        command("forge save BADCONST.ZEN", "Forge source saved")
        reply = command("forge build BADCONST.ZEN ENCODER.PMF", None)
        assert re.search(r"!! Forge line 1, column \d+ in 1:/WRONG\.PBI: conflicting integer constant definition", reply), reply
        assert "undefined integer constant" in command("forge print #ZF_ADD", None)
        command("boot ENCODER.PMF", "The payload returned, r1 = $0000000000000020")
        for name in ("WRONG.PBI", "BADCONST.ZEN"):
            assert "!!" not in command(f"rm {name}", None)

        stage_forge_source("lexical.pbi", scratch)
        bad_line = b"If 1 : ProcedureReturn Missing() : EndIf"
        set_editor(b"Procedure.i Main()\n" + bad_line + b"\nProcedureReturn 42\nEndProcedure\n")
        reply = command("forge run", None)
        column = bad_line.index(b")") + 1
        assert f"!! Forge line 2, column {column}: unknown procedure" in reply, reply
        set_editor(LEXER_SOURCE)
        command("forge run", "Forge result 42")
        command("forge run", "Forge result 42")
        command("forge save CHECKLEX.ZEN", "Forge source saved")
        assert "Forge wrote " in command("forge build CHECKLEX.ZEN LEXER.PMF", None)
        command("boot LEXER.PMF", "The payload returned, r1 = $000000000000002A")
        command("boot LEXER.PMF", "The payload returned, r1 = $000000000000002A")

        stage_forge_source("truth.pbi", scratch)
        set_editor(TRUTH_SOURCE)
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile TRUTH.PMF", None)
        command("boot TRUTH.PMF", "The payload returned, r1 = $000000000000002A")

        units, expected_sum = capacity_sources()
        source_bytes = sum(map(len, units.values()))
        assert 131072 < source_bytes < 262144
        for name, source in units.items():
            stage_binary_file(name, source, scratch)
        assert "Forge wrote " in command("forge build CAPACITY.ZEN CAPACITY.PMF", None)
        command("boot CAPACITY.PMF", f"The payload returned, r1 = ${expected_sum:016X}")
        set_editor(WIDE_WRITER)
        command("forge run", "Forge result 98304")
        command("boot WIDE.PMF", "The payload returned, r1 = $000000000000002A")

        stage_forge_source("variables.pbi", scratch)
        set_editor(RECORD_SOURCE)
        command("forge run", "Forge result 42")
        command("forge run", "Forge result 42")
        assert "Forge wrote " in command("forge compile RECORDS.PMF", None)
        command("boot RECORDS.PMF", "The payload returned, r1 = $000000000000002A")
        command("boot RECORDS.PMF", "The payload returned, r1 = $000000000000002A")


        command("forge play " + " ".join(["440 20"] * 16), "Forge sound playing")
        command("forge sound off", "Forge sound idle")

        client.socket.sendall(b"halt\r")
        assert process.wait(timeout=30) == 0
        thread.join(timeout=3)
        log = "".join(lines)
        assert "HOST_GPU_REFUSED" not in log and "HOST_GPU_ERROR" not in log
        serial = bytes.fromhex(re.search(r"^SERIAL0 ([0-9A-Fa-f]+)$", log, re.M)[1])
        assert b"Anvil stopped." in serial
        files = exfat.root_files((out / "disk0.img").read_bytes())
        assert files["SOURCE.ZEN"] == SOURCE
        assert files["SAVED.ZEN"] == (
            b"Procedure.q Main()\n  Protected test.q = 7\n  test = test * 6\n"
            b"  ProcedureReturn test\nEndProcedure\n"
        )
        check_container(files["OUT.PMF"], encode)
        payload = files["ARRAY.PMF"]
        assert struct.unpack_from("<I", payload, 56)[0] == 1
        assert payload[-(4 + 3) * 8:] == bytes((4 + 3) * 8)
        assert hashlib.sha256(payload[128:]).digest() == payload[64:96]
        payload = files["LARGE.PMF"]
        assert len(payload) > 128 + 4096 * 8
        assert payload[-4096 * 8:] == bytes(4096 * 8)
        assert hashlib.sha256(payload[128:]).digest() == payload[64:96]
        for name, storage in (("TYPED.PMF", 8), ("BUFFER.PMF", 32768)):
            payload = files[name]
            assert len(payload) > 128 + storage
            assert struct.unpack_from("<I", payload, 56)[0] == 1
            assert payload[-storage:] == bytes(storage)
            assert hashlib.sha256(payload[128:]).digest() == payload[64:96]
        assert files["OUTB.BIN"] == b"\x00\xff\x2a"
        payload = files["FILES.PMF"]
        assert struct.unpack_from("<I", payload, 56)[0] == 5
        assert hashlib.sha256(payload[128:]).digest() == payload[64:96]
        assert files["PACK.BIN"] == bytes.fromhex("10 32 54 76 98 BA DC FE FE 07")
        payload = files["PACKED.PMF"]
        assert struct.unpack_from("<I", payload, 56)[0] == 5
        assert hashlib.sha256(payload[128:]).digest() == payload[64:96]
        assert files["INCLUDE.PMF"] == files["EDITOR.PMF"]
        code = files["INCLUDE.PMF"]
        assert hashlib.sha256(code[128:]).digest() == code[64:96]
        assert files["BIG.ZEN"] == b";" + b" " * 8749 + b"\n" + SOURCE
        assert files["FULL1.ZEN"] == files["FULL2.ZEN"] == b";" + b" " * 131071
        assert files["BIG.PMF"] == files["OUT.PMF"]
        assert "BAD.BIN" not in files
        for name, value in (("EDIT73.PMF", 73), ("TARGET.PMF", 42)):
            image = files[name]
            assert struct.unpack_from("<8sII", image) == (b"PMFBOOT\0", 2, 128)
            load, entry, length, bss, bss_length, flags = struct.unpack_from("<QQQQQI", image, 16)
            assert (entry, length, bss, bss_length, flags) == (load, 16, load + 16, 0, 1)
            assert struct.unpack_from("<IIQ", image, 96) == (2, 1, ((load + 31) & -16) + 16384)
            expected = struct.pack("<QQ", encode("LI", rd=1, imm32=value), encode("JR", ra=254))
            assert image[128:] == expected
            assert image[64:96] == hashlib.sha256(expected).digest()
        selected = files["SELECT.PMF"]
        assert struct.unpack_from("<I", selected, 56)[0] == 5
        assert hashlib.sha256(selected[128:]).digest() == selected[64:96]
        counted = files["COUNTED.PMF"]
        assert struct.unpack_from("<I", counted, 56)[0] == 5
        assert hashlib.sha256(counted[128:]).digest() == counted[64:96]
        generated = files["ARITH.PMF"]
        expected = struct.pack(
            "<QQQQ",
            encode("LI", rd=2, imm32=26),
            encode("LI", rd=3, imm32=16),
            encode("ADD", rd=1, ra=2, rb=3),
            encode("JR", ra=254),
        )
        assert struct.unpack_from("<8sII", generated) == (b"PMFBOOT\0", 2, 128)
        load, entry, size, bss, bss_size, flags = struct.unpack_from("<QQQQQI", generated, 16)
        assert (entry, size, bss, bss_size, flags) == (load, len(expected), load + len(expected), 0, 1)
        assert generated[128:] == expected
        assert hashlib.sha256(expected).digest() == generated[64:96]
        assert struct.unpack_from("<I", files["ENCODER.PMF"], 56)[0] == 5
        for name in ("opcodes.pbi", "alu.pbi"):
            source = (ROOT / "Zentaji/Forge" / name).read_bytes()
            assert files[name.upper()] == source
        lexer = files["LEXER.PMF"]
        initial = struct.pack("<8xqqqqQ8x", -5, 4, 0, 0, 0xF102030405060708)
        assert lexer.endswith(initial) and struct.unpack_from("<I", lexer, 56)[0] == 1
        assert hashlib.sha256(lexer[128:]).digest() == lexer[64:96]
        assert files["LEXICAL.PBI"] == (ROOT / "Zentaji/Forge/lexical.pbi").read_bytes()
        truth = files["TRUTH.PMF"]
        assert struct.unpack_from("<I", truth, 56)[0] == 1
        assert hashlib.sha256(truth[128:]).digest() == truth[64:96]
        assert files["TRUTH.PBI"] == (ROOT / "Zentaji/Forge/truth.pbi").read_bytes()
        for name, source in units.items():
            assert files[name] == source
        scaled = files["CAPACITY.PMF"]
        code_bytes = struct.unpack_from("<Q", scaled, 32)[0]
        assert 65536 < code_bytes == len(scaled) - 128
        assert hashlib.sha256(scaled[128:]).digest() == scaled[64:96]
        wide = files["WIDE.PMF"]
        expected_wide = struct.pack("<QQ", encode("LI", rd=1, imm32=42), encode("JR", ra=254))
        expected_wide += bytes(98304 - len(expected_wide) - 1) + b"\xA5"
        assert struct.unpack_from("<Q", wide, 32)[0] == 98304
        assert wide[128:] == expected_wide
        assert hashlib.sha256(expected_wide).digest() == wide[64:96]
        record = files["RECORDS.PMF"]
        assert struct.unpack_from("<I", record, 56)[0] == 1
        assert record.endswith(bytes(144))
        assert hashlib.sha256(record[128:]).digest() == record[64:96]
        assert files["VARIABLES.PBI"] == (ROOT / "Zentaji/Forge/variables.pbi").read_bytes()
        (out / "guest-encoded.pmf").write_bytes(generated)
        (out / "guest-built.pmf").write_bytes(files["OUT.PMF"])
        (out / "result.json").write_text(json.dumps(
            dict(image_sha256=digest, compiler="guest", returned=42, delay_millis=delay_millis, arrays=True, typed_buffers=True, file_io=True, packed_output=True, includes=True, payload_writer=True, select=True, counted=True, resident_encoder=True, resident_lexer=True, resident_truth=True, resident_records=True, capacity=dict(source_bytes=source_bytes, code_bytes=code_bytes, returned=expected_sum, packed_bytes=len(wide)-128), transcript=transcript),
            indent=2,
        ) + "\n")
        print("PASS built-in Zentaji Forge immediate expressions, editor, source disk I/O, and native PMF output")
    finally:
        if client:
            client.close()
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=10)
        thread.join(timeout=3)
        (out / "run.log").write_text("".join(lines))
        (out / "transcript.txt").write_text("\n".join(transcript), encoding="utf-8")


if __name__ == "__main__":
    main()
