"""What the TrueType reader remembers against what it reads from the font, on the native CPU.

The glyphs of the first 128 characters are looked up once when the character map opens, and the pairs asked for last
keep their positioning values. Every remembered answer must be the one the font gives: all 128 characters, all pairs
of printable characters twice in two different orders (so entries are found, replaced and found again), and again
after both tables were filled with nonsense and the font was opened anew.
"""
import argparse
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
from pmf_compiler import resolve_compiler
ROOT=Path(__file__).resolve().parents[1]
SOURCE=r'''XIncludeFile "Zentaji/Board/console.pbi"
XIncludeFile "Anvil/Graphics/truetype_renderer.pbi"
XIncludeFile "RaspberryPi4/Monitor/anvil_boot_ttf.pi4"
Global Dim report.q[8]
Global Dim kept.i[8]
Global Dim direct.i[8]
Global Dim glyph.i[95]
Procedure.i Characters()
 Protected n.i,found.i
 For n=0 To 127
  If AnvilTrueTypeGlyphForCodepoint(n)<>anvil_ttc_Lookup(n) Or AnvilTrueTypeCmapError()<>#ANVIL_TTC_E_NONE : ProcedureReturn 0 : EndIf
  If anvil_ttc_Lookup(n)<>0 : found=found+1 : EndIf
 Next
 report[0]=found
 For n=0 To 94 : glyph[n]=AnvilTrueTypeGlyphForCodepoint(32+n) : Next
 ProcedureReturn 1
EndProcedure
Procedure.i Pairs(byRight.i)
 Protected a.i,b.i,left.i,right.i,pass.i,field.i,moved.i
 For a=0 To 94
  For b=0 To 94
   left=glyph[a] : right=glyph[b]
   If byRight<>0 : left=glyph[b] : right=glyph[a] : EndIf
   For field=0 To 7 : direct[field]=0 : Next
   If anvil_tg_PairFind(left,right,@direct[0])<>1 : ProcedureReturn 0 : EndIf
   For pass=0 To 1
    For field=0 To 7 : kept[field]=77 : Next
    If AnvilTrueTypePairPosition(left,right,@kept[0])<>1 : ProcedureReturn 0 : EndIf
    For field=0 To 7
     If kept[field]<>direct[field] : ProcedureReturn 0 : EndIf
    Next
   Next
   If direct[2]<>0 : moved=moved+1 : EndIf
  Next
 Next
 report[1+byRight]=moved
 ProcedureReturn 1
EndProcedure
Procedure.i Main()
 Protected n.i
 AnvilTrueTypeSlotsInit()
 If AnvilTrueTypeSlotLoad(#ANVIL_TTS_BOOT_SLOT,?anvilBootTtf,#ANVIL_BOOT_TTF_BYTES)=0 Or AnvilTrueTypeSlotSelect(#ANVIL_TTS_BOOT_SLOT)=0 : ProcedureReturn 1 : EndIf
 If Characters()=0 : ProcedureReturn 2 : EndIf
 If Pairs(0)=0 : ProcedureReturn 3 : EndIf
 If Pairs(1)=0 : ProcedureReturn 4 : EndIf
 For n=0 To 127 : anvil_ttc_ascii[n]=9999 : Next
 For n=0 To 8191 : anvil_tg_pairValues[n]=-9999 : Next
 If AnvilTrueTypePairPosition(glyph[0],glyph[1],0)<>0 Or AnvilTrueTypePairPosition(-1,glyph[1],@kept[0])<>0 : ProcedureReturn 5 : EndIf
 If AnvilTrueTypePairPosition(glyph[0],AnvilTrueTypeGlyphCount(),@kept[0])<>0 : ProcedureReturn 6 : EndIf
 If anvil_tts_OpenParser(?anvilBootTtf,#ANVIL_BOOT_TTF_BYTES)=0 : ProcedureReturn 7 : EndIf
 If Characters()=0 : ProcedureReturn 8 : EndIf
 If Pairs(1)=0 : ProcedureReturn 9 : EndIf
 ProcedureReturn 42
EndProcedure
'''
def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--compiler');ap.add_argument('--zen-tools',type=Path,required=True)
    args=ap.parse_args();cc=resolve_compiler(args.compiler);zt=args.zen_tools.resolve()
    sys.path.insert(0,str(zt));import zen_native_fixture as F
    def run(argv):
        p=subprocess.run([str(v) for v in argv],cwd=ROOT,env=dict(os.environ,PMF_ROOT=str(ROOT)),capture_output=True,text=True,encoding='utf-8',errors='replace',timeout=120)
        assert p.returncode==0,(p.returncode,p.stdout[-3000:],p.stderr)
        return p.stdout
    with tempfile.TemporaryDirectory(prefix='zen-text-tables-') as tmp:
        td=Path(tmp);src=td/'tables.zentaji';image=td/'tables.zex';src.write_text(SOURCE)
        run([cc,'--compile',src,'-o',image])
        import zasm_ref as A
        ref=A.Asm();ref.assemble(Path(str(image)+'.asm').read_text(encoding='utf-8-sig'))
        machine=F.Fixture(ram_size=32<<20);machine.load_image(image.read_bytes());machine.write(td)
        result=run([zt/'zenemu.exe',td/'machine.txt','--max','2000000000','--ram',td/'final.bin'])
        end=next(line for line in result.splitlines() if line.startswith('END '))
        report=struct.unpack_from('<8q',(td/'final.bin').read_bytes(),ref.sym['GLOBAL_REPORT'])
        assert ' exit=2A ' in end,(end,report)
        assert report[0]>=95 and report[1]==report[2]>0,report
    print('PASS TrueType tables: 128 characters (%d with a glyph) and 9025 pairs (%d kerned) as the font gives them, replaced, after refusals and after opening the font again'%(report[0],report[1]))
if __name__=='__main__':main()
