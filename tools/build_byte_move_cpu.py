"""Build the test of the network code's copy and wipe for a returning physical Pi run.

Every pair of alignments, every length up to 80 and some longer ones, with bytes
around the target that have to stay, first with the caches on and then with the
MMU off, when an unaligned access would fault."""
from pathlib import Path
import argparse,os,subprocess
from pmf_compiler import resolve_compiler

def build(compiler,out):
 root=Path(__file__).resolve().parents[1];out.mkdir(parents=True,exist_ok=False)
 s=r'''XIncludeFile "RaspberryPi4/Lib/mmu.pi4"
XIncludeFile "Anvil/Network/byte_move.pbi"
#REPORT=$E1C00000
Global Dim from.q[260]
Global Dim into.q[260]
Global cases.i,faults.i,first.i
Procedure NoteFault(what.i)
 If faults=0 : first=what : EndIf
 faults=faults+1
EndProcedure
Procedure OneCase(a.i,b.i,n.i)
 Define i.i,s.i=@from[0]+a,d.i=@into[0]+16+b,v.i
 For i=0 To n+47 : PokeA(@into[0]+i,$A5) : Next
 NetMove(d,s,n) : cases=cases+1
 For i=0 To n+47
  v=$A5 : If i>=16+b And i<16+b+n : v=PeekA(s+i-16-b) : EndIf
  If PeekA(@into[0]+i)<>v : NoteFault(1000000+a*100000+b*10000+n) : Break : EndIf
 Next
 If a=0
  NetZero(d,n) : cases=cases+1
  For i=0 To n+47
   v=$A5 : If i>=16+b And i<16+b+n : v=0 : EndIf
   If PeekA(@into[0]+i)<>v : NoteFault(2000000+b*10000+n) : Break : EndIf
  Next
 EndIf
EndProcedure
Procedure AllCases()
 Define a.i,b.i,n.i,i.i
 For a=0 To 7 : For b=0 To 7
  For n=0 To 80 : OneCase(a,b,n) : Next
  For n=1500 To 1514 : OneCase(a,b,n) : Next
 Next : Next
 ; Down over itself, by every distance up to 20.
 For a=1 To 20
  For i=0 To 299 : PokeA(@into[0]+i,(i*7+3) & 255) : Next
  NetMove(@into[0]+3,@into[0]+3+a,200) : cases=cases+1
  For i=0 To 199
   If PeekA(@into[0]+3+i)<>(((3+a+i)*7+3) & 255) : NoteFault(3000000+a) : Break : EndIf
  Next
 Next
EndProcedure
Procedure.i Main()
 Define i.i,rc.i
 For i=0 To 63 : PokeI(#REPORT+i*8,0) : Next
 For i=0 To 2079 : PokeA(@from[0]+i,(i*13+(i>>8)*5+1) & 255) : Next
 MmuClearNc() : rc=MmuBuildTables($4F80000) : If rc<>0 : ProcedureReturn 2 : EndIf
 MmuEnableCached() : AllCases() : PokeI(#REPORT+8,cases) : PokeI(#REPORT+16,faults) : PokeI(#REPORT+24,first)
 MmuDisableCachedFlushed()
 AllCases() : PokeI(#REPORT+32,cases) : PokeI(#REPORT+40,faults) : PokeI(#REPORT+48,first) : PokeI(#REPORT,$4D4F5645)
 ProcedureReturn Bool(faults<>0)
EndProcedure
'''
 source=out/'proof.pi4';source.write_text(s,encoding='utf8')
 q=subprocess.run([str(resolve_compiler(compiler)),'--compile',str(source),'-t','pi4','--load-addr','0x1000000','--stack-addr','0x4f00000','--entry-returns','--wants-services','-o',str(out/'proof.img')],env=dict(os.environ,PMF_ROOT=str(root)),capture_output=True,text=True,encoding='utf8',errors='replace')
 log=q.stdout+q.stderr;(out/'compile.txt').write_text(log,encoding='utf8');print(log[-1500:]);assert q.returncode==0
if __name__=='__main__':
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--compiler',required=True);ap.add_argument('--out',type=Path,required=True);a=ap.parse_args();build(a.compiler,a.out.resolve())
