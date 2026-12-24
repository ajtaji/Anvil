"""The graphical console scrolls: after more empty lines than the screen has rows, every row shows the same prompt.

The built monitor boots through the machine ROM on the live runner with the host's GPU. Empty command lines arrive over
the serial port one at a time, so each scrolls the screen by one row and is painted by itself. A row that only moved
in the text model but was not painted again would still show the boot messages. The clock and the logo above the
console are not part of the comparison.
"""
import argparse
from pathlib import Path
import re
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zlib
ROOT=Path(__file__).resolve().parents[1]
W,H,TOP,LINES=640,480,128,45

def pixels(path):
    """An eight-bit RGB PNG as one bytes object for each row."""
    data=path.read_bytes();at=8;packed=b''
    while at<len(data):
        size,kind=struct.unpack('>I4s',data[at:at+8]);body=data[at+8:at+8+size];at+=12+size
        if kind==b'IHDR':w,h,depth,colour=struct.unpack('>IIBB',body[:10]);assert (depth,colour)==(8,2),(depth,colour)
        elif kind==b'IDAT':packed+=body
    raw=zlib.decompress(packed);stride=w*3;rows=[];above=bytearray(stride)
    for y in range(h):
        filtered=raw[y*(stride+1)];line=bytearray(raw[y*(stride+1)+1:(y+1)*(stride+1)])
        for x in range(stride):
            a=line[x-3] if x>=3 else 0;b=above[x];c=above[x-3] if x>=3 else 0
            if filtered==1:line[x]=(line[x]+a)&255
            elif filtered==2:line[x]=(line[x]+b)&255
            elif filtered==3:line[x]=(line[x]+(a+b)//2)&255
            elif filtered==4:
                p=a+b-c;pa,pb,pc=abs(p-a),abs(p-b),abs(p-c)
                line[x]=(line[x]+(a if pa<=pb and pa<=pc else b if pb<=pc else c))&255
        rows.append(bytes(line));above=line
    return w,h,rows

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--zen-tools',type=Path,required=True);ap.add_argument('--keep',type=Path)
    a=ap.parse_args();zt=a.zen_tools.resolve();sys.path.insert(0,str(zt))
    import zen_native_fixture as F
    image=ROOT/'build/zentaji/anvil.zex';raw=image.read_bytes()
    with tempfile.TemporaryDirectory(prefix='zen-scroll-') as tmp:
        td=a.keep.resolve() if a.keep else Path(tmp);td.mkdir(parents=True,exist_ok=True)
        m=F.Fixture(ram_size=128<<20,cores=2,hostfiles=[['anvil.zex',bytearray(raw),False]],display_modes=[(W,H,60000)])
        m.power_on(0,0);m.write(td);shot=td/'scrolled.png'
        p=subprocess.Popen([str(zt/('zenwin.exe' if sys.platform=='win32' else 'zenwin')),'machine.txt','--headless','--live','--live-seconds','90','--max','100000000000','--mute','--serial-listen','0','--screenshot',str(shot)],cwd=td,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
        try:
            port=None
            for text in p.stdout:
                found=re.match(rb'SERIAL_LISTEN 127\.0\.0\.1 (\d+)',text)
                if found:port=int(found[1]);break
            assert port,'the runner opened no serial listener'
            log=[];threading.Thread(target=lambda:log.extend(p.stdout),daemon=True).start()
            with socket.create_connection(('127.0.0.1',port)) as s:
                s.settimeout(60)
                def prompt():
                    got=b''
                    while b'pmf> ' not in got:
                        more=s.recv(65536);assert more,'the serial connection ended';got+=more
                prompt();time.sleep(4)          # the first picture compiles its shaders
                for _ in range(LINES):
                    s.sendall(b'\r');prompt();time.sleep(.06)
                time.sleep(1);s.sendall(b'halt\r')
                p.wait(60)
        finally:
            if p.poll() is None:p.kill();p.wait()
        w,h,rows=pixels(shot);assert (w,h)==(W,H)
        # The prompt's rows repeat with the line height, which the picture itself gives.
        ink=[y for y in range(TOP,h) if any(row_colour(rows[y],x) for x in range(8,60))]
        starts=[y for y in ink if y-1 not in ink]
        line_height=starts[1]-starts[0];first=TOP
        shown=(h-TOP-8)//line_height
        same=[b''.join(rows[first+r*line_height:first+(r+1)*line_height]) for r in range(shown)]
        wanted=same[1];assert any(row_colour(rows[first+line_height+y],x) for y in range(line_height) for x in range(8,60)),'the second row shows no prompt after the scroll'
        # The last rows hold the halt command and its messages.
        wrong=[r for r in range(shown-8) if same[r]!=wanted]
        assert not wrong,('rows that still show something else after the scroll',wrong,str(shot))
    print('PASS console scroll: %d empty lines on %d rows, one painted at a time; %d rows show the same prompt, pixel for pixel'%(LINES,shown,shown-8))

def row_colour(row,x):
    r,g,b=row[x*3:x*3+3]
    return b>120 and b>r+60

if __name__=='__main__':main()
