"""An independent SAE handshake (WPA3-Personal, group 19, hunting and pecking) in plain Python.

Run alone it checks itself against the example of IEEE 802.11-2020 Annex J.10 and writes
tools/fixtures/sae_vectors.json, the cases build_sae_cpu.py puts to Anvil/Crypto/sae.pbi."""
from pathlib import Path
import hmac,hashlib,json,random
p=0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff; b=0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b
r=0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551
H=lambda k,m:hmac.new(k,m,hashlib.sha256).digest()
def kdf(k,label,ctx,bits):
    o=b''; i=1
    while len(o)*8<bits: o+=H(k,i.to_bytes(2,'little')+label+ctx+bits.to_bytes(2,'little')); i+=1
    return o[:bits//8]
def add(P,Q):
    if P is None: return Q
    if Q is None: return P
    if P[0]==Q[0]:
        if (P[1]+Q[1])%p==0: return None
        l=(3*P[0]*P[0]-3)*pow(2*P[1],-1,p)%p
    else: l=(Q[1]-P[1])*pow(Q[0]-P[0],-1,p)%p
    x=(l*l-P[0]-Q[0])%p; return x,(l*(P[0]-x)-P[1])%p
def mul(k,P):
    R=None
    while k:
        if k&1: R=add(R,P)
        P=add(P,P); k>>=1
    return R
B=lambda n:n.to_bytes(32,'big'); I=lambda x:int.from_bytes(x,'big')
def pwe(a1,a2,pw):
    found=None
    for c in range(1,41):
        s=H(max(a1,a2)+min(a1,a2),pw+bytes([c])); x=I(kdf(s,b'SAE Hunting and Pecking',B(p),256))
        if x>=p: continue
        v=(x**3-3*x+b)%p; y=pow(v,(p+1)//4,p)
        if y*y%p==v and found is None: found=(x,y if y&1==s[-1]&1 else p-y,c)
    return found
def commit(P,rand,mask):
    e=mul(mask,P); return B((rand+mask)%r)+B(e[0])+B((p-e[1])%p)
def keys(P,rand,own,peer):
    K=mul(rand,add(mul(I(peer[:32]),P),(I(peer[32:64]),I(peer[64:])))); s=B((I(own[:32])+I(peer[:32]))%r)
    t=kdf(H(bytes(32),B(K[0])),b'SAE KCK and PMK',s,512); return t[:32],t[32:],s[:16]
confirm=lambda kck,n,own,peer:H(kck,n.to_bytes(2,'little')+own+peer)
if __name__=='__main__':
    X=bytes.fromhex; a1,a2,pw=X('4d3f2fffe387'),X('a5d8aa958e3c'),b'mekmitasdigoat'
    rand=I(X('992465fd3daa3c60aa6565b7f62a2a7f2e12dd12f198faf4fbed89d7ff1ace94')); mask=I(X('9507a90f777a044d6a0830b91ea3d5dd70bece44e1acffb86983b5e1bf9fb322'))
    own=X('2e2c0f0db52440ad146d967114ce005ce1eab0aa2c2e5c2871b774f6c2575c65d5ad9e00829707aa36ba8b859738fc961d08243505f47c035376d7ac4bc8d7b95083bf43827d0fc31ed778dd3671fd21a46d1091d64b6f9a1e1272621325dbe1')
    peer=X('591b96f3397fb945100848e7b550543b6720d88337ee93fc49fd6df7e08b5223e71b9bb048d3873f20556953a96c91536fd8ee6ca9b4a68a148b056a909be03e83ae208f60f8ef5537858074db06687032399862999b511e0a1552a5fea317c2')
    P=pwe(a1,a2,pw); assert commit(P[:2],rand,mask)==own; k=keys(P[:2],rand,own,peer)
    assert k==(X('1e733f6d9bd53256287304338831b09a39406d121017073a5c30db36f36cb81a'),X('4e4dfab1a2dd8ac1a91790f953faaa452ae5c6873ab75b63605ba663f8a7fe59'),X('8747a600eea3f9f22475df58ca1e5498'))
    print('the standard example is reproduced; the point was found in round',P[2])
    R=random.Random(20261224); out=[]
    for n in range(6):
        A,C=[bytes(R.randrange(256) for _ in range(6)) for _ in 'ab']; q=bytes(R.randrange(33,127) for _ in range((8,63,14,9,31,20)[n])); W=pwe(A,C,q)
        ra,ma,rb,mb=[R.randrange(2,r) for _ in range(4)]; c1,c2=commit(W[:2],ra,ma),commit(W[:2],rb,mb); k1,k2=keys(W[:2],ra,c1,c2),keys(W[:2],rb,c2,c1); assert k1==k2
        out.append(dict(a=A.hex(),c=C.hex(),pw=q.hex(),rand=B(ra).hex(),mask=B(ma).hex(),own=c1.hex(),peer=c2.hex(),kck=k1[0].hex(),pmk=k1[1].hex(),pmkid=k1[2].hex(),confirm=confirm(k1[0],1,c1,c2).hex(),peerconfirm=confirm(k1[0],1,c2,c1).hex(),round=W[2]))
    out.insert(0,dict(a=a1.hex(),c=a2.hex(),pw=pw.hex(),rand=B(rand).hex(),mask=B(mask).hex(),own=own.hex(),peer=peer.hex(),kck=k[0].hex(),pmk=k[1].hex(),pmkid=k[2].hex(),confirm=confirm(k[0],1,own,peer).hex(),peerconfirm=confirm(k[0],1,peer,own).hex(),round=P[2]))
    (Path(__file__).with_name('fixtures')/'sae_vectors.json').write_text(json.dumps(out,indent=1)+'\n',encoding='utf8'); print(len(out),'cases; rounds',[c['round'] for c in out])
