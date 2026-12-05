XIncludeFile "Anvil/Graphics/float_bits.pbi"

Procedure.i avkV3dBlendValid(*d.AnvilVkBackendDraw)
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION : ProcedureReturn Bool(*d\blendEquation<>0) : EndIf
  ProcedureReturn Bool(*d\blendMode>=#ANVIL_VK_BLEND_DISABLED And *d\blendMode<=#ANVIL_VK_BLEND_ALPHA_ONE)
EndProcedure

Procedure.i avkV3dBlendKey(*d.AnvilVkBackendDraw)
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION : ProcedureReturn #ANVIL_VK_BLEND_EQUATION+*d\pipeline : EndIf
  ProcedureReturn *d\blendMode
EndProcedure

Procedure.i avkV3dBlendPacketBytes(*d.AnvilVkBackendDraw)
  If *d\blendMode=#ANVIL_VK_BLEND_DISABLED : ProcedureReturn 2 : EndIf
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION
    If *d\blendEquation\usesConstants : ProcedureReturn 16 : EndIf
  EndIf
  ProcedureReturn 7
EndProcedure

Procedure avkV3dEmitBlend(*d.AnvilVkBackendDraw)
  Define *eq.AnvilVkBlendEquation, *a.VkPipelineColorBlendAttachmentState
  Define alphaSource.i=#V3D_BF_SRC_ALPHA
  V3dClBlendEnables(Bool(*d\blendMode<>#ANVIL_VK_BLEND_DISABLED))
  If *d\blendMode=#ANVIL_VK_BLEND_DISABLED : ProcedureReturn : EndIf
  If *d\blendMode=#ANVIL_VK_BLEND_EQUATION
    *eq=*d\blendEquation : *a=@*eq\attachment
    If *eq\usesConstants
      ; The generated shader writes BGRA lanes into the tile buffer.
      V3dClBlendConstantColor(GraphicsF32ToF16Bits(*eq\constants[2]),GraphicsF32ToF16Bits(*eq\constants[1]),GraphicsF32ToF16Bits(*eq\constants[0]),GraphicsF32ToF16Bits(*eq\constants[3]))
    EndIf
    ; V3D 4.2 and Vulkan use identical encodings for single-source factors
    ; and the five core operations. The pipeline validated their ranges.
    V3dClBlendCfg(1,*a\dstColorBlendFactor,*a\srcColorBlendFactor,*a\colorBlendOp,*a\dstAlphaBlendFactor,*a\srcAlphaBlendFactor,*a\alphaBlendOp)
  Else
    If *d\blendMode=#ANVIL_VK_BLEND_ALPHA_ONE : alphaSource=#V3D_BF_ONE : EndIf
    V3dClBlendCfg(1,#V3D_BF_INV_SRC_ALPHA,#V3D_BF_SRC_ALPHA,#V3D_BM_ADD,#V3D_BF_INV_SRC_ALPHA,alphaSource,#V3D_BM_ADD)
  EndIf
EndProcedure
