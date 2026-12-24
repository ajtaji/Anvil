; The targets of one native command list: a color surface, and a depth surface
; when the pass has one. Every list starts from reset state and names both.
; SPDX-License-Identifier: MIT
Procedure.i avkZenHeapRange(base.i,bytes.i)
 If avkZenUp=0 Or bytes<1 Or bytes>avkZenHeapBytes Or base<avkZenHeapBase : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(base<=avkZenHeapBase+avkZenHeapBytes-bytes)
EndProcedure
Procedure.i avkZenRamRange(base.i,bytes.i)
 If base<1 Or bytes<1 Or bytes>avkZenQueue\ram : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(base<=avkZenQueue\ram-bytes)
EndProcedure
Procedure.i avkZenOverlaps(base.i,bytes.i,other.i,otherBytes.i)
 If bytes<1 Or otherBytes<1 : ProcedureReturn 0 : EndIf
 ; All intervals have already passed bounded RAM/heap-range validation.
 ProcedureReturn Bool(base<other+otherBytes And other<base+bytes)
EndProcedure
; Portable flight snapshots must not reside in the private area:
; staging the next hardware list would overwrite them before the GPU reads them.
Procedure.i avkZenClientRange(base.i,bytes.i)
 If avkZenRamRange(base,bytes)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(avkZenOverlaps(base,bytes,avkZenPrivate,#AVK_ZEN_PRIVATE_BYTES)=0)
EndProcedure
Procedure avkZenBlankCommand()
 Protected n.i
 For n=0 To 7 : avkZenCommand[n]=0 : Next
EndProcedure
Procedure.i avkZenAppendCommand()
 ProcedureReturn ZentajiGraphicsAppend(@avkZenQueue,@avkZenCommand[0])
EndProcedure
; Viewport, scissor and pipeline hold for the rest of a list. A command equal
; to the last one of its kind would change nothing, so it is left out.
#AVK_ZEN_STATE_VIEWPORT=0 : #AVK_ZEN_STATE_SCISSOR=1 : #AVK_ZEN_STATE_PIPELINE=2 : #AVK_ZEN_STATE_TEXTURES=3
Global Dim avkZenState.q[32]
Global avkZenStateKnown.i
Procedure.i avkZenAppendState(kind.i)
 Protected n.i,same.i=(avkZenStateKnown>>kind)&1
 For n=0 To 7
  If avkZenState[kind*8+n]<>avkZenCommand[n] : same=0 : avkZenState[kind*8+n]=avkZenCommand[n] : EndIf
 Next
 If same<>0 : ProcedureReturn 1 : EndIf
 avkZenStateKnown=avkZenStateKnown|(1<<kind)
 ProcedureReturn avkZenAppendCommand()
EndProcedure
; The depth unit has one format, rows of D32_SFLOAT the size of the color target.
; Zero answers for a pass without depth.
Procedure.i avkZenDepthPitch(*depth.AnvilVkBackendDepthTarget,w.i)
 If *depth\pitch=0 : ProcedureReturn w*4 : EndIf
 ProcedureReturn *depth\pitch
EndProcedure
Procedure.i avkZenDepthSupported(*depth.AnvilVkBackendDepthTarget,base.i,bytes.i,w.i,h.i)
 Protected pitch.i
 If *depth=0 : ProcedureReturn #VK_SUCCESS : EndIf
 If avkZenClientRange(*depth,SizeOf(AnvilVkBackendDepthTarget))=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If *depth\format<>#VK_FORMAT_D32_SFLOAT Or (*depth\load<>0 And *depth\load<>1) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 pitch=avkZenDepthPitch(*depth,w)
 If pitch<w*4 Or pitch>$FFFFFFFF Or (pitch&3)<>0 Or (*depth\base&3)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenHeapRange(*depth\base,*depth\bytes)=0 Or h>*depth\bytes/pitch : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenOffscreen(*depth\base,*depth\bytes)=0 Or avkZenOverlaps(base,bytes,*depth\base,*depth\bytes)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 ProcedureReturn #VK_SUCCESS
EndProcedure
; An optimal image is the same surface as a linear one under the mark that
; avkBackendImagePlan() gives it. The unit has one sample. It draws into
; ARGB8888, the common format, and RGB565; clears are ARGB8888 for both.
Procedure.i avkZenTargetLayoutSupported(*target.AnvilVkBackendTargetLayout)
 If *target\memoryFormat<>0 And *target\memoryFormat<>#AVK_ZEN_IMAGE_LAYOUT : ProcedureReturn 0 : EndIf
 If *target\nativeFormat<>0 And *target\nativeFormat<>#VK_FORMAT_R5G6B5_UNORM_PACK16 : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(*target\swapRedBlue=0 And *target\samples<2)
EndProcedure
Procedure.i avkZenTexelBytes(*target.AnvilVkBackendTargetLayout)
 If *target\nativeFormat=#VK_FORMAT_R5G6B5_UNORM_PACK16 : ProcedureReturn 2 : EndIf
 ProcedureReturn 4
EndProcedure
Procedure.i avkZenSurfaceSupported(base.i,bytes.i,w.i,h.i,pitch.i,texel.i)
 If pitch=0 : pitch=w*texel : EndIf
 If avkZenUp=0 Or avkZenQueue\lost<>0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
 If w<1 Or h<1 Or w>16384 Or h>16384 Or pitch<w*texel Or pitch>$FFFFFFFF Or (pitch&(texel-1))<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenHeapRange(base,bytes)=0 Or h>bytes/pitch Or (base&4095)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenOffscreen(base,bytes)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 ProcedureReturn #VK_SUCCESS
EndProcedure
; The start of a list: targets, a scissor over the whole of them, load clears.
Procedure.i avkZenAppendTargets(base.i,pitch.i,w.i,h.i,texel.i,clearColor.i,bgra.i,*depth.AnvilVkBackendDepthTarget,clearDepth.i)
 avkZenStateKnown=0
 avkZenBlankCommand() : avkZenCommand[0]=1 : avkZenCommand[1]=base
 PokeL(@avkZenCommand[0]+16,pitch) : PokeW(@avkZenCommand[0]+20,w) : PokeW(@avkZenCommand[0]+22,h)
 PokeA(@avkZenCommand[0]+24,2) : If texel=2 : PokeA(@avkZenCommand[0]+24,1) : EndIf
 If avkZenAppendCommand()=0 : ProcedureReturn 0 : EndIf
 If *depth<>0
  avkZenBlankCommand() : avkZenCommand[0]=2 : avkZenCommand[1]=*depth\base
  PokeL(@avkZenCommand[0]+16,avkZenDepthPitch(*depth,w))
  If avkZenAppendCommand()=0 : ProcedureReturn 0 : EndIf
 EndIf
 avkZenBlankCommand() : avkZenCommand[0]=4
 PokeL(@avkZenCommand[0]+16,w) : PokeL(@avkZenCommand[0]+20,h)
 If avkZenAppendState(#AVK_ZEN_STATE_SCISSOR)=0 : ProcedureReturn 0 : EndIf
 If clearColor<>0 Or clearDepth<>0
  avkZenBlankCommand() : avkZenCommand[0]=5|(clearColor<<8)|(clearDepth<<9)
  PokeL(@avkZenCommand[0]+8,bgra)
  If clearDepth<>0 : PokeL(@avkZenCommand[0]+12,*depth\clearBits) : EndIf
  If avkZenAppendCommand()=0 : ProcedureReturn 0 : EndIf
 EndIf
 ProcedureReturn 1
EndProcedure
