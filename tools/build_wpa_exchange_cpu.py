"""Build the test of the four-way handshake, WPA2 and WPA3, for a returning physical Pi run.

wpa_exchange_model.py plays the access point; every answer has to be the one it works out."""
from pathlib import Path
import argparse,os,random,subprocess
from pmf_compiler import resolve_compiler
import wpa_exchange_model as m

def build(compiler,out):
 root=Path(__file__).resolve().parents[1];out.mkdir(parents=True,exist_ok=False)
 s=''.join(f'XIncludeFile "{n}"\n' for n in ['RaspberryPi4/Lib/mmu.pi4','Anvil/Core/sha256.pbi','Anvil/Crypto/sha1.pbi','Anvil/Crypto/hmacsha1.pbi','Anvil/Crypto/aes.pbi','Anvil/Crypto/keywrap.pbi','Anvil/Net/wpa2sup.pbi'])
 s+=r'''
#REPORT=$E1C00000
Global faults.i,first.i,checks.i,actual.i
Global Dim heard.a[400]
Procedure Expect(number.i,value.i,wanted.i)
 checks=checks+1
 If value<>wanted
  If faults=0 : first=number : actual=value : EndIf
  faults=faults+1
 EndIf
EndProcedure
Procedure.i Same(a.i,b.i,n.i)
 Define i.i
 For i=0 To n-1 : If PeekA(a+i)<>PeekA(b+i) : ProcedureReturn 0 : EndIf : Next
 ProcedureReturn 1
EndProcedure
Procedure.i Hear(frame.i,n.i,flip.i)                               ; with the byte at flip turned over, or none
 Define i.i
 For i=0 To n-1 : heard[i]=PeekA(frame+i) : Next
 If flip>=0 : heard[flip]=heard[flip] ! 1 : EndIf
 ProcedureReturn Wpa2SupHandle(@heard[0],n)
EndProcedure
Procedure.i HearLater(frame.i,n.i)
 Define i.i
 For i=0 To n-1 : heard[i]=PeekA(frame+i) : Next
 ProcedureReturn Wpa2SupHandleSession(@heard[0],n)
EndProcedure
Procedure Said(number.i,frame.i,n.i)
 Expect(number,Wpa2SupTxLen(),n) : Expect(number+1,Same(Wpa2SupTxPtr(),frame,n),1)
EndProcedure
Procedure Begin(akm.i,pmk.i,spa.i,aa.i,rsn.i,rsnBytes.i,nonce.i)
 Wpa2SupWipe() : Wpa2SupSetAkm(akm) : Expect(90,Wpa2SupBegin(pmk,spa,aa,rsn,rsnBytes),1) : Wpa2SupSetSnonce(nonce)
EndProcedure
Procedure.i Main()
 Define i.i,rc.i
 For i=0 To 63 : PokeI(#REPORT+i*8,0) : Next
 MmuClearNc() : rc=MmuBuildTables($4F80000) : If rc<>0 : ProcedureReturn 2 : EndIf
 MmuEnableCached()
'''
 data={};r=random.Random(24);B=lambda n:bytes(r.randrange(256) for _ in range(n))
 def d(name,b):data[name]=b;return f'?{name}'
 for akm in (2,8):
  for turn in range(2):
   n=f'a{akm}t{turn}';base=akm*1000+turn*100;pmk,aa,spa,an,sn,gtk,igtk,ipn=B(32),B(6),B(6),B(32),B(32),B(16),B(16),B(6)
   rsn=bytes.fromhex('30140100000fac040100000fac040100000fac02'+'0000') if akm==2 else bytes.fromhex('301a0100000fac040100000fac040100000fac08c0000000000fac06')
   k=m.ptk(akm,pmk,aa,spa,an,sn);kck,kek=k[:16],k[16:32]
   m1=m.frame(akm,spa,aa,0x0088,1,an,b'',keylen=16);m2=m.frame(akm,aa,spa,0x0108,1,sn,rsn,kck)
   parts=[rsn,m.gtk_kde(1+turn,gtk)]+([m.igtk_kde(4+turn,ipn,igtk)] if akm==8 else []);rsc=B(6)+b'\0\0'
   m3=m.frame(akm,spa,aa,0x13c8,2,an,m.keydata(kek,*parts),kck,rsc,16);m4=m.frame(akm,aa,spa,0x0308,2,bytes(32),b'',kck)
   s+=f' Begin({akm},{d(n+"pmk",pmk)},{d(n+"spa",spa)},{d(n+"aa",aa)},{d(n+"rsn",rsn)},{len(rsn)},{d(n+"sn",sn)})\n'
   s+=f' Expect({base+1},Hear({d(n+"m1",m1)},{len(m1)},-1),1) : Said({base+2},{d(n+"m2",m2)},{len(m2)})\n'
   s+=f' Expect({base+4},Same(Wpa2SupTk(),{d(n+"tk",k[32:48])},16),1)\n'
   wrong=m.frame(akm,spa,aa,0x13c8,2,an,m.keydata(kek,*parts),bytes(16),rsc,16)
   other=m.frame(10-akm,spa,aa,0x13c8,2,an,m.keydata(kek,*parts),kck,rsc,16)
   s+=f' Expect({base+5},Hear({d(n+"other",other)},{len(other)},-1),-4)\n'
   restart=f' Begin({akm},?{n}pmk,?{n}spa,?{n}aa,?{n}rsn,{len(rsn)},?{n}sn) : Hear(?{n}m1,{len(m1)},-1)\n'
   s+=f' Expect({base+6},Hear({d(n+"wrong",wrong)},{len(wrong)},-1),-5)\n'+restart
   s+=f' Expect({base+7},Hear({d(n+"m3",m3)},{len(m3)},{120}),-5)\n'+restart
   s+=f' Expect({base+8},Hear(?{n}m3,{len(m3)},-1),2) : Said({base+9},{d(n+"m4",m4)},{len(m4)})\n'
   s+=f' Expect({base+11},Wpa2SupGtkLen(),16) : Expect({base+12},Wpa2SupGtkIndex(),{1+turn}) : Expect({base+13},Same(Wpa2SupGtk(),{d(n+"gtk",gtk)},16),1) : Expect({base+14},Same(Wpa2SupGtkRsc(),{d(n+"rsc",rsc)},8),1)\n'
   s+=f' Expect({base+15},Hear(?{n}m3,{len(m3)},-1),-10)\n'                       # the same message once more
   if akm==8:
    s+=f' Expect({base+16},Wpa2SupIgtkLen(),16) : Expect({base+17},Wpa2SupIgtkIndex(),{4+turn}) : Expect({base+18},Same(Wpa2SupIgtk(),{d(n+"igtk",igtk)},16),1) : Expect({base+19},Same(Wpa2SupIgtkIpn(),{d(n+"ipn",ipn)},6),1)\n'
    without=m.frame(akm,spa,aa,0x13c8,2,an,m.keydata(kek,rsn,m.gtk_kde(1,gtk)),kck,rsc,16);plain=m.frame(akm,spa,aa,0x03c8,2,an,b''.join(parts),kck,rsc,16)
    s+=restart+f' Expect({base+20},Hear({d(n+"without",without)},{len(without)},-1),-13)\n'+restart+f' Expect({base+21},Hear({d(n+"plain",plain)},{len(plain)},-1),-14)\n'
   else:s+=f' Expect({base+16},Wpa2SupIgtkLen(),0)\n'
   # a new group key during the session
   new,newi=B(16),B(16);g=[m.gtk_kde(2-turn,new)]+([m.igtk_kde(5-turn,ipn,newi)] if akm==8 else [])
   g1=m.frame(akm,spa,aa,0x1380,3,bytes(32),m.keydata(kek,*g),kck,rsc);g2=m.frame(akm,aa,spa,0x0300,3,bytes(32),b'',kck)
   s+=restart+f' Hear(?{n}m3,{len(m3)},-1) : Wpa2SupSessionArm()\n Expect({base+30},HearLater({d(n+"g1",g1)},{len(g1)}),3) : Said({base+31},{d(n+"g2",g2)},{len(g2)})\n'
   s+=f' Expect({base+33},Same(Wpa2SupGtk(),{d(n+"new",new)},16),1) : Expect({base+34},Wpa2SupGtkIndex(),{2-turn}) : Expect({base+35},HearLater(?{n}g1,{len(g1)}),-10)\n'
   if akm==8:s+=f' Expect({base+36},Same(Wpa2SupIgtk(),{d(n+"newi",newi)},16),1) : Expect({base+37},Wpa2SupIgtkIndex(),{5-turn})\n'
 s+=r''' Wpa2SupWipe() : Expect(9001,Wpa2SupIgtkLen(),0) : For i=0 To 15 : Expect(9002,PeekA(Wpa2SupIgtk()+i),0) : Next
 PokeI(#REPORT+8,checks) : PokeI(#REPORT+16,faults) : PokeI(#REPORT+24,first) : PokeI(#REPORT+32,actual) : PokeI(#REPORT,$31415057)
 MmuDisableCachedFlushed()
 ProcedureReturn Bool(faults<>0)
EndProcedure
DataSection
'''
 for name,b in data.items():s+=name+':\n'+''.join(' Data.a '+','.join(f'${x:02X}' for x in b[i:i+32])+'\n' for i in range(0,len(b),32))
 s+='EndDataSection\n'
 source=out/'proof.pi4';source.write_text(s,encoding='utf8')
 q=subprocess.run([str(resolve_compiler(compiler)),'--compile',str(source),'-t','pi4','--load-addr','0x1000000','--stack-addr','0x4f00000','--entry-returns','--wants-services','-o',str(out/'proof.img')],env=dict(os.environ,PMF_ROOT=str(root)),capture_output=True,text=True,encoding='utf8',errors='replace')
 log=q.stdout+q.stderr;(out/'compile.txt').write_text(log,encoding='utf8');print(log[-1500:]);assert q.returncode==0
if __name__=='__main__':
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--compiler',required=True);ap.add_argument('--out',type=Path,required=True);a=ap.parse_args();build(a.compiler,a.out.resolve())
