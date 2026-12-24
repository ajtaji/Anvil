"""Judge the report build_sae_cpu.py's program left: the board's count, and the start it made with its own numbers."""
import json,struct
from pathlib import Path
import gen_sae_vectors as g

def check(raw):
 magic,checks,faults,first,begin,keys=struct.unpack_from('<6q',raw)
 assert magic==0x31454153,hex(magic)
 assert faults==0,('wrong',faults,'of',checks,'first',first)
 c=json.loads((Path(__file__).with_name('fixtures')/'sae_vectors.json').read_text(encoding='utf8'))[0]
 a,b,pw,peer=(bytes.fromhex(c[n]) for n in ('a','c','pw','peer'));own,rand,pmk=raw[256:352],g.I(raw[352:384]),raw[384:416]
 P=g.pwe(a,b,pw)[:2];assert own==g.commit(P,rand,(g.I(own[:32])-rand)%g.r),'the board\'s own commit'
 assert pmk==g.keys(P,rand,own,peer)[1],'the key of the board\'s own commit'
 return dict(passed=checks+2,begin_us=begin,keys_us=keys)
