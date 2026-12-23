XIncludeFile "Anvil/Graphics/float_bits.pbi"

Procedure.i avkV3dBlendValid(*d.AnvilVkBackendDraw)
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION : ProcedureReturn Bool(*d\blendEquation<>0) : EndIf
  ProcedureReturn Bool(*d\blendMode>=#ANVIL_VK_BLEND_DISABLED And *d\blendMode<=#ANVIL_VK_BLEND_ALPHA_ONE)
EndProcedure

Procedure.i avkV3dBlendKey(*d.AnvilVkBackendDraw)
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION : ProcedureReturn #ANVIL_VK_BLEND_EQUATION+*d\pipeline : EndIf
  ProcedureReturn *d\blendMode
EndProcedure

Procedure.i avkV3dBlendChanged(*d.AnvilVkBackendDraw,key.i,previous01.q,previous23.q)
  If key<>avkV3dBlendKey(*d) : ProcedureReturn 1 : EndIf
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION
    If *d\blendEquation\usesConstants
      ProcedureReturn Bool(previous01<>*d\blendConstants01 Or previous23<>*d\blendConstants23)
    EndIf
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkV3dBlendPacketBytes(*d.AnvilVkBackendDraw,*pass.AnvilVkBackendColorPass)
  Define more.i
  If *pass : more=(*pass\count-1)*5 : EndIf
  If *d\blendMode=#ANVIL_VK_BLEND_DISABLED : ProcedureReturn 2 : EndIf
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION
    If *d\blendEquation\usesConstants : ProcedureReturn 16+more : EndIf
  EndIf
  ProcedureReturn 7+more
EndProcedure

; A target without alpha reads as one. The tile buffer keeps the alpha the
; shader wrote, so the factors must not look at it.
Procedure.i avkV3dBlendFactor(factor.i,noAlpha.i)
  If noAlpha
    Select factor
      Case #V3D_BF_DST_ALPHA : ProcedureReturn #V3D_BF_ONE
      Case #V3D_BF_INV_DST_ALPHA,#V3D_BF_SRC_ALPHA_SAT : ProcedureReturn #V3D_BF_ZERO
    EndSelect
  EndIf
  ProcedureReturn factor
EndProcedure

; One state for every target of the pass; only a target without alpha needs
; factors of its own.
Procedure avkV3dEmitBlend(*d.AnvilVkBackendDraw,*pass.AnvilVkBackendColorPass)
  Define *eq.AnvilVkBlendEquation, *a.VkPipelineColorBlendAttachmentState
  Define alphaSource.i=#V3D_BF_SRC_ALPHA, count.i=1, i.i, format.i, noAlpha.i
  If *pass : count=*pass\count : EndIf
  If *d\blendMode=#ANVIL_VK_BLEND_DISABLED : V3dClBlendEnables(0) : ProcedureReturn : EndIf
  V3dClBlendEnables((1<<count)-1)
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION
    *eq=*d\blendEquation : *a=@*eq\attachment
    If *eq\usesConstants
      ; The constants follow the lanes the shader writes.
      Define firstLane.i=GraphicsF32ToF16Bits(PeekL(@*d\blendConstants23)),thirdLane.i=GraphicsF32ToF16Bits(PeekL(@*d\blendConstants01))
      If avkRedFirstTarget(*d\targetLayout\nativeFormat) : Swap firstLane,thirdLane : EndIf
      V3dClBlendConstantColor(firstLane,GraphicsF32ToF16Bits(PeekL(@*d\blendConstants01+4)),thirdLane,GraphicsF32ToF16Bits(PeekL(@*d\blendConstants23+4)))
    EndIf
    ; V3D 4.2 and Vulkan use identical encodings for single-source factors
    ; and the five core operations. The pipeline validated their ranges.
    For i=0 To count-1
      format=*d\targetLayout\nativeFormat
      If i>0 : format=AnvilVkPipelineTargetFormat(*d\pipeline,i) : EndIf
      noAlpha=Bool(avkTiledColorTarget(format) And avkTiledColorField(format,3)=0)
      V3dClBlendCfg(1<<i,avkV3dBlendFactor(*a\dstColorBlendFactor,noAlpha),avkV3dBlendFactor(*a\srcColorBlendFactor,noAlpha),*a\colorBlendOp,*a\dstAlphaBlendFactor,*a\srcAlphaBlendFactor,*a\alphaBlendOp)
    Next
  Else
    If *d\blendMode=#ANVIL_VK_BLEND_ALPHA_ONE : alphaSource=#V3D_BF_ONE : EndIf
    For i=0 To count-1 : V3dClBlendCfg(1<<i,#V3D_BF_INV_SRC_ALPHA,#V3D_BF_SRC_ALPHA,#V3D_BM_ADD,#V3D_BF_INV_SRC_ALPHA,alphaSource,#V3D_BM_ADD) : Next
  EndIf
EndProcedure
