"""Build the test of Anvil/Crypto/sae.pbi for a returning physical Pi run.

The cases of tools/gen_sae_vectors.py, the messages that have to be refused, and one
start with numbers of the board's own generator, which sae_cpu_check.py works through."""
from pathlib import Path
import argparse,json,os,subprocess
from pmf_compiler import resolve_compiler

def build(compiler,out):
 root=Path(__file__).resolve().parents[1];out.mkdir(parents=True,exist_ok=False)
 cases=json.loads((root/'tools/fixtures/sae_vectors.json').read_text(encoding='utf8'))
 data=lambda h:' Data.a '+','.join(f'${h[i:i+2]}' for i in range(0,len(h),2))+'\n'
 s=''.join(f'XIncludeFile "{n}"\n' for n in ['RaspberryPi4/Lib/timer.pi4','RaspberryPi4/Lib/mmu.pi4','Anvil/Core/sha256.pbi','Anvil/Crypto/hmac.pbi','Anvil/Crypto/kdf80211.pbi','Anvil/Crypto/bignum.pbi','Anvil/Crypto/ec256.pbi','Anvil/Crypto/drbg.pbi','Anvil/Crypto/sae.pbi'])
 s+=r'''
#REPORT=$E1C00000
Global faults.i,first.i,checks.i
Global Dim msg.a[160]
Global Dim bad.a[160]
Procedure Expect(number.i,good.i)
 checks=checks+1
 If good=0
  If faults=0 : first=number : EndIf
  faults=faults+1
 EndIf
EndProcedure
Procedure.i Same(a.i,b.i,n.i)
 Define i.i
 For i=0 To n-1 : If PeekA(a+i)<>PeekA(b+i) : ProcedureReturn 0 : EndIf : Next
 ProcedureReturn 1
EndProcedure
Procedure Copy(d.i,s.i,n.i)
 Define i.i
 For i=0 To n-1 : PokeA(d+i,PeekA(s+i)) : Next
EndProcedure
; Everything up to the own commit, with the case's secret numbers.
Procedure.i Start(own.i,peer.i,pw.i,bytes.i,rand.i,mask.i)
 SaeWipe() : sae_Curve()
 If sae_Element(own,peer,pw,bytes)=0 : ProcedureReturn 0 : EndIf
 Copy(@saeRand[0],rand,32) : Copy(@saeMask[0],mask,32)
 ProcedureReturn sae_Commit()
EndProcedure
Procedure OneCase(k.i,own.i,peer.i,pw.i,bytes.i,rand.i,mask.i,mine.i,theirs.i,kck.i,pmk.i,pmkid.i,confirm.i,confirmed.i)
 Define n.i=k*100,i.i
 Expect(n+1,Start(own,peer,pw,bytes,rand,mask)) : Expect(n+2,Same(@saeOwn[0],mine,96))
 Expect(n+3,Bool(SaeWriteCommit(@msg[0],0,0)=98)) : Expect(n+4,Same(@msg[0]+2,mine,96)) : Expect(n+5,Bool(msg[0]=19 And msg[1]=0))
 Expect(n+6,Bool(SaeWriteConfirm(@msg[0],1)=0)) : Expect(n+7,Bool(SaePeerConfirm(@msg[0],34)=0))
 ; what has to be refused, and leaves the state as it was
 bad[0]=19 : bad[1]=0 : Copy(@bad[0]+2,theirs,96)
 Expect(n+10,Bool(SaePeerCommit(@bad[0],97)=0))
 bad[0]=20 : Expect(n+11,Bool(SaePeerCommit(@bad[0],98)=0)) : bad[0]=19
 For i=2 To 33 : bad[i]=0 : Next : Expect(n+12,Bool(SaePeerCommit(@bad[0],98)=0))
 bad[33]=1 : Expect(n+13,Bool(SaePeerCommit(@bad[0],98)=0))
 Copy(@bad[0]+2,@saeRBytes[0],32) : Expect(n+14,Bool(SaePeerCommit(@bad[0],98)=0))
 Copy(@bad[0]+2,theirs,96) : bad[97]=bad[97] ! 1 : Expect(n+15,Bool(SaePeerCommit(@bad[0],98)=0))
 For i=34 To 97 : bad[i]=0 : Next : Expect(n+16,Bool(SaePeerCommit(@bad[0],98)=0))
 Copy(@bad[0]+34,@saePBytes[0],32) : Expect(n+17,Bool(SaePeerCommit(@bad[0],98)=0))
 Copy(@bad[0]+2,mine,96) : Expect(n+18,Bool(SaePeerCommit(@bad[0],98)=0))
 Copy(@bad[0]+2,theirs,96) : Expect(n+20,SaePeerCommit(@bad[0],98))
 Expect(n+21,Same(@saeKck[0],kck,32)) : Expect(n+22,Same(SaePmk(),pmk,32)) : Expect(n+23,Same(SaePmkid(),pmkid,16))
 Expect(n+24,Bool(SaePeerCommit(@bad[0],98)=0)) : Expect(n+25,Bool(SaeDone()=0))
 Expect(n+26,Bool(SaeWriteConfirm(@msg[0],1)=34)) : Expect(n+27,Bool(msg[0]=1 And msg[1]=0)) : Expect(n+28,Same(@msg[0]+2,confirm,32))
 Expect(n+30,Bool(SaePeerConfirm(@msg[0],34)=0))                         ; our own, sent back
 bad[0]=1 : bad[1]=0 : Copy(@bad[0]+2,confirmed,32)
 Expect(n+31,Bool(SaePeerConfirm(@bad[0],33)=0)) : bad[33]=bad[33] ! 128 : Expect(n+32,Bool(SaePeerConfirm(@bad[0],34)=0)) : bad[33]=bad[33] ! 128
 bad[0]=2 : Expect(n+33,Bool(SaePeerConfirm(@bad[0],34)=0)) : bad[0]=1 : Expect(n+34,Bool(SaeDone()=0))
 Expect(n+35,SaePeerConfirm(@bad[0],34)) : Expect(n+36,SaeDone())
 SaeWipe() : Expect(n+37,Bool(SaeDone()=0)) : For i=0 To 31 : If saePmkBytes[i]<>0 Or saeKck[i]<>0 : Expect(n+38,0) : EndIf : Next
EndProcedure
Procedure.i Main()
 Define i.i,rc.i,t.i
 For i=0 To 127 : PokeI(#REPORT+i*8,0) : Next
 MmuClearNc() : rc=MmuBuildTables($4F80000) : If rc<>0 : ProcedureReturn 2 : EndIf
 MmuEnableCached()
'''
 names=['a','c','pw','rand','mask','own','peer','kck','pmk','pmkid','confirm','peerconfirm']
 for k,c in enumerate(cases):
  a=[f'?c{k}{n}' for n in names];a.insert(3,str(len(c['pw'])//2));s+=f' OneCase({k},'+','.join(a)+')\n'
 s+=r''' Expect(9001,Bool(SaeBegin(?c0a,?c0c,?c0pw,14)=0))                        ; no numbers from a generator without a seed
 SaeSetRandom(@DrbgGenerate) : Expect(9005,Bool(SaeBegin(?c0a,?c0c,?c0pw,14)=0)) : DrbgInit(?Seed,48) : t=Micros() : Expect(9002,SaeBegin(?c0a,?c0c,?c0pw,14)) : PokeI(#REPORT+32,Micros()-t)
 Copy(#REPORT+256,@saeOwn[0],96) : Copy(#REPORT+352,@saeRand[0],32)
 msg[0]=19 : msg[1]=0 : Copy(@msg[0]+2,?c0peer,96) : t=Micros() : Expect(9003,SaePeerCommit(@msg[0],98)) : PokeI(#REPORT+40,Micros()-t)
 Copy(#REPORT+384,SaePmk(),32) : Expect(9004,Bool(SaeBegin(?c0a,?c0c,?c0pw,0)=0)) : SaeWipe()
 PokeI(#REPORT+8,checks) : PokeI(#REPORT+16,faults) : PokeI(#REPORT+24,first) : PokeI(#REPORT,$31454153)
 MmuDisableCachedFlushed()
 ProcedureReturn Bool(faults<>0)
EndProcedure
DataSection
Seed:
'''+data(bytes((i*37+11)&255 for i in range(48)).hex())
 for k,c in enumerate(cases):
  for n in names:s+=f'c{k}{n}:\n'+data(c[n])
 s+='EndDataSection\n'
 source=out/'proof.pi4';source.write_text(s,encoding='utf8')
 q=subprocess.run([str(resolve_compiler(compiler)),'--compile',str(source),'-t','pi4','--load-addr','0x1000000','--stack-addr','0x4f00000','--entry-returns','--wants-services','-o',str(out/'proof.img')],env=dict(os.environ,PMF_ROOT=str(root)),capture_output=True,text=True,encoding='utf8',errors='replace')
 log=q.stdout+q.stderr;(out/'compile.txt').write_text(log,encoding='utf8');print(log[-1500:]);assert q.returncode==0
if __name__=='__main__':
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--compiler',required=True);ap.add_argument('--out',type=Path,required=True);a=ap.parse_args();build(a.compiler,a.out.resolve())
