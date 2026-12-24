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
case('pressure', '''float a[12];for(int k=0;k<12;k++)a[k]=X(uint(k));vec4 p=vec4(a[0],a[1],a[2],a[3]),q=vec4(a[4],a[5],a[6],a[7]),r=vec4(a[8],a[9],a[10],a[11]);
vec4 s=p*q+r,t=q*r+p,u=r*p+q,v=s*t+u,w=t*u+s,x=u*s+t;mat4 m=mat4(s,t,u,v)*0.001,n=mat4(w,x,p,q)*0.001;mat4 z=m*n+n*m;for(int k=0;k<16;k++)G(k,z[k/4][k%4]);
vec4 y=v*w+x+s*u+t;G(16,y.x);G(17,y.y);G(18,y.z);G(19,y.w);G(20,dot(p,q)+dot(r,s)+dot(t,u)+dot(v,w));''', 1e-4, absolute=1e-2)


def build():
    sdk = Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin'
    out = {}
    with tempfile.TemporaryDirectory(prefix='anvil-shader-cases-') as tmp:
        for name, c in CASES.items():
            src, spv = Path(tmp) / 'a.comp', Path(tmp) / 'a.spv'
            src.write_text(c['source'])
            r = subprocess.run([str(sdk / 'glslangValidator'), '-V', '--target-env', 'vulkan1.0', '-o', str(spv), str(src)], capture_output=True, text=True)
            assert r.returncode == 0, (name, r.stdout)
            r = subprocess.run([str(sdk / 'spirv-val'), '--target-env', 'vulkan1.0', str(spv)], capture_output=True, text=True)
            assert r.returncode == 0, (name, r.stdout + r.stderr)
            out[name] = base64.b64encode(spv.read_bytes()).decode()
    Path(__file__).with_suffix('.json').write_text(json.dumps(out, indent=0) + '\n')
    print('%d shaders, %d bytes' % (len(out), sum(len(base64.b64decode(x)) for x in out.values())))


if __name__ == '__main__':
    build()
