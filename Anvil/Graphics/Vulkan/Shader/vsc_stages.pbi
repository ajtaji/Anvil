; Vertex and fragment shaders: what their inputs and outputs are on the V3D.
; SPDX-License-Identifier: MIT
;
; A vertex shader becomes two programs. The one for binning hands over the clip
; position and the place on the screen, the one for rendering the place, the
; depth, 1/W and the numbers the fragment shader reads, in that shader's order.
; A fragment shader writes whole colors to the tile buffer at its end. The word
; order and the arithmetic follow Mesa's v3d_nir_lower_io.c and nir_to_vir.c
; (MIT, licenses/Mesa-MIT.txt).

; What a pipeline says about a shader besides its words.
Structure VscStageKey Align #PB_Structure_AlignC
  list.i : count.i        ; vertex: the numbers the fragment shader reads, as location*4+component (32 bits each)
  coordinate.l            ; vertex: the program for binning
  points.l                ; the pipeline draws points
  targets.l               ; fragment: color attachments there are, a bit each
  raw.l                   ; ... that take 32-bit numbers as they are
  swapped.l               ; ... that keep blue where red goes
  samples.l               ; 1 or 4
  alphaCover.l            ; alpha to coverage
  flatDepth.l             ; the program itself brings the depth into the viewport's range
  first.l                 ; fragment: the attachment location 0 stands for
  active.l                ; vertex: 1 + a location that has to be read by a program that reads instance or vertex numbers
  blueFirst.l             ; vertex: attributes with blue where red goes, a bit a location
  alphaOne.l              ; fragment: the first color's alpha becomes one
  clip.l                  ; fragment: how many clip distances the vertices have
EndStructure
Global vscKey.VscStageKey
#VSC_CLIP_PLACE=136                              ; clip distances among the numbers from stage to stage, behind the locations
Global vscOutputWords.i                          ; words a vertex program hands on

; Where sample s of four stands in the pixel: across, or with k=1 down.
Procedure.i vscSampleAt(s.i,k.i)
  Protected a.i=vsc1(#VSC_U2F,vsc2(#VSC_AND,s,vscC(1))),b.i=vsc1(#VSC_U2F,vsc2(#VSC_AND,vsc2(#VSC_SHR,s,vscC(1)),vscC(1)))
  If k : ProcedureReturn vscFAdd(vscFAdd(vscC($3E000000),vscFMul(a,vscC($3E800000))),vscFMul(b,vscC(#VSC_HALF))) : EndIf
  ProcedureReturn vscFAdd(vscFAdd(vscC($3EC00000),vscFMul(a,vscC(#VSC_HALF))),vscFMul(b,vscC($BE800000)))
EndProcedure
; The n numbers of an input somewhere else in the pixel: at its centroid (76), at a
; sample (77) or off its center (78). An input times 1/W is a plane over the screen, and
; so is 1/W, which gives the input there from the two and their slopes.
Procedure vscInterpolate(f.i,arg.i,out.i,n.i)
  Protected *p.VscId=vscPointer(arg),how.i,j.i,k.i,v.i,x.i,y.i,s.i,mask.i,w.i,far.i,Dim d.i[2]
  If vscErr<>0 : ProcedureReturn : EndIf
  For j=0 To vscInputs-1 : If vscInputSlot[j]=*p\b+*p\c : how=vscInputHow[j] : EndIf : Next
  If (how&1)=0 And (f=78 Or vscKey\samples=4)
    If f=78 : v=vscValues(vscW(arg+1)) : ElseIf f=77 : s=vscV(arg+1,0)
    Else
      ; The center when all of the pixel is covered, else the first sample that is.
      mask=vsc2(#VSC_AND,vscBuiltin(20,0),vscC(15))
      s=vscSel(vsc2(#VSC_AND,mask,vscC(1)),vscC(0),vscSel(vsc2(#VSC_AND,mask,vscC(2)),vscC(1),vscSel(vsc2(#VSC_AND,mask,vscC(4)),vscC(2),vscC(3)))) : mask=vsc2(#VSC_IEQ,mask,vscC(15))
    EndIf
    For k=0 To 1
      If f=78 : x=vscFAdd(vscP(v+k),vscC(#VSC_HALF)) : Else : x=vscSampleAt(s,k) : If f=76 : x=vscSel(mask,vscC(#VSC_HALF),x) : EndIf : EndIf
      ; from where the numbers are now
      d[k]=vscFSub(x,vscFSub(vscBuiltin(15,k),vsc1(#VSC_U2F,vscBuiltin(#VSC_BUILTIN_PIXEL,k))))
    Next
    If (how&2)=0 : w=vsc1(#VSC_FRCP,vscBuiltin(15,3)) : far=vsc1(#VSC_FRCP,vscFAdd(w,vscFAdd(vscFMul(d[0],vsc1(#VSC_FDX,w)),vscFMul(d[1],vsc1(#VSC_FDY,w))))) : EndIf
  Else : how=1 : EndIf
  For j=0 To n-1
    v=vscSlotLoad(*p,j)
    If (how&1)=0
      If w : v=vscFMul(v,w) : EndIf
      v=vscFAdd(v,vscFAdd(vscFMul(d[0],vsc1(#VSC_FDX,v)),vscFMul(d[1],vsc1(#VSC_FDY,v)))) : If w : v=vscFMul(v,far) : EndIf
    EndIf
    vscPSet(out+j,v)
  Next
EndProcedure

; The depth of the pixel as it goes to the depth buffer. A viewport whose two
; depths are equal has no scale the clipper can use, so there the program does it.
Procedure.i vscDepthHere()
  Protected z.i=vscBuiltin(15,2),s.i
  If vscKey\flatDepth=0 : ProcedureReturn z : EndIf
  s=vsc2(#VSC_FMAX,vsc1(#VSC_FABS,vscEmit(#VSC_FDX,1,z,0,0,0,0,0)),vsc1(#VSC_FABS,vscEmit(#VSC_FDY,1,z,0,0,0,0,0)))
  ProcedureReturn vscFAdd(vscFAdd(vscFMul(z,vscUnif(#VSC_U_VIEW,2,0)),vscUnif(#VSC_U_VIEW,3,0)),vscFMul(s,vscUnif(#VSC_U_VIEW,4,0)))
EndProcedure
Procedure.i vscFragmentBuiltin(b.i,k.i)
  Select b
    Case 15                                       ; the pixel's center, depth, 1/W
      If k<2 : ProcedureReturn vscBuiltin(15,k) : EndIf
      If k=2 : ProcedureReturn vscDepthHere() : EndIf
      ProcedureReturn vsc1(#VSC_FRCP,vscBuiltin(15,3))
    Case 16
      If vscKey\points=0 : ProcedureReturn vscC(0) : EndIf
      ; The chip counts a point's rows from below.
      If k : ProcedureReturn vsc2(#VSC_FSUB,vscC(#VSC_ONE),vscEmit(#VSC_INPUT,0,0,0,0,#VSC_INPUT_POINT+1,0,0)) : EndIf
      ProcedureReturn vscEmit(#VSC_INPUT,0,0,0,0,#VSC_INPUT_POINT,0,0)
    Case 17 : ProcedureReturn vsc2(#VSC_IADD,vscBuiltin(17,0),vscC(-1))          ; the chip has 1 for a back side
    Case 18,19                                    ; the sample's number, and its place in the pixel
      If vscKey\samples<>4 : ProcedureReturn vscC(Bool(b=19)*#VSC_HALF) : EndIf
      vscBySample=1 : If b=18 : ProcedureReturn vscBuiltin(18,0) : EndIf
      ProcedureReturn vscSampleAt(vscBuiltin(18,0),k)
    Case 20
      If k : ProcedureReturn vscC(0) : EndIf
      ProcedureReturn vsc2(#VSC_AND,vscBuiltin(20,0),vscC((1<<vscKey\samples)-1))
    Case 23 : ProcedureReturn vsc2(#VSC_IEQ,vscBuiltin(20,0),vscC(0))
    Case 9,10 : ProcedureReturn vscC(0)           ; layer and viewport: there is one
    Case 3 : If k>=vscKey\clip : ProcedureReturn vscC(0) : EndIf : ProcedureReturn vscEmit(#VSC_INPUT,0,0,0,0,#VSC_CLIP_PLACE+k,0,0)
  EndSelect
  vscFail(#VSC_ERR_UNSUPPORTED,b,"the fragment shader reads a built-in this device does not have")
  ProcedureReturn 0
EndProcedure

; What lies outside a clip plane is no part of the primitive.
Procedure vscClip()
  Protected k.i
  For k=0 To vscKey\clip-1
    vscEmit(#VSC_KILL,1,vsc2(#VSC_FLT,vscEmit(#VSC_INPUT,0,0,0,0,#VSC_CLIP_PLACE+k,0,0),vscC(0)),0,0,0,0,0)
  Next
  If vscKey\clip : vscEarlyTests=0 : EndIf        ; nothing is known of a pixel before that
EndProcedure

; The exit block's OUTPUT and OUTBUILTIN out of their list: values by place into out.
Procedure vscTakeOutputs(out.i,builtins.i)
  Protected *b.VscBlk=vscBlkAt(vscExit),i.i=*b\first,nxt.i,*d.VscIns
  While i<>0
    *d=vscInsAt(i) : nxt=*d\nxt
    If *d\op=#VSC_OUTPUT
      If *d\imm<128 And *d\p=0 : vscPSet(out+*d\imm,vscArg(i,0)) : EndIf
      vscUnlink(i)
    ElseIf *d\op=#VSC_OUTBUILTIN
      Select *d\imm
        Case 0 : vscPSet(builtins+*d\p,vscArg(i,0))
        Case 1 : vscPSet(builtins+4,vscArg(i,0))
        Case 3 : If *d\p<8 : vscPSet(builtins+8+*d\p,vscArg(i,0)) : EndIf
        Case 20 : If *d\p=0 : vscPSet(builtins+5,vscArg(i,0)) : EndIf
        Case 22 : vscPSet(builtins+6,vscArg(i,0))
      EndSelect
      vscUnlink(i)
    EndIf
    i=nxt
  Wend
EndProcedure

Procedure vscHandOn(value.i)                      ; the next word for the rasterizer
  vscEmit(#VSC_VPMOUT,1,value,0,0,vscOutputWords,0,0) : vscOutputWords=vscOutputWords+1
EndProcedure
Procedure vscVertexEnd()
  Protected out.i=vscPoolGet(144),at.i=out+128,k.i,v.i,rcp.i,zero.i
  If vscErr<>0 : ProcedureReturn : EndIf
  For k=0 To 143 : vscPSet(out+k,0) : Next
  vscTakeOutputs(out,at) : vscCur=vscExit : zero=vscC(0) : vscOutputWords=0
  For k=0 To 3 : If vscP(at+k)=0 : vscPSet(at+k,zero) : EndIf : Next
  rcp=vsc1(#VSC_FRCP,vscP(at+3))
  If vscKey\coordinate : For k=0 To 3 : vscHandOn(vscP(at+k)) : Next : EndIf
  For k=0 To 1
    ; In 1/256 of a pixel, rounded down: the chip rounds to 1/64 once more.
    v=vscFMul(vscFMul(vscP(at+k),vscUnif(#VSC_U_VIEW,k,0)),rcp)
    vscHandOn(vsc1(#VSC_F2I,vsc1(#VSC_FFLOOR,v)))
  Next
  If vscKey\coordinate=0
    vscHandOn(vscFAdd(vscFMul(vscFMul(vscP(at+2),vscUnif(#VSC_U_VIEW,2,0)),rcp),vscUnif(#VSC_U_VIEW,3,0)))
    vscHandOn(rcp)
  EndIf
  If vscKey\points : v=vscP(at+4) : If v=0 : v=vscC(#VSC_ONE) : EndIf : vscHandOn(v) : EndIf
  If vscKey\coordinate=0
    For k=0 To vscKey\count-1
      v=PeekL(vscKey\list+k*4) : If v>=0 And v<128 Or (v>=#VSC_CLIP_PLACE And v<#VSC_CLIP_PLACE+8) : v=vscP(out+v) : Else : v=0 : EndIf
      If v=0 : v=zero : EndIf
      vscHandOn(v)
    Next
  EndIf
EndProcedure

Procedure vscFragmentEnd()
  Protected out.i=vscPoolGet(144),at.i=out+128,k.i,j.i,n.i,v.i,i.i,from.i,*d.VscIns
  If vscErr<>0 : ProcedureReturn : EndIf
  For k=0 To 143 : vscPSet(out+k,0) : Next
  vscTakeOutputs(out,at) : vscCur=vscExit
  v=vscP(at+5)
  If v
    ; With one sample its bit stands for the whole pixel.
    If vscKey\samples=4 : v=vsc2(#VSC_AND,v,vscC(15)) : Else : v=vsc1(#VSC_INEG,vsc2(#VSC_AND,v,vscC(1))) : EndIf
    vscEmit(#VSC_COVER,1,v,0,0,0,0,0)
  EndIf
  If vscKey\alphaCover And vscP(out+3)
    ; With one sample the pixel is covered from an alpha of one half on.
    If vscKey\samples=4 : vscEmit(#VSC_COVER,1,vsc1(#VSC_FTOC,vscP(out+3)),0,0,0,0,0)
    Else : vscEmit(#VSC_KILL,1,vsc2(#VSC_FLT,vscP(out+3),vscC(#VSC_HALF)),0,0,0,0,0) : EndIf
  EndIf
  If vscKey\alphaOne : vscPSet(out+3,vscC(#VSC_ONE)) : EndIf
  v=vscP(at+6) : If vscEarlyTests : v=0 : EndIf   ; the tests were before the shader, and took the depth the pixel has
  If v=0 And vscKey\flatDepth : v=vscDepthHere() : EndIf
  If v : vscEmit(#VSC_TLBZ,1,v,0,0,0,0,0) : EndIf
  For k=0 To 7
    If (vscKey\targets&(1<<k))=0 Or k<vscKey\first : Continue : EndIf
    from=out+(k-vscKey\first)*4
    n=0 : For j=0 To 3 : If vscP(from+j) : n=j+1 : EndIf : Next
    If n=0 : Continue : EndIf
    i=vscRaw(#VSC_TLBC,4,k,0,0) : If i=0 : ProcedureReturn : EndIf
    *d=vscInsAt(i)
    For j=0 To 3 : v=vscP(from+j) : If v=0 : v=vscC(Bool(j=3 And (vscKey\raw&(1<<k))=0)*#VSC_ONE) : EndIf : vscPSet(*d\o+j,v) : Next
    vscAppend(i,vscExit)
  Next
EndProcedure
; The hook between translation and optimization.
Procedure vscStageEnd()
  If vscStage=#VSC_STAGE_VERTEX : vscVertexEnd() : ElseIf vscStage=#VSC_STAGE_FRAGMENT : vscFragmentEnd() : EndIf
  vscCur=0
EndProcedure
