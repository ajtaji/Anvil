#!/usr/bin/env python3
"""Compute shaders that between them use everything the shader compiler knows.

Buffer 0 holds random words, buffer 1 takes whole numbers (compared exactly), buffer 2 floats (compared within the
case's tolerance). `loose` names a buffer whose contents are open, as after writes beyond its end. `python vulkan_shader_cases.py` compiles them with the Vulkan SDK's glslangValidator, validates
them and stores the modules in vulkan_shader_cases.json, so the check needs no SDK.
"""
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile
from vulkan_image_model import Image, Sampler, random_texels

HEAD = '''#version 450
layout(local_size_x=16) in;
layout(std430,binding=0) buffer In { uint i[]; };
layout(std430,binding=1) buffer Out { uint o[]; };
layout(std430,binding=2) buffer OutF { float f[]; };
uint id = gl_GlobalInvocationID.x;
uint U(uint k) { return i[(id*16u+k)&255u]; }
int I(uint k) { return int(U(k)); }
float X(uint k) { return float(int(U(k))>>12)*(1.0/8192.0); }     // -64..64, exact
float P(uint k) { return float(U(k)>>12)*(1.0/8192.0)+0.001; }    // 0..128
#define N 32u
#define O(k,v) o[id*N+(k)]=uint(v)
#define G(k,v) f[id*N+(k)]=(v)
'''

CASES = {}


def case(name, body, tolerance=2e-6, outside='', head=HEAD, groups=(1, 1, 1), **more):
    CASES[name] = dict(source=head + outside + '\nvoid main() {\n' + body + '\n}\n', tolerance=tolerance, groups=groups, **more)


case('integers', '''uint a=U(0),b=U(1); int c=I(2),d=I(3);
O(0,a+b);O(1,a-b);O(2,a*b);O(3,a&b);O(4,a|b);O(5,a^b);O(6,~a);O(7,a<<(b&31u));O(8,a>>(b&31u));O(9,c>>(d&31));
O(10,min(a,b));O(11,max(a,b));O(12,min(c,d));O(13,max(c,d));O(14,-c);O(15,abs(c));O(16,sign(c));O(17,clamp(c,-1000000,1000000));
O(18,a<b?7u:9u);O(19,a>=b?1u:0u);O(20,c<d?1u:0u);O(21,c>=d?3u:4u);O(22,a==b?1u:2u);O(23,c!=d?1u:2u);O(24,clamp(a,1000u,0x7fffffffu));''')
case('division', '''uint a=U(0),b=U(1)>>(U(2)&31u); int c=I(3),d=I(4)>>(U(5)&31u); if(b==0u)b=1u; if(d==0)d=1;
O(0,a/b);O(1,a%b);O(2,c/d);O(3,c-(c/d)*d);O(4,a/7u);O(5,a%10u);O(6,a/16u);O(7,a%64u);O(8,c/3);O(9,a/1u);O(10,0xffffffffu/b);O(11,b/a);
O(12,a/3000000000u);O(13,a%0x80000001u);O(14,uint(id)/3u);O(15,uint(id)%3u);int e=c%int((U(6)&1023u)+1u);O(16,e);O(17,(a>>4)/(b|1u));''')
case('wide products', '''uint a=U(0),b=U(1),h,l,cr; int c=I(2),d=I(3),hs,ls;
umulExtended(a,b,h,l);O(0,h);O(1,l);imulExtended(c,d,hs,ls);O(2,hs);O(3,ls);
O(4,uaddCarry(a,b,cr));O(5,cr);O(6,usubBorrow(a,b,cr));O(7,cr);uvec2 ac; uvec2 s=uaddCarry(uvec2(a,b),uvec2(b,b),ac);O(8,s.x);O(9,s.y);O(10,ac.x);O(11,ac.y);''')
case('bits', '''uint a=U(0),b=U(1); int c=I(2); uint sh=U(3)&31u, n=U(4)&31u; int off=int(sh), cnt=int(min(n,32u-sh));
O(0,bitfieldExtract(a,off,cnt));O(1,bitfieldExtract(c,off,cnt));O(2,bitfieldInsert(a,b,off,cnt));O(3,bitfieldReverse(a));O(4,bitCount(a));
O(5,findLSB(a));O(6,findMSB(a));O(7,findMSB(c));O(8,findLSB(a<<sh));O(9,findMSB(a>>sh));O(10,findLSB(0u*a));O(11,findMSB(0u*a));O(12,findMSB(-1-0*c));
O(13,bitfieldExtract(a,0,32));O(14,bitfieldInsert(a,b,0,32));O(15,bitfieldExtract(c,5,0));O(16,bitfieldExtract(c,0,32));O(17,bitfieldInsert(a,b,31,1));''')
case('floats', '''float a=X(0),b=X(1),c=X(2);
G(0,a+b);G(1,a-b);G(2,a*b);G(3,a/b);G(4,-a);G(5,abs(a));G(6,sign(a));G(7,floor(a));G(8,ceil(a));G(9,trunc(a));G(10,roundEven(a));G(11,fract(a));
G(12,mod(a,b));G(13,min(a,b));G(14,max(a,b));G(15,clamp(a,-1.0,1.0));G(16,mix(a,b,0.25));G(17,step(a,b));G(18,smoothstep(-10.0,20.0,a));G(19,fma(a,b,c));
O(20,a<b?1u:0u);O(21,a<=b?1u:0u);O(22,a>b?1u:0u);O(23,a>=b?1u:0u);O(24,a==b?1u:0u);O(25,a!=b?1u:0u);O(26,int(a));O(27,uint(abs(a)));G(28,float(I(3)));G(29,float(U(3)));
G(30,roundEven(float(I(4)&15)*0.5));O(31,floatBitsToUint(a));''', 1e-5)
case('not a number', '''float z=float(U(0)&0u), n=z/z, p=1.0/z, m=-1.0/z, a=X(1);
O(0,isnan(n)?1u:0u);O(1,isinf(p)?1u:0u);O(2,isinf(m)?1u:0u);O(3,isnan(a)?1u:0u);O(4,isinf(a)?1u:0u);O(5,n<a?1u:0u);O(6,n>=a?1u:0u);O(7,n==n?1u:0u);O(8,n!=n?1u:0u);
O(9,!(n<a)?1u:0u);O(10,!(a>n)?1u:0u);O(11,p>a?1u:0u);O(12,m<a?1u:0u);O(13,p==p?1u:0u);O(14,isnan(p-p)?1u:0u);''', specials=True)
case('functions', '''float a=X(0)*0.125, p=P(1), u=a*(1.0/8.0);
G(0,sin(a));G(1,cos(a));G(2,tan(u));G(3,asin(u));G(4,acos(u));G(5,atan(a));G(6,atan(X(2),X(3)));G(7,sinh(a));G(8,cosh(a));G(9,tanh(a));
G(10,asinh(a));G(11,acosh(1.0+p));G(12,atanh(u*0.9));G(13,pow(p,u));G(14,exp(a));G(15,log(p));G(16,exp2(a));G(17,log2(p));G(18,sqrt(p));G(19,inversesqrt(p));
G(20,radians(a));G(21,degrees(a));G(22,atan(0.0,-1.0-p));G(23,atan(p,0.0));G(24,atan(-p,-0.0*p));G(25,sin(X(4)*8.0));G(26,atan(1.0/a));G(27,atan(-p,p));G(28,sqrt(0.0*p));G(29,atan(0.0*p,0.0*p));''', 3e-4, absolute=1e-3)
case('splitting', '''float a=X(0),w; float r=modf(a,w); int e; float s=frexp(P(1),e); G(0,r);G(1,w);G(2,s);O(3,e);G(4,ldexp(a,int(U(2)&15u)-8));
vec2 v=vec2(X(3),X(4)); ivec2 ee; vec2 q=frexp(v,ee); G(5,q.x);G(6,q.y);O(7,ee.x);O(8,ee.y);G(9,ldexp(1.5,-100));G(10,ldexp(1.0,120));q=modf(v,v);G(11,q.x);G(12,v.y);int z;G(13,frexp(0.0*a,z));O(14,z);''', 1e-6)
case('packing', '''vec4 v=vec4(X(0),X(1),X(2),X(3))*(1.0/48.0); vec2 w=v.xy; uint a=U(4);
O(0,packUnorm4x8(v));O(1,packSnorm4x8(v));O(2,packUnorm2x16(w));O(3,packSnorm2x16(w));O(4,packHalf2x16(vec2(X(5),X(6))));
vec4 r=unpackUnorm4x8(a);G(5,r.x);G(6,r.w);r=unpackSnorm4x8(a);G(7,r.y);G(8,r.z);vec2 t=unpackUnorm2x16(a);G(9,t.x);G(10,t.y);t=unpackSnorm2x16(a);G(11,t.x);G(12,t.y);
t=unpackHalf2x16(packHalf2x16(vec2(X(5),X(6))));G(13,t.x);G(14,t.y);O(15,packSnorm4x8(vec4(-1.0)));t=unpackSnorm2x16(0x80008000u);G(16,t.x);''', 1e-6)
case('vectors', '''vec3 a=vec3(X(0),X(1),X(2)),b=vec3(X(3),X(4),X(5)); vec4 v=vec4(a.zyx,1.0);
G(0,dot(a,b));G(1,length(a));G(2,distance(a,b));vec3 c=cross(a,b);G(3,c.x);G(4,c.y);G(5,c.z);c=normalize(a);G(6,c.x);G(7,c.z);
c=reflect(a,normalize(b));G(8,c.x);G(9,c.y);c=refract(normalize(a),normalize(b),0.5);G(10,c.x);G(11,c.z);c=faceforward(a,b,a);G(12,c.y);
v.xz=v.wy;G(13,v.x);G(14,v.y);G(15,v.z);G(16,v.w);v[U(6)&3u]=9.0;G(17,v.x);G(18,v.y);G(19,v.z);G(20,v[U(7)&3u]);
bvec3 q=lessThan(a,b);O(21,any(q)?1u:0u);O(22,all(q)?1u:0u);O(23,uint(q.x)+2u*uint(q.y));c=mix(a,b,q);G(24,c.x);G(25,c.y);uvec3 g=uvec3(U(8),U(9),U(10))>>uvec3(1,2,3);O(26,g.x);O(27,g.y^g.z);O(28,all(equal(g,g))?5u:6u);
G(29,length(X(0)));G(30,normalize(X(1)));''', 2e-4, absolute=2e-4)
case('matrices', '''mat3 m=mat3(X(0),X(1),X(2),X(3),X(4),X(5),X(6),X(7),X(8))*0.125; vec3 v=vec3(X(9),X(10),X(11)); mat2x3 n=mat2x3(m[0],v); mat4 q=mat4(m); q[3]=vec4(v,2.0);
vec3 r=m*v;G(0,r.x);G(1,r.y);G(2,r.z);r=v*m;G(3,r.x);G(4,r.z);mat3 t=transpose(m);G(5,t[1][0]);G(6,t[2][1]);t=m*t;G(7,t[0][0]);G(8,t[2][1]);
G(9,determinant(m));G(10,determinant(mat2(m)));G(11,determinant(q));vec2 w=v*n;G(12,w.x);G(13,w.y);r=n*w;G(14,r.y);t=outerProduct(v,r);G(15,t[1][2]);
mat3 k=m+m*2.0-mat3(1.0);G(16,k[0][0]);G(17,k[1][2]);k=matrixCompMult(m,m);G(18,k[2][0]);m[U(12)%3u][1]=5.0;G(19,m[0][1]+m[1][1]);G(20,m[U(13)%3u].x);''', 1e-3, absolute=1e-2)
case('inverse', '''mat2 a=mat2(X(0),X(1),X(2),X(3))*0.0625+mat2(9.0); mat3 b=mat3(X(4),X(5),X(6),X(7),X(8),X(9),X(10),X(11),X(12))*0.0625+mat3(11.0);
mat4 c=mat4(X(0),X(1),X(2),X(3),X(4),X(5),X(6),X(7),X(8),X(9),X(10),X(11),X(12),X(13),X(14),X(15))*0.0625+mat4(17.0);
a=inverse(a);b=inverse(b);c=inverse(c);for(int k=0;k<4;k++)G(k,a[k>>1][k&1]);for(int k=0;k<9;k++)G(4+k,b[k/3][k%3]);for(int k=0;k<16;k++)G(13+k,c[k/4][k%4]);''', 1e-3, absolute=1e-4)
case('branches', '''uint r=1u,a=U(0); if((a&1u)!=0u)r+=2u;else r*=5u; if((a&2u)!=0u){r+=7u;if((a&4u)!=0u)r^=3u;else{r+=11u;}}
switch(a>>4&7u){case 0u:r+=100u;break;case 1u:r+=200u;case 2u:r+=300u;break;case 5u:case 6u:r*=3u;break;default:r-=1u;}
O(0,r);uint s=(a&8u)!=0u?r:(a&16u)!=0u?r+1u:r+2u;O(1,s);bool q=(a&32u)!=0u&&(a&64u)!=0u||(a&128u)!=0u;O(2,q?1u:0u);''')
case('loops', '''uint n=U(0)&15u,s=0u,k; for(k=0u;k<n;k++)s+=k*k;O(0,s);O(1,k); s=0u;k=0u; while(true){k++;if(k>20u)break;if((k&1u)!=0u)continue;if(k==(U(1)&31u))break;s+=k;}O(2,s);O(3,k);
s=0u;do{s+=3u;}while(s<(U(2)&63u));O(4,s); uint t=0u;for(uint x=0u;x<(U(3)&7u);x++)for(uint y=0u;y<(U(4)&7u);y++){if(((x+y)&3u)==3u)continue;if(y>5u)break;t+=x*8u+y;}O(5,t);
uint a=U(5),steps=0u;a=(a&255u)+1u;while(a!=1u&&steps<200u){a=(a&1u)!=0u?a*3u+1u:a>>1;steps++;}O(6,steps);O(7,a);
uint p=1u,q=2u;for(k=0u;k<n;k++){uint z=p;p=q;q=z+q;}O(8,p);O(9,q);for(k=0u;k<8u;k++){if(k==(U(6)&7u)){O(10,k);break;}O(11,k);}''')
case('leaving loops', '''uint v,w,k;for(k=0u;;k++){v=U(k)*3u+k;w=v^U(k+20u);if((v&7u)==3u||k>9u)break;}O(0,v);O(1,w);O(2,k);
float q=0.0;for(int n=0;n<6;n++){float t=X(uint(n)+40u);for(int m=0;m<4;m++){float z=t*float(m)+q;if(z>40.0){q=z*0.5;break;}q+=z*0.125;}if(q<-30.0)break;q=q+t;}G(3,q);
uint a=U(1),b=U(2),r;if((a&1u)!=0u)r=(a*b)>>3;else r=(a*b)^b;if((b&1u)!=0u)r+=a%77u;else if((b&2u)!=0u)r-=a%77u;O(4,r);''', 1e-5)
case('calls', '''uint a=U(0);O(0,twice(a));O(1,pick(a,U(1)));uint x=5u;bump(x,a);O(2,x);O(3,search(U(2)&15u));O(4,deep(a));V v;fill(v,X(3));G(5,v.p.y);G(6,v.q[2]);O(7,v.n);O(8,twice(twice(3u))+search(4u));''', outside='''
struct V { vec2 p; float q[3]; uint n; };
uint twice(uint x){return x*2u;} uint pick(uint a,uint b){if(a<b)return b-a;if(a==b)return 0u;return a-b;} void bump(inout uint x,uint y){x+=y&7u;if(x>8u){x=8u;return;}x++;}
uint search(uint k){for(uint n=0u;n<16u;n++){if(n*3u>=k)return n;if(n==13u)return 99u;}return 77u;} uint deep(uint a){uint r=pick(a,7u);return twice(r)+search(r&7u);}
void fill(out V v,float x){v.p=vec2(x,x*2.0);for(int k=0;k<3;k++)v.q[k]=x+float(k);v.n=uint(v.q.length());}''')
case('arrays', '''uint t[8];for(uint k=0u;k<8u;k++)t[k]=U(k);uint s=0u;for(uint k=0u;k<8u;k++)s=s*31u+t[(k*5u+U(8))&7u];O(0,s);t[U(9)&7u]=1u;O(1,t[U(10)&7u]);
const uint c[5]=uint[5](3u,1u,4u,1u,5u);O(2,c[U(11)%5u]);vec2 m[2][3];for(int a=0;a<2;a++)for(int b=0;b<3;b++)m[a][b]=vec2(a,b)+X(0);G(3,m[U(12)&1u][U(13)%3u].y);
uint u[8]=t;u[0]=9u;O(4,t[0]+u[0]);O(5,u==t?1u:0u);S z[2];z[0].a=X(1);z[1].a=X(2);z[0].b[1]=3.0;z[1].b[1]=4.0;G(6,z[U(14)&1u].a+z[U(15)&1u].b[1]);''', outside='struct S { float a; float b[2]; };')
case('layouts', '''O(0,v.a);G(1,v.b.z);G(2,v.m[1].y);G(3,v.m[2][0]);G(4,v.r[1][2]);G(5,v.r[2].x);O(6,v.s[1].k);G(7,v.s[U(0)&1u].w.y);O(8,v.t[U(1)%3u]);
vec3 r=v.m*v.b;G(9,r.x);r=v.r*v.b;G(10,r.y);G(11,v.r[U(2)%3u][U(3)%3u]);G(12,v.m[U(4)%3u].z);O(13,c.x);O(14,c.z[U(5)%3u]);G(15,c.y[U(6)&1u][1]);
w.q[id].k=id*3u;w.q[id].w=v.b.xy;w.m[id&1u][U(7)&1u].y=2.5;O(16,w.q.length());O(17,o.length()+0);''', outside='''
struct E { uint k; vec2 w; };
layout(std140,binding=3) uniform Un { uint a; vec3 b; mat3 m; layout(row_major) mat3 r; E s[2]; uint t[3]; } v;
layout(push_constant) uniform Pc { uint x; layout(row_major) mat2 y; uint z[3]; } c;
layout(std430,binding=4) buffer Wr { mat2 m[2]; E q[]; } w;''', uniform=(0, 3), extra=(0, 4), push=48, tolerance=1e-5)
case('shared memory', '''uint l=gl_LocalInvocationID.x;s[l]=U(0);n=0u;top=0u;low=0;mix_=0u;barrier();O(0,s[(l+1u)&15u]);O(1,s[(l*7u+3u)&15u]);barrier();
O(2,atomicAdd(n,1u)<16u?1u:0u);atomicMax(top,U(1));atomicMin(low,int(U(1)));atomicXor(mix_,U(2));barrier();O(3,n);O(4,top);O(5,low);O(6,mix_);t[l].b=vec2(X(3),X(4));barrier();G(7,t[15u-l].b.y);''',
     outside='shared uint s[16];shared uint n,top,mix_;shared int low;struct T{uint a;vec2 b;};shared T t[16];')
case('atomics', '''O(0,atomicAdd(a.c[0],1u)&0u);atomicOr(a.c[1],1u<<id);atomicAnd(a.c[2],~(1u<<id));atomicMax(a.c[3],U(0));atomicMin(a.d,I(1));atomicXor(a.c[4],U(2));
uint e=atomicCompSwap(a.c[8u+id],0u,id+1u);O(1,e);O(2,atomicExchange(a.c[24u+id],U(3)));if((id&1u)!=0u)atomicAdd(a.c[5],id);''',
     outside='layout(std430,binding=3) buffer At { int d; uint c[64]; } a;', extra=(0, 3))
case('compare and swap', '''uint k=id&3u;O(0,atomicCompSwap(a.c[id],i[id],77u));O(1,a.c[id]);for(;;){uint v=a.c[32u+k];if(atomicCompSwap(a.c[32u+k],v,v+id)==v)break;}''',
     outside='layout(std430,binding=3) buffer At { uint c[64]; } a;', extra=(0, 3), same=True)
case('buffer arrays', '''O(0,b[0].x[id]);O(1,b[1].x[id]);O(2,b[2].y);b[1].x[32u+id]=id;O(3,b[U(0)*0u+gl_WorkGroupID.x+1u].x[3]);''',
     outside='layout(std430,binding=3) buffer Ar { uint y; uint x[]; } b[3];', array=(0, 3, 3))
case('beyond the end', '''uint k=U(0)|0x1000u;uint v=a.x[k];int n=-1-int(U(1)&0xffffu);v^=a.x[n];vec4 q=a2.v[k];uint z=uint(q.x!=q.x);O(0,v|z);w.x[k]=id;w.x[n]=id;w2.v[k]=vec4(1.0);atomicAdd(w.x[k+1u],1u);O(1,3u);''',
     outside='layout(std430,binding=3) buffer Ar { uint x[]; } a;layout(std430,binding=3) buffer Av { vec4 v[]; } a2;layout(std430,binding=4) buffer Wr { uint x[]; } w;layout(std430,binding=4) buffer Wv { vec4 v[]; } w2;',
     uniform=(0, 3), extra=(0, 4))
case('specialization', '''O(0,A);O(1,B);O(2,C);O(3,D?1u:0u);uint t[A];for(uint k=0u;k<A;k++)t[k]=k;O(4,t[A-1]);G(5,E);if(D)O(6,4u);else O(6,5u);O(7,gl_WorkGroupSize.x);O(8,min(A,3)+(D?A:1));''',
     outside='layout(constant_id=1) const int A=4;layout(constant_id=2) const uint B=7u;const uint C=B*uint(A)+3u;layout(constant_id=3) const bool D=true;layout(constant_id=4) const float E=1.5;',
     specialize={1: 6, 3: 0, 4: 0x40490FDB})
case('group ids', '''O(0,gl_WorkGroupID.x+gl_WorkGroupID.y*16u+gl_WorkGroupID.z*256u);O(1,gl_LocalInvocationIndex);O(2,gl_LocalInvocationID.x+gl_LocalInvocationID.y*16u+gl_LocalInvocationID.z*256u);
O(3,gl_GlobalInvocationID.y);O(4,gl_NumWorkGroups.x+gl_NumWorkGroups.y*8u+gl_NumWorkGroups.z*64u);O(5,gl_WorkGroupSize.y);''',
     head=HEAD.replace('local_size_x=16', 'local_size_x=3,local_size_y=5,local_size_z=2').replace('uint id = gl_GlobalInvocationID.x;',
     'uint id = gl_GlobalInvocationID.x+gl_GlobalInvocationID.y*6u+gl_GlobalInvocationID.z*60u;'), groups=(2, 2, 2))
case('running together', '''uint l=gl_LocalInvocationIndex;s[l]=U(0)^l;if(l==0u)n=0u;barrier();atomicAdd(n,s[(l+17u)%48u]);barrier();O(0,n);O(1,s[47u-l]);O(2,gl_WorkGroupID.x);''',
     head=HEAD.replace('local_size_x=16', 'local_size_x=48'), groups=(6, 1, 1), outside='shared uint s[48];shared uint n;')
case('early return', '''if((U(0)&3u)==0u)return;O(0,1u);for(uint k=0u;k<40u;k++){if(k>(U(1)&31u))return;O(1,k);}O(2,3u);''')
case('leaving a loop', '''uint k=0u,s=0u;n[id]=0u;do{o[id*N+(k&3u)]+=U(k)|1u;atomicAdd(n[id],k+1u);if((k&1u)==1u)s+=U(k)*3u;k++;}while(k<=(id&7u));O(4,k);O(5,s);O(6,n[id]);
uint m=0u;for(;;){uint j=0u;do{o[id*N+7u]+=j^m;j+=1u+(U(m)&1u);}while(j<3u+(id&1u));m++;if(m>(id>>2u))break;}O(8,m);''', outside='shared uint n[16];')
case('one way for all', '''uint a=U(0),b=U(1);for(uint k=0u;k<((pc.x>>24u)&3u)+2u;k++){if((id&1u)==(k&1u)){a+=U(k);if(U(k)>0xa0000000u)continue;a^=id;}else{a*=3u;o[id*N+9u]+=k;}b^=a>>k;}
O(0,a);O(1,b);if((pc.y>>31u)==0u){for(uint k=0u;k<(id&3u)+1u;k++)a+=U(k+4u);O(2,a);if((a&1u)==0u)return;}else if(pc.z>pc.w){a-=b;O(3,a);if((id&2u)!=0u){O(4,7u);return;}}else{b=a*b;}
switch(pc.x>>22u&3u){case 0u:a+=5u;case 1u:b+=a;break;case 2u:if(b>a)break;a=b;default:a^=9u;}O(5,a);O(6,b);uint j=0u;while(true){if(j==3u)break;j++;if((U(j)&1u)==0u)O(10u+j,U(j));}O(7,j);''',
     outside='layout(push_constant) uniform Pc{uint x,y,z,w;} pc;', push=16)
case('pressure', '''float a[12];for(int k=0;k<12;k++)a[k]=X(uint(k));vec4 p=vec4(a[0],a[1],a[2],a[3]),q=vec4(a[4],a[5],a[6],a[7]),r=vec4(a[8],a[9],a[10],a[11]);
vec4 s=p*q+r,t=q*r+p,u=r*p+q,v=s*t+u,w=t*u+s,x=u*s+t;mat4 m=mat4(s,t,u,v)*0.001,n=mat4(w,x,p,q)*0.001;mat4 z=m*n+n*m;for(int k=0;k<16;k++)G(k,z[k/4][k%4]);
vec4 y=v*w+x+s*u+t;G(16,y.x);G(17,y.y);G(18,y.z);G(19,y.w);G(20,dot(p,q)+dot(r,s)+dot(t,u)+dot(v,w));''', 1e-4, absolute=1e-2)


# --- images: a function of the random numbers gives (image, sampler) for a binding, or a list of them
def view(dim, fmt, size, sampler=None, **more):
    return lambda r: (Image(dim, fmt, size, fill=random_texels(r), **more), Sampler(**sampler) if sampler is not None else None)


OF = 'layout(binding=%d) uniform '
def bound(*names):
    return ''.join(OF % (5 + k) + n + ';' for k, n in enumerate(names))


case('texel fetch', '''ivec2 p=ivec2(I(0)&31,I(1)&15);uvec4 c=floatBitsToUint(texelFetch(a,p,0));O(0,c.x);O(1,c.y);O(2,c.z);O(3,c.w);O(4,floatBitsToUint(texelFetch(a,p>>1,1).y));O(5,floatBitsToUint(texelFetch(a,p>>3,3).z));
uvec4 d=texelFetch(b,ivec3(p&7,I(2)&3),0);O(6,d.x);O(7,d.y);O(8,d.z);O(9,d.w);ivec4 e=texelFetch(c3,ivec3(I(3),I(4),I(5))&7,0);O(10,e.x);O(11,e.w);G(12,texelFetch(d1,I(6)&63,0).x);
G(13,texelFetch(bu,I(7)&255).z);O(14,texelFetch(bi,I(8)&511).x);O(15,floatBitsToUint(texelFetchOffset(a,p&15,0,ivec2(3,-0)).x));if((id&1u)!=0u)O(16,floatBitsToUint(texelFetch(a,p,0).w));''', 1e-5,
     outside=bound('sampler2D a', 'usampler2DArray b', 'isampler3D c3', 'sampler1D d1', 'samplerBuffer bu', 'usamplerBuffer bi'),
     images={(0, 5): view('2d', 'rgba8', (32, 16), levels=5), (0, 6): view('2d', 'rgba16ui', (8, 8), layers=4), (0, 7): view('3d', 'rgba8i', (8, 8, 8)), (0, 8): view('1d', 'r32f', (64,)),
             (0, 9): view('buffer', 'rgba16f', (256,)), (0, 10): view('buffer', 'r32ui', (512,))})
case('every level', '''int l=int(id)&3;ivec3 v=ivec3(I(0),I(1),I(2))&0xffff;ivec3 s=textureSize(a,l);vec4 c=texelFetch(a,v%s,l);G(0,c.x);G(1,c.w);s=textureSize(b,l);c=texelFetch(b,v%s,l);G(2,c.x);G(3,c.y);ivec2 t=textureSize(d,l);G(4,texelFetch(d,v.xy%t,l).x);
uvec4 u=texelFetch(e,v.xy%textureSize(e,l),l);O(5,u.x);O(6,u.w);s=textureSize(g,l+4);O(7,texelFetch(g,v%s,l+4).x);t=textureSize(h,l+3);u=texelFetch(h,v.xy%t,l+3);O(8,u.x);O(9,u.z);s=textureSize(k,l);G(10,texelFetch(k,v%s,l).x);O(11,textureQueryLevels(a));O(12,textureQueryLevels(h));''', 1e-5,
     outside=bound('sampler3D a', 'sampler2DArray b', 'sampler1DArray d', 'usampler2D e', 'usampler2DArray g', 'usampler2D h', 'sampler3D k'),
     images={(0, 5): view('3d', 'rgba8', (13, 9, 11), levels=4), (0, 6): view('2d', 'rgba16f', (37, 21), layers=3, levels=6), (0, 7): view('1d', 'r32f', (59,), layers=4, levels=5), (0, 8): view('2d', 'rgba32ui', (70, 57), levels=7),
             (0, 9): view('2d', 'r8ui', (201, 77), layers=2, levels=8), (0, 10): view('2d', 'rgba8ui', (90, 230), levels=8), (0, 11): view('3d', 'r16f', (21, 34, 7), levels=6)})
NEAR, LINEAR = dict(wrap='rme'), dict(mag='l', min='l', mip='l', wrap='rrr')
case('sampling', '''vec2 p=vec2(ivec2(I(0),I(1))>>20)*(1.0/256.0);float l=float(I(2)&15)*0.25;vec4 c=textureLod(a,p,0.0);G(0,c.x);G(1,c.y);G(2,c.z);G(3,c.w);c=textureLod(a,p,l);G(4,c.x);G(5,c.w);
G(6,textureLod(b,p,l).x);G(7,textureLod(b,p,0.0).y);G(8,texture(b,p).z);G(9,textureLodOffset(b,p,1.0,ivec2(-3,5)).w);G(10,textureProjLod(b,vec3(p*2.0,2.0),0.0).x);G(11,textureProjLod(b,vec4(p*4.0,9.0,4.0),1.0).y);
G(12,textureLod(ar,vec3(p,float(I(3)&7)*0.75),0.0).x);G(13,textureLod(v,vec3(p,float(I(4)>>24)*0.125),0.0).y);G(14,textureLod(bo,p*3.0,0.0).x);G(15,textureLod(bo,p*3.0,0.0).w);
G(16,textureLod(sampler2D(t,s0),p,0.0).x);G(17,textureLod(sampler2D(t,s1),p,0.0).x);if((id&3u)==1u)G(18,textureLod(b,p*0.5,2.0).x);''', 1e-5, absolute=2e-2,
     outside=bound('sampler2D a', 'sampler2D b', 'sampler2DArray ar', 'sampler3D v', 'sampler2D bo', 'texture2D t', 'sampler s0', 'sampler s1'),
     images={(0, 5): view('2d', 'rgba8', (32, 32), NEAR, levels=6), (0, 6): view('2d', 'rgba8', (16, 16), LINEAR, levels=5), (0, 7): view('2d', 'rgba16f', (16, 8), NEAR, layers=5),
             (0, 8): view('3d', 'rgba8', (8, 8, 8), LINEAR), (0, 9): view('2d', 'rgba8', (8, 8), dict(mag='l', min='l', wrap='bbb', border=1)), (0, 10): view('2d', 'rgba8', (16, 16)),
             (0, 11): lambda r: (None, Sampler(**NEAR)), (0, 12): lambda r: (None, Sampler(**LINEAR))})
case('gradients and cubes', '''vec2 p=vec2(ivec2(I(0),I(1))>>20)*(1.0/256.0);vec2 dx=vec2(ivec2(I(2),I(3))>>24)*(1.0/1024.0)+0.001,dy=vec2(ivec2(I(4),I(5))>>24)*(1.0/1024.0);G(0,textureGrad(b,p,dx,dy).x);
G(1,textureGrad(b,p,dx*4.0,dy).w);vec3 q=vec3(ivec3(I(6),I(7),I(8))>>22)*(1.0/64.0)+vec3(0.013,0.017,0.0191);G(2,textureLod(cu,q,0.0).x);G(3,textureLod(cu,q,1.0).y);G(4,textureLod(cu,q*0.01,0.0).z);
G(5,textureGrad(cu,q,q.yzx*0.05,q.zxy*0.02).x);G(6,textureLod(ca,vec4(q,float(I(9)&1)),0.0).x);ivec2 z=textureSize(b,2);O(7,z.x);O(8,z.y);ivec3 y=textureSize(ca,0);O(9,y.x);O(10,y.z);O(11,textureQueryLevels(b));O(12,textureSize(cu,1).x);''',
     1e-5, absolute=3e-2, outside=bound('sampler2D b', 'samplerCube cu', 'samplerCubeArray ca'),
     images={(0, 5): view('2d', 'rgba8', (64, 32), LINEAR, levels=7), (0, 6): view('cube', 'rgba8', (16, 16), dict(), levels=5), (0, 7): view('cube', 'rgba8', (8, 8), dict(), layers=2)})
case('comparing and gathering', '''vec2 p=vec2(ivec2(I(0),I(1))>>20)*(1.0/256.0)+1.0/1024.0;float r=float(U(2)&1023u)*(1.0/1024.0);G(0,textureLod(sh,vec3(p,r),0.0));G(1,textureProjLod(sh,vec4(p*2.0,r*2.0,2.0),0.0));
vec4 g=textureGather(a,p);G(2,g.x);G(3,g.y);G(4,g.z);G(5,g.w);g=textureGather(a,p,2);G(6,g.x);G(7,g.w);g=textureGatherOffset(a,p,ivec2(1,-2),3);G(8,g.y);g=textureGather(sh,p,r);G(9,g.x);G(10,g.y);G(11,g.z);G(12,g.w);
G(13,textureLod(sd,vec3(p,r),0.0));uvec4 u=textureGather(ui,p,1);O(14,u.x);O(15,u.w);''', 1e-5, absolute=1e-2, outside=bound('sampler2D a', 'sampler2DShadow sh', 'sampler2DShadow sd', 'usampler2D ui'),
     images={(0, 5): view('2d', 'rgba8', (16, 16), dict(wrap='rrr')), (0, 6): view('2d', 'd16', (16, 16), dict(wrap='rrr', compare=3)), (0, 7): view('2d', 'd32f', (16, 16), dict(wrap='eee', compare=4)),
             (0, 8): view('2d', 'rgba8ui', (16, 16), dict(wrap='rrr'))})
case('gathering at offsets', '''vec2 p=(vec2(ivec2(id,I(0)&15))+1.0)*0.0625;const ivec2 four[4]=ivec2[4](ivec2(-8,7),ivec2(0,0),ivec2(3,-5),ivec2(7,-8));uvec4 u=textureGatherOffsets(a,p,four,1);O(0,u.x);O(1,u.y);O(2,u.z);O(3,u.w);
ivec2 e=ivec2(I(1)&15,I(2)&15)-8;u=textureGatherOffset(a,p,e,2);O(4,u.x);O(5,u.y);O(6,u.z);O(7,u.w);vec4 g=textureGatherOffsets(b,p,four);G(0,g.x);G(1,g.y);G(2,g.z);G(3,g.w);g=textureGatherOffsets(sh,p,0.5,four);G(4,g.x);G(5,g.y);G(6,g.z);G(7,g.w);
g=textureGatherOffset(sh,p,0.25,e);G(8,g.x);G(9,g.w);''', 1e-5, absolute=1e-2, outside=bound('usampler2D a', 'sampler2D b', 'sampler2DShadow sh'),
     images={(0, 5): view('2d', 'rgba8ui', (16, 16), dict(wrap='rrr')), (0, 6): view('2d', 'rgba8', (16, 16), dict(wrap='eee')), (0, 7): view('2d', 'd32f', (16, 16), dict(wrap='rrr', compare=4))})
case('gathering whole numbers', '''vec2 p=(vec2(ivec2(id,I(0)&15))+1.0)*0.0625;uvec4 u=textureGather(a,p,0);O(0,u.x);O(1,u.y);O(2,u.z);O(3,u.w);u=textureGather(a,p,1);O(4,u.x);O(5,u.y);O(6,u.z);O(7,u.w);u=uvec4(textureGather(b,p,2));O(8,u.x);O(9,u.y);O(10,u.z);O(11,u.w);
u=textureGather(c,p,3);O(12,u.x);O(13,u.y);O(14,u.z);O(15,u.w);u=textureGather(d,p);O(16,u.x);O(17,u.y);O(18,u.z);O(19,u.w);u=textureGather(e,p,1);O(20,u.x);O(21,u.y);O(22,u.z);O(23,u.w);vec4 v=textureGather(g,p,0);G(0,v.x);G(1,v.y);G(2,v.z);G(3,v.w);
v=textureGather(h,p,1);G(4,v.x);G(5,v.y);G(6,v.z);G(7,v.w);v=textureGather(k,p,3);G(8,v.x);G(9,v.y);G(10,v.z);G(11,v.w);v=textureGather(l,p,1);G(12,v.x);G(13,v.y);G(14,v.z);G(15,v.w);''', 1e-5, absolute=1e-2,
     outside=bound('usampler2D a', 'isampler2D b', 'usampler2D c', 'usampler2D d', 'usampler2D e', 'sampler2D g', 'sampler2D h', 'sampler2D k', 'sampler2D l'),
     images={(0, 5 + k): view('2d', f, (16, 16), dict(wrap='rrr')) for k, f in enumerate(('rgba8ui', 'rgba16i', 'rgba32ui', 'r32ui', 'rg32ui', 'r32f', 'rgba16f', 'rgba32f', 'rg16'))})
case('storing texels', '''ivec2 p=ivec2(id&7u,id>>3);vec4 v=vec4(X(0),X(1),X(2),X(3))*0.0625;uvec4 u=uvec4(U(4),U(5),U(6),U(7));imageStore(a,p,v);imageStore(b,p,v);imageStore(c,p,v);imageStore(d,p,u);imageStore(e,p,ivec4(u));
imageStore(fa,ivec3(p,id&3u),v);imageStore(g,ivec3(p&3,id>>4),v);imageStore(h,int(id),v);imageStore(a,ivec2(p.x+8,p.y),v);imageStore(a,ivec2(p.x-8,p.y),v);imageStore(k,p,v);imageStore(l,p,u);imageStore(m,p,v);
O(0,imageSize(a).x);O(1,imageSize(fa).z);O(2,imageSize(g).z);O(3,imageSize(h));memoryBarrierImage();vec4 r=imageLoad(n,p);G(4,r.x);G(5,r.w);uvec4 s=imageLoad(o4,p);O(6,s.x);O(7,s.w);O(8,imageLoad(o4,ivec2(-1,3)).y);
O(9,imageLoad(o4,ivec2(p.x,99)).x);G(10,imageLoad(bf,int(id)).y);''', 1e-5,
     outside=''.join('layout(binding=%d,%s) uniform %s;' % x for x in ((5, 'rgba8', 'writeonly image2D a'), (6, 'rgba16f', 'writeonly image2D b'), (7, 'r32f', 'writeonly image2D c'), (8, 'rgba16ui', 'writeonly uimage2D d'),
       (9, 'rgba8i', 'writeonly iimage2D e'), (10, 'rgba8_snorm', 'writeonly image2DArray fa'), (11, 'rgba32f', 'writeonly image3D g'), (12, 'rgba8', 'writeonly imageBuffer h'), (13, 'rgba8_snorm', 'readonly image2D n'),
       (14, 'rgba32ui', 'readonly uimage2D o4'), (15, 'rgba16f', 'readonly imageBuffer bf'), (16, 'r11f_g11f_b10f', 'writeonly image2D k'), (17, 'rgb10_a2ui', 'writeonly uimage2D l'), (18, 'rg16', 'writeonly image2D m'))),
     images={(0, 5): view('2d', 'rgba8', (8, 4)), (0, 6): view('2d', 'rgba16f', (8, 4)), (0, 7): view('2d', 'r32f', (8, 4)), (0, 8): view('2d', 'rgba16ui', (8, 4)), (0, 9): view('2d', 'rgba8i', (8, 4)),
             (0, 10): view('2d', 'rgba8_snorm', (8, 4), layers=4), (0, 11): view('3d', 'rgba32f', (4, 4, 2)), (0, 12): view('buffer', 'rgba8', (32,)), (0, 13): view('2d', 'rgba8_snorm', (8, 4)),
             (0, 14): view('2d', 'rgba32ui', (8, 4)), (0, 15): view('buffer', 'rgba16f', (32,)), (0, 16): view('2d', 'r11f_g11f_b10f', (8, 4)), (0, 17): view('2d', 'rgb10_a2ui', (8, 4)), (0, 18): view('2d', 'rg16', (8, 4))})
case('texel atomics', '''ivec2 p=ivec2(id,0),q=ivec2(id,1);O(0,imageAtomicAdd(a,p,U(0)));O(1,imageAtomicMax(b,p,I(1)));O(2,imageAtomicCompSwap(a,q,id,U(2)));O(3,imageAtomicExchange(b,q,I(3)));imageAtomicOr(a,ivec2(0,2),1u<<id);
imageAtomicMin(b,ivec2(0,2),I(4));imageAtomicAdd(a,ivec2(1,2),1u);imageAtomicAnd(a,ivec2(2,2),~(1u<<id));imageAtomicXor(a,ivec2(3,2),U(5));O(4,imageAtomicAdd(c,int(id),2u));imageAtomicAdd(a,ivec2(-1,0),1u);''',
     outside='layout(binding=5,r32ui) uniform uimage2D a;layout(binding=6,r32i) uniform iimage2D b;layout(binding=7,r32ui) uniform uimageBuffer c;',
     images={(0, 5): view('2d', 'r32ui', (32, 3)), (0, 6): view('2d', 'r32i', (32, 3)), (0, 7): view('buffer', 'r32ui', (32,))})
case('arrays of images', '''vec2 p=vec2(ivec2(I(0),I(1))>>20)*(1.0/256.0);G(0,textureLod(a[0],p,0.0).x);G(1,textureLod(a[2],p,0.0).y);int k=int(gl_WorkGroupID.x)+1;G(2,textureLod(a[k],p,0.0).z);O(3,textureSize(a[2],0).x);
O(4,textureSize(a[k],0).x);G(5,textureLod(sampler2D(t[1],s),p,0.0).x);''', 1e-5, absolute=1e-2, outside='layout(binding=5) uniform sampler2D a[3];layout(binding=6) uniform texture2D t[2];layout(binding=7) uniform sampler s;',
     images={(0, 5): lambda r: [view('2d', 'rgba8', (8 << k, 8), dict(wrap='rrr'))(r) for k in range(3)], (0, 6): lambda r: [view('2d', 'rgba8', (8, 8))(r) for _ in range(2)], (0, 7): lambda r: (None, Sampler(wrap='mmm'))})


def tool(name):
    return str(Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin' / name)


def module(name, folder):
    """The SPIR-V of a case, validated."""
    src, spv = (Path(folder) / (name.replace(' ', '_') + x) for x in ('.comp', '.spv')); src.write_text(CASES[name]['source'])
    for command in ([tool('glslangValidator'), '-V', '--target-env', 'vulkan1.0', '-o', str(spv), str(src)], [tool('spirv-val'), '--target-env', 'vulkan1.0', str(spv)]):
        r = subprocess.run(command, capture_output=True, text=True); assert r.returncode == 0, (name, r.stdout + r.stderr)
    return spv.read_bytes()


def build():
    with tempfile.TemporaryDirectory(prefix='anvil-shader-cases-') as tmp:
        out = {name: base64.b64encode(module(name, tmp)).decode() for name in CASES}
    Path(__file__).with_suffix('.json').write_text(json.dumps(out, indent=0) + '\n')
    print('%d shaders, %d bytes' % (len(out), sum(len(base64.b64decode(x)) for x in out.values())))


if __name__ == '__main__':
    build()
