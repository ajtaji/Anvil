"""An independent access point for the four-way handshake, WPA2 and WPA3 (IEEE 802.11-2020 12.7), in plain Python."""
import hashlib,hmac,struct
def _tables():
 p=q=1;s=[0]*256
 while True:
  p=p^((p<<1)&255)^(0x1b if p&128 else 0);q^=q<<1;q^=q<<2;q^=q<<4;q&=255
  if q&128:q^=9
  s[p]=(q^((q<<1|q>>7)&255)^((q<<2|q>>6)&255)^((q<<3|q>>5)&255)^((q<<4|q>>4)&255))^0x63
  if p==1:break
 s[0]=0x63;return s
S=_tables();X=lambda a:((a<<1)^(0x1b if a&128 else 0))&255
def aes(key,block):
 w=[list(key[i:i+4]) for i in range(0,16,4)];rc=1
 for i in range(4,44):
  t=list(w[i-1])
  if i%4==0:t=[S[t[1]]^rc,S[t[2]],S[t[3]],S[t[0]]];rc=X(rc)
  w.append([a^b for a,b in zip(w[i-4],t)])
 k=[sum(w[i:i+4],[]) for i in range(0,44,4)];s=[a^b for a,b in zip(block,k[0])]
 for r in range(1,11):
  s=[S[s[(i+4*(i%4))%16]] for i in range(16)]
  if r<10:s=[X(s[c+i])^X(s[c+(i+1)%4])^s[c+(i+1)%4]^s[c+(i+2)%4]^s[c+(i+3)%4] for c in (0,4,8,12) for i in range(4)]
  s=[a^b for a,b in zip(s,k[r])]
 return bytes(s)
def cmac(key,m):
 def dbl(b):
  n=int.from_bytes(b,'big');return ((n<<1&(1<<128)-1)^(0x87 if n>>127 else 0)).to_bytes(16,'big')
 k=dbl(aes(key,bytes(16)));n=max(1,-(-len(m)//16));last=m[(n-1)*16:]
 if len(last)<16:k=dbl(k);last=last+b'\x80'+bytes(15-len(last))
 c=bytes(16);xor=lambda a,b:bytes(x^y for x,y in zip(a,b))
 for i in range(n-1):c=aes(key,xor(c,m[i*16:i*16+16]))
 return aes(key,xor(xor(c,last),k))
def wrap(kek,data):
 a=b'\xa6'*8;r=[data[i:i+8] for i in range(0,len(data),8)]
 for j in range(6):
  for i in range(len(r)):
   b=aes(kek,a+r[i]);a=(int.from_bytes(b[:8],'big')^(len(r)*j+i+1)).to_bytes(8,'big');r[i]=b[8:]
 return a+b''.join(r)
def ptk(akm,pmk,aa,spa,an,sn):
 label=b'Pairwise key expansion';ctx=min(aa,spa)+max(aa,spa)+min(an,sn)+max(an,sn)
 if akm==8:return b''.join(hmac.new(pmk,struct.pack('<H',i)+label+ctx+struct.pack('<H',384),hashlib.sha256).digest() for i in (1,2))[:48]
 return b''.join(hmac.new(pmk,label+b'\0'+ctx+bytes([i]),hashlib.sha1).digest() for i in range(3))[:48]
def frame(akm,da,sa,info,replay,nonce,data,kck=None,rsc=bytes(8),keylen=0):
 info|=0 if akm==8 else 2
 pdu=lambda mic:b'\x02\x03'+struct.pack('>H',95+len(data))+b'\x02'+struct.pack('>HH',info,keylen)+replay.to_bytes(8,'big')+nonce+bytes(16)+rsc+bytes(8)+mic+struct.pack('>H',len(data))+data
 mic=bytes(16)
 if kck:mic=cmac(kck,pdu(mic)) if akm==8 else hmac.new(kck,pdu(mic),hashlib.sha1).digest()[:16]
 return da+sa+b'\x88\x8e'+pdu(mic)
def keydata(kek,*parts):
 d=b''.join(parts)
 if len(d)%8:d+=b'\xdd'+bytes(7-len(d)%8)
 return wrap(kek,d)
gtk_kde=lambda idx,gtk:b'\xdd'+bytes([len(gtk)+6])+b'\x00\x0f\xac\x01'+bytes([idx,0])+gtk
igtk_kde=lambda idx,ipn,k:b'\xdd\x1c\x00\x0f\xac\x09'+struct.pack('<H',idx)+ipn+k
if __name__=='__main__':
 h=bytes.fromhex;k=h('2b7e151628aed2a6abf7158809cf4f3c');m=h('6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710')
 assert [cmac(k,m[:n]).hex() for n in (0,16,40,64)]==['bb1d6929e95937287fa37d129b756746','070a16b46b4d4144f79bdd9dd04a287c','dfa66747de9ae63030ca32611497c827','51f0bebf7e3b9d92fc49741779363cfe']
 assert wrap(h('000102030405060708090a0b0c0d0e0f'),h('00112233445566778899aabbccddeeff')).hex()=='1fa68b0a8112b447aef34bd8fb5a7b829d3e862371d2cfe5'
 print('AES-CMAC as in RFC 4493 and the key wrap as in RFC 3394')
