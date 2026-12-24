; For backends without general images and render passes: what vk_foundation.pbi
; declares for them, answered with no.
; SPDX-License-Identifier: MIT
CompilerIf #ANVIL_VK_GENERAL = 1
  CompilerError "This Vulkan backend belongs to the older way of drawing: write #ANVIL_VK_GENERAL = 0 above the first Vulkan include"
CompilerEndIf

Procedure.i avkBackendTextureRecord(at.i, *s.AnvilVkBackendSampledImage)
  ProcedureReturn 0
EndProcedure
Procedure avkBackendSamplerRecord(at.i, *s.AnvilVkBackendSampledImage)
EndProcedure
Procedure.i avkBackendFormatInfo(format.i, *info.AnvilVkFormatInfo)
  ProcedureReturn 0
EndProcedure
Procedure.i avkBackendImageLayout(*shape.AnvilVkBackendImageShape, *levels)
  ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
EndProcedure
Procedure.i avkBackendVertexFormat(format.i, *how)
  ProcedureReturn 0
EndProcedure
Procedure avkBackendGraphicsReady(*g.AnvilVkGraphics)
EndProcedure
Procedure avkBackendClearColor(format.i, *value)
EndProcedure
Procedure.i avkBackendPassOpen(*pass.AnvilVkBackendPass)
  ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
EndProcedure
Procedure.i avkBackendPassState(*g.AnvilVkGraphics, *state.AnvilVkDrawState, *memory.AnvilVkDrawMemory)
  ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
EndProcedure
Procedure.i avkBackendPassVertices(*g.AnvilVkGraphics, *draw.AnvilVkBackendVertices)
  ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
EndProcedure
Procedure avkBackendPassCounter(address.i)
EndProcedure
Procedure.i avkBackendPassClose(*ranges, count.i, stores.i)
  ProcedureReturn -1
EndProcedure
Procedure avkBackendPassDrop()
EndProcedure
