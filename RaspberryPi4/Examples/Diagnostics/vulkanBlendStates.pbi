CompilerIf Defined(VIP_THREE_BLEND_STATES, #PB_Constant)
Procedure vipSetBlendState(draw.i,*a.VkPipelineColorBlendAttachmentState,*cb.VkPipelineColorBlendStateCreateInfo)
CompilerIf Defined(VIP_DYNAMIC_BLEND, #PB_Constant)
  *a\blendEnable=#VK_TRUE : *a\colorWriteMask=15
  *a\srcColorBlendFactor=#VK_BLEND_FACTOR_CONSTANT_COLOR : *a\dstColorBlendFactor=#VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_COLOR
  *a\srcAlphaBlendFactor=#VK_BLEND_FACTOR_ZERO : *a\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ONE
  PokeL(@*cb\blendConstants+8,$3F800000)
CompilerElseIf Defined(VIP_BLEND_EQUATIONS, #PB_Constant)
  *a\blendEnable=#VK_TRUE : *a\colorWriteMask=15
  Select draw
    Case 1
      *a\srcColorBlendFactor=#VK_BLEND_FACTOR_CONSTANT_COLOR : *a\dstColorBlendFactor=#VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_COLOR
      *a\colorBlendOp=#VK_BLEND_OP_ADD : *a\alphaBlendOp=#VK_BLEND_OP_MAX
      *a\srcAlphaBlendFactor=#VK_BLEND_FACTOR_ZERO : *a\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ZERO
      PokeL(@*cb\blendConstants+4,$3F800000) : PokeL(@*cb\blendConstants+8,$3F800000)
    Case 2
      *a\srcColorBlendFactor=#VK_BLEND_FACTOR_ONE : *a\dstColorBlendFactor=#VK_BLEND_FACTOR_ONE
      *a\colorBlendOp=#VK_BLEND_OP_SUBTRACT : *a\alphaBlendOp=#VK_BLEND_OP_REVERSE_SUBTRACT
      *a\srcAlphaBlendFactor=#VK_BLEND_FACTOR_CONSTANT_ALPHA : *a\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ONE
      PokeL(@*cb\blendConstants+12,$3E800000)
    Case 3
      *a\colorWriteMask=#VK_COLOR_COMPONENT_B_BIT
      *a\colorBlendOp=#VK_BLEND_OP_MIN : *a\alphaBlendOp=#VK_BLEND_OP_ADD
      *a\srcAlphaBlendFactor=#VK_BLEND_FACTOR_ONE : *a\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ZERO
  EndSelect
CompilerElse
  Select draw
    Case 1 : *a\colorWriteMask=#VK_COLOR_COMPONENT_R_BIT
    Case 2 : *a\colorWriteMask=#VK_COLOR_COMPONENT_A_BIT
    Case 3 : *a\colorWriteMask=0
  EndSelect
CompilerEndIf
EndProcedure
CompilerEndIf
