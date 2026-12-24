#!/usr/bin/env python3
"""Pairs of vertex and fragment shaders for the shader compiler and for the draws of the driver.

targets are the formats of the color attachments. The vertex attributes are what the vertex shader declares; positions
come from attribute 0. `python vulkan_stage_cases.py` compiles and validates the pairs with the Vulkan SDK and stores the
modules in vulkan_stage_cases.json, so that the checks need no SDK.
"""
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile
from vulkan_image_model import Image, Sampler
from vulkan_shader_cases import view

CASES = {}
PLACE = 'layout(location=0) in vec4 at;'


def case(name, vert, frag, targets=('rgba32f',), **more):
    CASES[name] = dict(vert='#version 450\n' + PLACE + vert, frag='#version 450\n' + frag, targets=targets, **more)


OUT = 'layout(location=0) out vec4 o;'
case('one color', 'void main(){gl_Position=at;}', OUT + 'void main(){o=vec4(0.25,0.5,0.75,1.0);}', ('rgba8',))
case('smooth', 'layout(location=1) in vec4 a;layout(location=0) out vec4 v;void main(){gl_Position=at;v=a;}', 'layout(location=0) in vec4 v;' + OUT + 'void main(){o=v;}')
case('kinds of inputs', '''layout(location=1) in vec3 a;layout(location=2) in uvec4 b;layout(location=3) in ivec2 c;layout(location=4) in float d;
layout(location=0) out vec3 s;layout(location=1) flat out uvec4 f;layout(location=2) noperspective out vec2 n;layout(location=3) flat out ivec2 g;layout(location=4) centroid out float e;layout(location=2,component=2) noperspective out vec2 p;
void main(){gl_Position=at*vec4(1.0,-1.0,1.0,1.0);s=a*2.0;f=b+7u;n=a.zy;g=c.yx;e=d;p=vec2(d,a.x);}''',
     '''layout(location=0) in vec3 s;layout(location=1) flat in uvec4 f;layout(location=2) noperspective in vec2 n;layout(location=3) flat in ivec2 g;layout(location=4) centroid in float e;layout(location=2,component=2) noperspective in vec2 p;
layout(location=0) out vec4 o;layout(location=1) out uvec4 q;layout(location=2) out vec4 r;void main(){o=vec4(s,e);q=uvec4(f.xy,uint(g.x),f.w^uint(g.y));r=vec4(n,p);}''', ('rgba32f', 'rgba32ui', 'rgba32f'))
case('blocks and matrices', '''layout(push_constant) uniform P{mat4 m;vec4 tint;} pc;layout(set=0,binding=0) uniform U{mat3 normal;vec4 light[3];} u;layout(location=1) in vec3 n;layout(location=2) in vec4 c;
out V{layout(location=0) vec3 n;layout(location=1) vec4 c[2];layout(location=4) mat3x2 t;} v;struct S{vec2 a;float b;};layout(location=8) out S s;
void main(){gl_Position=pc.m*at;v.n=u.normal*n;v.c[0]=c*pc.tint;v.c[1]=u.light[gl_VertexIndex%3]+c;v.t=mat3x2(n.xy,n.yz,n.zx);s=S(c.xy,c.w);}''',
     '''layout(set=0,binding=0) uniform U{mat3 normal;vec4 light[3];} u;layout(push_constant) uniform P{layout(offset=64) vec4 tint;} pc;in V{layout(location=0) vec3 n;layout(location=1) vec4 c[2];layout(location=4) mat3x2 t;} v;struct S{vec2 a;float b;};layout(location=8) in S s;
layout(location=0) out vec4 o;layout(location=1) out vec4 q;void main(){vec4 a=vec4(0.0);for(int i=0;i<3;i++)a+=u.light[i]*max(dot(v.n,u.light[i].xyz),0.0)*v.c[i&1];o=a*pc.tint;q=vec4(v.t*vec3(s.a,s.b),v.t[2].x,s.b);}''', ('rgba32f', 'rgba32f'), push=80)
case('the pixel', 'layout(location=1) in float a;layout(location=0) out float v;void main(){gl_Position=at;v=a+float(gl_VertexIndex)+float(gl_InstanceIndex)*0.5;}',
     'layout(location=0) in float v;' + OUT + 'layout(location=1) out vec4 q;void main(){o=gl_FragCoord;q=vec4(gl_FrontFacing?1.0:2.0,dFdx(v),dFdy(v),fwidth(gl_FragCoord.x*gl_FragCoord.y));}', ('rgba32f', 'rgba32f'))
case('dropping pixels', 'layout(location=1) in vec2 a;layout(location=0) out vec2 v;void main(){gl_Position=at;v=a;}',
     'layout(location=0) in vec2 v;' + OUT + 'void main(){if(fract(v.x*3.0)<0.4)discard;float s=0.0;for(int i=0;i<8;i++){if(s>v.y+2.0)break;s+=0.75;}if(s>5.0)discard;o=vec4(v,s,1.0);}')
case('its own depth', 'layout(location=1) in vec2 a;layout(location=0) out vec2 v;void main(){gl_Position=at;v=a;}',
     'layout(location=0) in vec2 v;' + OUT + 'void main(){gl_FragDepth=clamp(v.x*0.25+0.5,0.0,1.0);o=vec4(v,gl_FragCoord.z,1.0);}', depth=True)
case('coverage', 'layout(location=1) in vec2 a;layout(location=0) out vec2 v;void main(){gl_Position=at;v=a;}',
     'layout(location=0) in vec2 v;' + OUT + 'void main(){gl_SampleMask[0]=v.x>0.0?gl_SampleMaskIn[0]:0;o=vec4(v,float(gl_SampleMaskIn[0]),1.0);}')
case('textures', '''layout(location=1) in vec2 a;layout(location=0) out vec2 v;layout(location=1) out vec4 c;layout(set=0,binding=0) uniform sampler2D t;
void main(){gl_Position=at;v=a*0.5;c=textureLod(t,a,1.0)+texelFetch(t,ivec2(gl_VertexIndex&7,3),0);}''',
     '''layout(location=0) in vec2 v;layout(location=1) in vec4 c;layout(set=0,binding=0) uniform sampler2D t;layout(set=1,binding=2) uniform samplerCube k;layout(set=1,binding=0) uniform sampler3D d;
layout(location=0) out vec4 o;layout(location=1) out vec4 q;layout(location=2) out vec4 r;void main(){o=texture(t,v);q=texture(t,v*1.5,-1.0)+c;r=vec4(texture(k,vec3(v,0.7)).xy,texture(d,vec3(v,0.25)).x,textureLod(t,v,0.5).z);}''',
     ('rgba32f', 'rgba32f', 'rgba32f'), absolute=3e-2,
     images={(0, 0): view('2d', 'rgba8', (64, 64), dict(mag='l', min='l', mip='l', wrap='rrr'), levels=7), (1, 2): view('cube', 'rgba8', (16, 16), dict(mag='l', min='l', mip='l', wrap='eee'), levels=5),
             (1, 0): view('3d', 'rgba8', (16, 16, 16), dict(mag='l', min='l', mip='l', wrap='mmm'), levels=5)})
case('memory', '''layout(location=1) in uint k;layout(std430,set=0,binding=0) readonly buffer B{vec4 a[8];float b[];} b;layout(location=0) out vec4 v;layout(location=1) flat out uint w;
void main(){gl_Position=at;v=b.a[k&7u]+vec4(b.b[k%16u]);w=k;}''',
     '''layout(std430,set=0,binding=0) readonly buffer B{vec4 a[8];float b[];} b;layout(location=0) in vec4 v;layout(location=1) flat in uint w;''' + OUT + '''vec4 pick(uint i){if((i&1u)==0u)return b.a[(i>>1)&7u];return vec4(b.b[i%16u],float(i&15u),0.0,1.0);}
void main(){vec4 s=v;for(uint i=0u;i<(w&3u)+2u;i++)s+=pick(w+i)*0.125;o=s;}''', extra=(0, 0))
case('many numbers', 'layout(location=1) in vec4 a;layout(location=0) out vec4 v[12];void main(){gl_Position=at;for(int i=0;i<12;i++)v[i]=a*float(i+1)+vec4(float(i));}',
     'layout(location=0) in vec4 v[12];' + OUT + 'layout(location=1) out vec4 q;void main(){vec4 s=vec4(0.0),p=vec4(1.0);for(int i=0;i<12;i++){s+=v[i];p=p*0.5+v[11-i].wzyx;}o=s;q=p;}', ('rgba32f', 'rgba32f'))
case('small formats', 'layout(location=1) in vec4 a;layout(location=0) out vec4 v;void main(){gl_Position=at;v=a*0.25+0.5;}',
     'layout(location=0) in vec4 v;layout(location=0) out vec4 a;layout(location=1) out vec2 b;layout(location=2) out uvec4 c;layout(location=3) out vec4 d;void main(){a=v;b=v.xy;c=uvec4(clamp(v,0.0,1.0)*200.0);d=v.wzyx;}',
     ('bgra8', 'rg16f', 'rgba8ui', 'rgba16f'))
case('nothing out', 'void main(){gl_Position=at;}', 'void main(){}', ())
case('one lookup', 'void main(){gl_Position=at;}', 'layout(set=0,binding=0) uniform sampler2D t;' + OUT + 'void main(){o=texture(t,gl_FragCoord.xy/256.0);}', ('rgba8',), images={(0, 0): view('2d', 'rgba8', (16, 16, 1), dict(mag='l', min='l'))})
# The driver's own clear, with a position of its own instead of the strip it draws.
case('a clear', 'layout(push_constant) uniform P{vec4 color;float depth;} p;void main(){gl_Position=vec4(at.xy,p.depth*at.w*0.1,at.w);}', 'layout(push_constant) uniform P{vec4 color;} p;' + OUT + 'void main(){o=p.color;}', ('rgba16f',), push=20)
case('a clear of words', 'layout(push_constant) uniform P{vec4 color;float depth;} p;void main(){gl_Position=vec4(at.xy,p.depth*at.w*0.1,at.w);}', 'layout(push_constant) uniform P{uvec4 color;} p;layout(location=0) out uvec4 o;void main(){o=p.color;}', ('rgba32ui',), push=20)


def build():
    sdk = Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin'; out = {}
    with tempfile.TemporaryDirectory(prefix='anvil-stage-cases-') as tmp:
        for name, c in CASES.items():
            for part in ('vert', 'frag'):
                src, spv = Path(tmp) / ('a.' + part), Path(tmp) / 'a.spv'; src.write_text(c[part])
                r = subprocess.run([str(sdk / 'glslangValidator'), '-V', '--target-env', 'vulkan1.0', '-o', str(spv), str(src)], capture_output=True, text=True); assert r.returncode == 0, (name, part, r.stdout)
                r = subprocess.run([str(sdk / 'spirv-val'), '--target-env', 'vulkan1.0', str(spv)], capture_output=True, text=True); assert r.returncode == 0, (name, part, r.stdout + r.stderr)
                out[name + '.' + part] = base64.b64encode(spv.read_bytes()).decode()
    Path(__file__).with_suffix('.json').write_text(json.dumps(out, indent=0) + '\n'); print('%d pairs, %d bytes' % (len(CASES), sum(len(base64.b64decode(x)) for x in out.values())))


if __name__ == '__main__':
    build()
