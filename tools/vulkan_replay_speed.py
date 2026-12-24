"""How long the board takes for some plain work, by its own clock: nothing to pass or fail, numbers to compare."""
import os
import struct
import vulkan_replay_newer as N
from vulkan_replay import At

NAMES = []; W, H = 1280, 720; ONLY = os.environ.get('ONLY', '')


def record(vk):
    from vulkan_replay_newer import Bench, HEAD, FULL, pack
    NAMES.clear(); b = Bench(vk); vk.scene(0); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=2, queryCount=64)); vk.vkResetQueryPool(vk.device, q, 0, 64); i, _ = vk.image(37, W, H, 0x13); t, _ = vk.image(37, 256, 256, 6); cv = vk.view(i, 37); tv = vk.view(t, 37); s = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo', magFilter=1, minFilter=1))
    vk.begin(); b.barrier((i, 1, 0, 1), (t, 1, 0, 1)); b.fill(t, 256, 256, bytes(range(256)) * 1024)

    def timed(name, work):
        if ONLY not in name: return
        k = len(NAMES); NAMES.append(name); vk.vkCmdWriteTimestamp2(vk.cmd, N.ALL, q, 2 * k); work(); b.barrier(); vk.vkCmdWriteTimestamp2(vk.cmd, N.ALL, q, 2 * k + 1)

    def screen(name, body, head='', binds=(), draws=1):
        binds = list(binds); sl = b.set_layout(binds, 16); layout = b.layout([sl]); dset = b.sets(sl, binds)[0] if binds else None
        if binds: b.write(dset, binds)
        p = b.pipeline(FULL, HEAD + head + 'layout(location=0) out vec4 o;void main(){vec2 p=gl_FragCoord.xy;%s}' % body, W, H, (37,), layout)

        def work():
            b.begin_rendering(W, H, [b.attachment(cv, 1)]); vk.vkCmdBindPipeline(vk.cmd, 0, p)
            if binds: vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [dset], 0, None)
            vk.vkCmdDraw(vk.cmd, 3, draws, 0, 0); vk.vkCmdEndRendering(vk.cmd)
        timed(name, work)
    screen('a full screen of one color', 'o=vec4(0.5);'); screen('eight times', 'o=vec4(0.5);', draws=8); screen('arithmetic', 'for(int k=0;k<8;k++)p=sin(p.yx*0.7+vec2(k,0.3));o=vec4(p,0,1);')
    look = 'layout(binding=0) uniform sampler2D t;'; tex = [(0, 1, (s, tv))]
    screen('one smooth lookup', 'o=texture(t,p/256.0);', look, tex); screen('eight smooth lookups', 'o=vec4(0);for(int k=0;k<8;k++)o+=texture(t,p/256.0+vec2(k)*0.01);o*=0.125;', look, tex); screen('eight, each from the one before', 'o=vec4(p/256.0,0,1);for(int k=0;k<8;k++)o=texture(t,o.xy+0.1);', look, tex)
    data = b.room(1 << 20)

    def compute(name, body, groups):
        p, layout, dset = b.compute(HEAD + 'layout(local_size_x=16) in;layout(std430,binding=0) buffer B{uint v[];};void main(){uint k=gl_GlobalInvocationID.x;%s}' % body, [(0, 7, (data, 1 << 20))], None)
        def work(): vk.vkCmdBindPipeline(vk.cmd, 1, p); vk.vkCmdBindDescriptorSets(vk.cmd, 1, layout, 0, 1, [dset], 0, None); vk.vkCmdDispatch(vk.cmd, groups, 1, 1)
        timed(name, work)
    compute('fill a megabyte', 'v[k]=k*7u;', 16384); compute('read four words, store one', 'v[k]=v[(k+1u)&262143u]+v[(k+99u)&262143u]+v[(k+500u)&262143u]+v[(k+9000u)&262143u];', 16384)
    compute('a chain of 64 loads', 'uint a=k;for(uint j=0u;j<64u;j++)a=v[(a*5u+j)&262143u]&262143u;v[k]=a;', 1024); compute('a thousand multiplications', 'uint a=k;for(uint j=0u;j<1000u;j++)a=a*1664525u+j;v[k]=a;', 1024)
    vk.submit(); r = vk.room(64 * 8); vk.vkGetQueryPoolResults(vk.device, q, 0, 2 * len(NAMES), 512, At(r), 8, 1); vk.keep(r, 16 * len(NAMES), 0)


def judge(got):
    from vulkan_replay import Replay
    record(Replay()); t = struct.unpack('<%dQ' % (2 * len(NAMES)), got[0])
    for k, name in enumerate(NAMES): print('  %8d us  %s' % (t[2 * k + 1] - t[2 * k], name))
    return []
