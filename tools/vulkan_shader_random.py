"""Random shaders for vulkan_shader_v3d_check.py --random and, as fragment shaders, for vulkan_stage_check.py --random: loops, branches and switches in each other, some decided
the same way for all lanes, with values from all of them alive behind, shared memory changed on the way and early returns.
Needs the Vulkan SDK's glslangValidator and spirv-val.
"""
from concurrent.futures import ThreadPoolExecutor
import random
import tempfile
from vulkan_shader_cases import case, module


class Shader:
    def __init__(self, r, size, pixels=False):
        self.r, self.names, self.loops, self.left, self.pixels = r, 0, 0, size, pixels

    def same(self, counters):                                      # something all lanes agree on
        r = self.r; return r.choice(['pc.p[%d]' % r.randrange(8), '%du' % r.randrange(1, 40)] + [k for k in counters] * 2)

    def own(self, counters):
        r = self.r; return r.choice(['x[%d]' % r.randrange(4), 'U(%d)' % r.randrange(16), 'id', 'x[%d]' % r.randrange(4)] + counters)

    def value(self, counters, same=False):
        r = self.r; f = self.same if same else self.own; a, b = f(counters), f(counters)
        return '(%s%s%s)' % (a, r.choice('+*^-|&'), b) if r.random() < .7 else a

    def condition(self, counters, same):
        r = self.r; return '((%s>>%du)&%du)%s%du' % (self.value(counters, same), r.randrange(12), r.choice((1, 3, 7)), r.choice(('==', '!=', '<', '>=')), r.randrange(4))

    def loop(self, depth, counters, same):
        r = self.r; self.loops += 1; self.names += 1; v = 'k%d' % self.names
        limit = '%du' % r.randrange(1, 6) if same and r.random() < .5 else '(%s&3u)+1u' % (self.same if same else self.own)(counters)
        kind = r.random(); body = self.block(depth + 1, counters + [v], not .6 <= kind < .8); self.loops -= 1
        if kind < .6: return 'for(uint %s=0u;%s<%s;%s++){%s}' % (v, v, limit, v, body)
        if kind < .8: return '{uint %s=0u;do{%s%s++;}while(%s<%s);}' % (v, body, v, v, limit)
        return '{uint %s=0u;while(true){if(%s>=%s)break;%s++;%s}}' % (v, v, limit, v, body)

    def block(self, depth, counters, inside):
        r = self.r; out = []
        for _ in range(r.randrange(1, 4)):
            self.left -= 1; k = r.random() if depth < 4 and self.left > 0 else 0; same = r.random() < .6
            inner = lambda loop=inside: self.block(depth + 1, counters, loop)
            if k < .38: out.append('x[%d]%s=%s;' % (r.randrange(4), r.choice(('', '+', '^')), self.value(counters, r.random() < .3)))
            elif k < .45 and self.pixels: out.append('if(%s)discard;' % self.condition(counters, same))
            elif k < .45: out.append('w[(id&15u)*4u+%du]+=%s;' % (r.randrange(4), self.value(counters)))
            elif k < .5: out.append('x[%d]=t[x[%d]&7u]+x[1];t[%s&7u]=x[2];' % (r.randrange(4), r.randrange(4), self.own(counters)))
            elif k < .72: out.append('if(%s){%s}' % (self.condition(counters, same), inner()) + ('else{%s}' % inner() if r.random() < .5 else ''))
            elif k < .9 and self.loops < 4: out.append(self.loop(depth, counters, same))
            elif k < .95: out.append('switch(%s&3u){case 0u:%scase 1u:%sbreak;case 2u:%sbreak;default:%s}' % ((self.same if same else self.own)(counters), *(inner(False) for _ in range(4))))
            elif inside: out.append('if(%s)%s;' % (self.condition(counters, same), r.choice(('break', 'continue'))))
            else: out.append('x[0]+=1u;')
        return ''.join(out)


def programs(count, seed, size=26):
    """Adds count shaders to CASES; {name: module}."""
    names = ['random %d %d' % (seed, n) for n in range(count)]
    for name in names:
        r = random.Random(name); g = Shader(r, size)
        body = 'for(uint q=0u;q<4u;q++)w[(id&15u)*4u+q]=0u;uint x[4]=uint[4](U(0),U(1),pc.p[9],U(2));uint t[8];for(uint q=0u;q<8u;q++)t[q]=U(3u+q);' + g.block(0, [], False)
        if r.random() < .3: body += 'if(%s){for(uint q=0u;q<4u;q++)O(q,x[q]);return;}' % g.condition([], r.random() < .5) + g.block(1, [], False)
        body += 'for(uint q=0u;q<4u;q++)O(4u+q,x[q]);for(uint q=0u;q<8u;q++)O(8u+q,t[q]);for(uint q=0u;q<4u;q++)O(16u+q,w[(id&15u)*4u+q]);'
        case(name, body, outside='layout(push_constant) uniform Pc{uint p[16];} pc;shared uint w[64];', push=64)
    return build(module, names)


def build(make, jobs):
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor() as pool:
        return dict(zip(jobs, pool.map(lambda job: make(*(job if isinstance(job, tuple) else (job,)), tmp), jobs)))


def pairs(count, seed, size=26):
    """The same as fragment shaders, with a vertex shader for each; {(name, stage): module}."""
    import vulkan_stage_cases as S
    names = ['random %d %d' % (seed, n) for n in range(count)]
    for name in names:
        r = random.Random('pixels ' + name); body = Shader(r, size, True).block(0, [], False)
        S.case(name, 'layout(location=1) in uvec4 a;layout(location=0) flat out uvec4 v;void main(){gl_Position=at;v=a;}',
               '''layout(location=0) flat in uvec4 v;layout(push_constant) uniform Pc{uint p[16];} pc;layout(location=0) out uvec4 a;layout(location=1) out uvec4 b;layout(location=2) out uvec4 c;
uint id=uint(gl_FragCoord.x)+uint(gl_FragCoord.y)*3u;uint U(uint k){return (v[k&3u]^(id*0x9E3779B1u))*(k*2u+0x10001u);}
void main(){uint x[4]=uint[4](U(0),U(1),pc.p[9],U(2));uint t[8];for(uint q=0u;q<8u;q++)t[q]=U(3u+q);%sa=uvec4(x[0],x[1],x[2],x[3]);b=uvec4(t[0],t[1],t[2],t[3]);c=uvec4(t[4],t[5],t[6],t[7]);}''' % body,
               ('rgba32ui',) * 3, push=64)
    return build(S.module, [(name, part) for name in names for part in ('vert', 'frag')])
