; ======================================================================
;  Buffers, shader modules, render passes and the graphics pipeline
; ======================================================================
; SPDX-License-Identifier: MIT
;
; Target-neutral. Nothing here knows a QPU instruction, a VPM slot, a
; control-list packet or a tile. It owns the objects a draw needs, it
; joins the SPIR-V front end's two plans into one pipeline, and it hands
; the backend seam ONE closed draw.
;
; Read from the Vulkan specification:
;   .../chapters/pipelines.html      graphics pipeline creation, the
;                                    shader stages, and which state a
;                                    pipeline owns
;   .../chapters/fxvertex.html       vertex input bindings, attributes
;                                    and the formats they may take
;   .../chapters/renderpass.html     attachments, subpasses, load and
;                                    store operations, framebuffers
;   .../chapters/drawing.html        vkCmdDraw, the primitive topologies
;                                    and the instancing rules
;   .../chapters/resources.html      buffers, their usage flags and
;                                    their memory requirements
; No implementation source was consulted or translated.
;
; ======================================================================
;  WHAT THIS SLICE IMPLEMENTS
; ======================================================================
;   * sixteen public vertex-buffer binding slots at vertex or instance rate
;   * one to four binary32 attributes, plus normalized byte formats when
;     the selected backend converts them to floating point
;   * TRIANGLE_LIST, TRIANGLE_STRIP and capability-gated TRIANGLE_FAN, LINE_LIST and LINE_STRIP
;     with capability-gated primitive restart on strips and fans
;   * one viewport and one scissor; either, both or neither may be dynamic
;   * VK_POLYGON_MODE_FILL, VK_CULL_MODE_NONE, backend-supported depth bias, line width
;     1.0, no depth clamp, no rasteriser discard
;   * one sample, no sample shading, no alpha to coverage
;   * one colour attachment, every channel written, with blending either
;     disabled or straight source-over (SRC_ALPHA / ONE_MINUS_SRC_ALPHA,
;     ADD for colour and alpha)
;   * no depth-stencil state, no other dynamic state, no pipeline cache, no
;     derivative pipelines
;   * tile-local subpasses sharing their color/depth targets, forward regional
;     dependencies, CLEAR, DONT_CARE or capability-gated LOAD
;   * a pipeline layout of no descriptor sets and at most one push
;     constant range, in the fragment stage, at offset 0, of 16 bytes
;
; Everything else is refused with a real code and a whole sentence.

XIncludeFile "Anvil/Graphics/Vulkan/vk_command.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_descriptor.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_ir.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv_ir_adapter.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_ir.pbi"
Declare.i avkSpirvModels(*code, bytes.i)
Declare avkBatchDescriptorRefs(descriptorSet.i, delta.i)
Declare avkBatchBufferRefs(handle.i, delta.i)

#ANVIL_VK_MAX_SHADER_IRS = 8                ; of them vertex and fragment modules, which keep a typed graph
#ANVIL_VK_MAX_RENDER_PASSES = 4
#ANVIL_VK_MAX_IMAGE_VIEWS = 4 + #ANVIL_VK_SPRITE_RESOURCE_SLOTS + #ANVIL_VK_RENDER_TARGET_SLOTS + #ANVIL_VK_GENERAL_IMAGE_VIEWS
#ANVIL_VK_MAX_FRAMEBUFFERS = 4 + #ANVIL_VK_RENDER_TARGET_SLOTS

; ----------------------------------------------------------------------
;  SHADER MODULES. One module owns one verified, immutable typed IR image.
;
;  The legacy coordinate/vertex plan remains beside it until typed IR can
;  represent gl_Position and multiple stores. Fragment compilation never
;  reads parser globals: it consumes the slot-owned IR below. `valid` and the
;  matching generation are published before the handle and invalidated on
;  destroy, so a recycled module slot cannot expose yesterday's semantics.
; ----------------------------------------------------------------------
Global Dim avkShLive.a[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShGen.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShDev.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkShIr.AvkSpirvIrStorage[#ANVIL_VK_MAX_SHADER_IRS + 1]
CompilerEndIf
Global Dim avkShIrGen.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShCode.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]            ; the host block of a compute module's words
Global Dim avkShStage.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShWords.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkShInstr.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
CompilerEndIf

; ----------------------------------------------------------------------
;  PIPELINE LAYOUTS, RENDER PASSES, IMAGE VIEWS, FRAMEBUFFERS
; ----------------------------------------------------------------------
Global Dim avkLayLive.a[#ANVIL_VK_MAX_LAYOUTS + 1]
Global Dim avkLayGen.i[#ANVIL_VK_MAX_LAYOUTS + 1]
Global Dim avkLayDev.i[#ANVIL_VK_MAX_LAYOUTS + 1]
; The schemas of its sets, and its push ranges as two numbers: twelve bits a
; stage (offset and size in words), compute in the second. Equal numbers mean
; identical ranges, which is what Vulkan's layout compatibility asks for.
Global Dim avkLayPushKey.i[(#ANVIL_VK_MAX_LAYOUTS + 1) * 2]
Global Dim avkLaySetCount.i[#ANVIL_VK_MAX_LAYOUTS + 1]
Global Dim avkLaySchema.i[(#ANVIL_VK_MAX_LAYOUTS + 1) * #ANVIL_VK_MAX_BOUND_SETS]

CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkRpDev.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
CompilerEndIf
; Compatibility snapshots outlive the original pass. Each supported subpass
; references the same attachments. Layouts and load/store operations may differ
; between compatible passes. Dependencies are retained in declaration order.
#ANVIL_VK_MAX_SUBPASS_DEPENDENCIES = 32
Structure AvkRenderPassSignature Align #PB_Structure_AlignC
  colorTargetCount.i
  samples.i
  depthFormat.i
  depthFlags.i
  format.i
  attachmentFlags.i
  subpassFlags.i
  subpassCount.i
  dependencyCount.i
  dependencies.l[#ANVIL_VK_MAX_SUBPASS_DEPENDENCIES * 7]
  extraColorFormat.l[#ANVIL_VK_MAX_COLOR_TARGETS-1]
EndStructure
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkRpSignature.AvkRenderPassSignature[#ANVIL_VK_MAX_RENDER_PASSES + 1]
  Global Dim avkFbSignature.AvkRenderPassSignature[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
  Structure AvkRenderPassColorAttachment Align #PB_Structure_AlignC
    attachment.i
    initialLayout.i
    finalLayout.i
    loadOp.i
    storeOp.i
    format.i
    resolveAttachment.i
    resolveInitialLayout.i
    resolveFinalLayout.i
    resolveClear.a
  EndStructure
  Structure AvkRenderPassColors Align #PB_Structure_AlignC
    targets.AvkRenderPassColorAttachment[#ANVIL_VK_MAX_COLOR_TARGETS]
  EndStructure
  Global Dim avkRpColors.AvkRenderPassColors[#ANVIL_VK_MAX_RENDER_PASSES + 1]
  Global Dim avkRpDepthIndex.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
CompilerEndIf

Global Dim avkIvLive.a[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvGen.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvDev.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvLayerCount.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvBaseLayer.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvBaseMip.a[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvMipCount.a[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvImage.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvImgSlot.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvInFlight.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvType.a[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvFormat.i[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvSwizzle.l[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]
Global Dim avkIvAspect.a[#ANVIL_VK_MAX_IMAGE_VIEWS + 1]

; Samplers are target-neutral Vulkan state. The V3D backend will translate
; these values into its sampler-state record when the combined-image
; descriptor path lands; object ownership does not belong in that backend.
; A logical device consumes fresh slots in its own range and reuses freed
; slots from its own list. A zero owner marks a slot as available.
Global avkSampUsed.i                    ; so many places were ever taken; what came back since is a list
Global avkSampFreeHead.i
Global Dim avkSampFreeNext.u[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampGen.u[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampDev.a[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampMag.a[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampMin.a[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampMipFilter.a[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampMinLod.u[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampMaxLod.u[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampLodBias.w[#ANVIL_VK_MAX_SAMPLERS + 1]
Structure AnvilVkSamplerAddress
  u.a
  v.a
  w.a
  borderColor.a
EndStructure
Global Dim avkSampAddress.AnvilVkSamplerAddress[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampCompare.a[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampAniso.a[#ANVIL_VK_MAX_SAMPLERS + 1]
Global Dim avkSampPlain.a[#ANVIL_VK_MAX_SAMPLERS + 1]               ; coordinates in texels
Global Dim avkSampInFlight.l[#ANVIL_VK_MAX_SAMPLERS + 1]

CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkFbDev.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
  Global Dim avkFbView.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
  Global Dim avkFbDepthView.i[#ANVIL_VK_MAX_FRAMEBUFFERS+1]
  Global Dim avkFbViewHandle.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
  Global Dim avkFbW.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
  Global Dim avkFbH.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
  Global Dim avkFbInFlight.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
CompilerEndIf
; ----------------------------------------------------------------------
;  PIPELINES. The plan the backend compiles from.
; ----------------------------------------------------------------------
Global Dim avkPipeLive.a[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeGen.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeDev.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeKind.i[#ANVIL_VK_MAX_PIPELINES + 1] ; 0 graphics, 1 compute
; A pipeline owns the complete layout compatibility signature it was created
; against. It does not chase a pipeline-layout slot that may be destroyed and
; reused before an already-created pipeline is submitted.
Global Dim avkPipePushKey.i[((#ANVIL_VK_MAX_PIPELINES+#ANVIL_VK_GRAPHICS_PIPELINES) + 1) * 2]
Global Dim avkPipeSetCount.i[(#ANVIL_VK_MAX_PIPELINES+#ANVIL_VK_GRAPHICS_PIPELINES) + 1]
Global Dim avkPipeSchema.i[((#ANVIL_VK_MAX_PIPELINES+#ANVIL_VK_GRAPHICS_PIPELINES) + 1) * #ANVIL_VK_MAX_BOUND_SETS]
CompilerIf #ANVIL_VK_GENERAL = 0                      ; what the older way keeps of a graphics pipeline
  Global Dim avkPipeRestart.a[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeTopology.i[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeUniformBytes.i[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeSampleSet.i[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeSampleBinding.i[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeDiscard.a[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeDynamicBias.a[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeDynamicBlend.a[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeDynamicLineWidth.a[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeDynamicViewport.a[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeDynamicScissor.a[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeScissorX.i[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeScissorY.i[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeScissorW.i[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeScissorH.i[#ANVIL_VK_MAX_PIPELINES + 1]
  Global Dim avkPipeDepthCompare.i[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeDepthWrite.i[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeCullMode.i[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeFrontFace.i[#ANVIL_VK_MAX_PIPELINES+1]
  Global Dim avkPipeDisabledColor.a[#ANVIL_VK_MAX_PIPELINES + 1]
CompilerEndIf
Global Dim avkPipeCodeBase.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeCodeBytes.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeCodeMem.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeInFlight.i[#ANVIL_VK_MAX_PIPELINES + 1]

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Recording-time sampled-descriptor validation scratch. Closed submission
  ; owns one immutable sampled record per draw in avkFlightSample above.
  Global avkSampleStage.AnvilVkBackendSampledImage
CompilerEndIf
Procedure.i avkBufSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_BUFFER, #ANVIL_VK_MAX_BUFFERS)
  If s = 0 Or avkBufLive[s] = 0 Or avkBufGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkBufferViewSlot(view.i)
  Define s.i = avkTokenShape(view, #ANVIL_VK_TYPE_BUFFER_VIEW, #ANVIL_VK_MAX_BUFFER_VIEWS)
  If s = 0 Or avkBufferViews[s]\device = 0 Or avkBufferViews[s]\generation <> avkTokenGen(view) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkResolveTexelView(view.i, deviceSlot.i, descriptorType.i)
  Define s.i = avkBufferViewSlot(view)
  Define b.i, usage.i
  If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkDevSlot(avkBufferViews[s]\device) <> deviceSlot : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  b = avkBufSlot(avkBufferViews[s]\buffer)
  If b = 0 Or avkBufBound[b] = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If descriptorType = #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER
    usage = #VK_BUFFER_USAGE_UNIFORM_TEXEL_BUFFER_BIT
  ElseIf descriptorType = #VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER
    usage = #VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT
  Else
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If (avkBufUsage[b] & usage) = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ProcedureReturn s
EndProcedure

; Bytes of a texel for a buffer view, 0 if the device has no such view.
Procedure.i avkTexelViewBytes(format.i)
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define info.AnvilVkFormatInfo
    If avkBackendFormatInfo(format, @info) = 0 Or info\blockW > 1 Or (info\flags & (#ANVIL_VK_FORMAT_DEPTH | #ANVIL_VK_FORMAT_SRGB)) : ProcedureReturn 0 : EndIf
    ProcedureReturn info\bytes
  CompilerElse
    ProcedureReturn avkUniformTexelBytes(format)
  CompilerEndIf
EndProcedure

; The live texel range behind a buffer view, in the record a sampled image
; uses. A one-dimensional texture carries its length in the width field and,
; above 14 bits, in the height field.
Procedure.i avkTexelBufferSnapshot(view.i, deviceSlot.i, *out.AnvilVkBackendSampledImage, *refs.AnvilVkSampledImageReferences)
  Define s.i = avkResolveTexelView(view, deviceSlot, #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER), bytes.i, texels.i
  If s < 1 : s = avkResolveTexelView(view, deviceSlot, #VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER) : EndIf
  If s < 1 : ProcedureReturn 0 : EndIf
  Define k.i
  For k = 0 To SizeOf(AnvilVkBackendSampledImage) - 8 Step 8 : PokeI(*out + k, 0) : Next
  bytes = avkTexelViewBytes(avkBufferViews[s]\format)
  If bytes = 0 : ProcedureReturn 0 : EndIf
  texels = avkBufferViews[s]\bytes / bytes
  If texels < 1 Or texels > #ANVIL_VK_MAX_TEXEL_BUFFER_ELEMENTS : ProcedureReturn 0 : EndIf
  *out\base = AnvilVkBufferAddress(avkBufferViews[s]\buffer) + avkBufferViews[s]\offset
  If *out\base = avkBufferViews[s]\offset Or *out\base % #ANVIL_VK_TEXEL_BUFFER_ALIGNMENT : ProcedureReturn 0 : EndIf
  *out\bytes = texels * bytes : *out\texels = texels
  *out\cacheBase = *out\base : *out\cacheBytes = *out\bytes
  *out\width = texels & $3FFF : *out\height = texels >> 14
  *out\format = avkImageStorageFormat(avkBufferViews[s]\format) : *out\tiling = #VK_IMAGE_TILING_LINEAR
  *out\layout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
  *out\baseMip = 0 : *out\maxMip = 0 : *out\minLod = 0 : *out\maxLod = 0 : *out\lodBias = 0 : *out\mipFilter = 0
  If *refs : *refs\buffer = avkBufferViews[s]\buffer : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkShSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_SHADER_MODULE, #ANVIL_VK_MAX_SHADER_MODULES)
  If s = 0 Or avkShLive[s] = 0 Or avkShGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkLaySlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_PIPELINE_LAYOUT, #ANVIL_VK_MAX_LAYOUTS)
  If s = 0 Or avkLayLive[s] = 0 Or avkLayGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkIvSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_IMAGE_VIEW, #ANVIL_VK_MAX_IMAGE_VIEWS)
  If s = 0 Or avkIvLive[s] = 0 Or avkIvGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkSamplerSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_SAMPLER, #ANVIL_VK_MAX_SAMPLERS)
  If s = 0 Or avkSampDev[s] = 0 Or avkSampGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

; Descriptor-side views of the two object tables owned here. Returning the
; device SLOT makes zero the complete stale-handle answer and lets the
; descriptor owner compare all objects without retaining private table slots.
Procedure.i avkDescImageViewDevice(view.i)
  Define s.i
  s = avkIvSlot(view)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkIvDev[s]
EndProcedure

Procedure.i avkDescImageViewImage(view.i)
  Define s.i
  Define image.i
  s = avkIvSlot(view)
  If s = 0 : ProcedureReturn 0 : EndIf
  image = avkIvImage[s]
  If avkImgSlot(image) <> avkIvImgSlot[s] : ProcedureReturn 0 : EndIf
  ProcedureReturn image
EndProcedure

Procedure.i avkDescImageViewRange(view.i,*baseMip,*layer)
  Define s.i=avkIvSlot(view)
  If s=0 : ProcedureReturn 0 : EndIf
  PokeI(*baseMip,avkIvBaseMip[s]) : PokeI(*layer,avkIvBaseLayer[s])
  ProcedureReturn avkIvMipCount[s]
EndProcedure

Declare avkGeneralSnapshot(iv.i, *out.AnvilVkBackendSampledImage)
; What only the view knows, and all of a general image.
Procedure avkDescViewState(view.i, *out.AnvilVkBackendSampledImage)
  Define s.i=avkIvSlot(view)
  *out\swizzle=avkIvSwizzle[s] : *out\samples=avkImgSamples[avkIvImgSlot[s]]
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralSnapshot(s,*out)
  CompilerEndIf
EndProcedure
Procedure.i avkDescImageViewLayers(view.i)
  Define s.i=avkIvSlot(view)
  If s=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkIvLayerCount[s]
EndProcedure

Procedure.i avkDescSamplerDevice(sampler.i)
  Define s.i
  s = avkSamplerSlot(sampler)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkSampDev[s]
EndProcedure

Procedure.i avkDescSamplerMagFilter(sampler.i)
  Define s.i
  s = avkSamplerSlot(sampler)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkSampMag[s]
EndProcedure

Procedure.i avkDescSamplerMinFilter(sampler.i)
  Define s.i
  s = avkSamplerSlot(sampler)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkSampMin[s]
EndProcedure

Procedure avkDescSamplerState(sampler.i, *out.AnvilVkBackendSampledImage)
  Define s.i = avkSamplerSlot(sampler)
  If s = 0 : ProcedureReturn : EndIf
  *out\magFilter = avkSampMag[s]
  *out\minFilter = avkSampMin[s]
  *out\mipFilter = avkSampMipFilter[s]
  *out\minLod = avkSampMinLod[s]
  *out\maxLod = avkSampMaxLod[s]
  *out\lodBias = avkSampLodBias[s]
  *out\hasAddressModes = 1
  *out\addressModeU = avkSampAddress[s]\u
  *out\addressModeV = avkSampAddress[s]\v
  *out\addressModeW = avkSampAddress[s]\w
  *out\borderColor = avkSampAddress[s]\borderColor
  *out\compareOp = avkSampCompare[s] : *out\unnormalized = avkSampPlain[s] : *out\aniso = avkSampAniso[s]
EndProcedure

; ======================================================================
;  SAMPLERS -- the object/lifecycle half of the sampled-image path
; ======================================================================
; Convert binary32 to a magnitude in 8-bit fixed-point units, rounding to
; nearest. Callers clamp this magnitude to the packet field width.
Procedure.i avkLodMagnitude(bits.i)
  Define exponent.i=((bits >> 23) & 255)-127
  If exponent<-9 : ProcedureReturn 0 : EndIf
  If exponent>7 : ProcedureReturn $8000 : EndIf
  Define shift.i=15-exponent
  ProcedureReturn (((bits & $7FFFFF) | $800000) + (1 << (shift-1))) >> shift
EndProcedure

Procedure.i AnvilVkSamplerCreate(device.i, *ci.VkSamplerCreateInfo, *out)
  Define d.i
  Define s.i,minLodBits.i,maxLodBits.i,biasBits.i,usesBorder.i,nativeLod.i=1, last.i
  CompilerIf #ANVIL_VK_GENERAL = 0
    nativeLod=avkNativeSamplerLod()
  CompilerEndIf
  If *ci = 0 Or *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (*ci\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateSampler was given a VkSamplerCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO.")
  EndIf
  If (*ci\pNext <> 0 And #ANVIL_VK_GENERAL = 0) Or (*ci\flags & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateSampler was given a pNext chain or creation flags (Anvil code -20005, unsupported sampler extension); use the core structure with pNext null and flags zero.")
  EndIf
  If Not ((*ci\magFilter & $FFFFFFFF) = #VK_FILTER_NEAREST Or (*ci\magFilter & $FFFFFFFF) = #VK_FILTER_LINEAR) Or Not ((*ci\minFilter & $FFFFFFFF) = #VK_FILTER_NEAREST Or (*ci\minFilter & $FFFFFFFF) = #VK_FILTER_LINEAR)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateSampler was given a minification or magnification filter outside VkFilter (Anvil code -20001, invalid filter); use VK_FILTER_NEAREST or VK_FILTER_LINEAR.")
  EndIf
  biasBits=avkU32(@*ci\mipLodBias)
  If (*ci\mipmapMode & $FFFFFFFF)>#VK_SAMPLER_MIPMAP_MODE_LINEAR Or (biasBits & $7FFFFFFF)>=$7F800000
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"vkCreateSampler received an invalid mip filter or LOD bias.")
  EndIf
  If nativeLod=0 And (*ci\mipmapMode<>#VK_SAMPLER_MIPMAP_MODE_NEAREST Or (biasBits & $7FFFFFFF)<>0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"This backend requires nearest mip mode and zero LOD bias.")
  EndIf
  minLodBits=avkU32(@*ci\minLod) : maxLodBits=avkU32(@*ci\maxLod)
  If (minLodBits & $7FFFFFFF)>$7F800000 Or (maxLodBits & $7FFFFFFF)>$7F800000
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"vkCreateSampler received a NaN LOD bound.")
  EndIf
  ; Compare IEEE-754 bounds by their ordered unsigned keys. This shared
  ; validation also runs in integer-only monitor and software builds.
  If (minLodBits & $7FFFFFFF)=0 : minLodBits=0 : EndIf
  If (maxLodBits & $7FFFFFFF)=0 : maxLodBits=0 : EndIf
  Define minKey.i=minLodBits ! $80000000,maxKey.i=maxLodBits ! $80000000
  If minLodBits & $80000000 : minKey=(~minLodBits) & $FFFFFFFF : EndIf
  If maxLodBits & $80000000 : maxKey=(~maxLodBits) & $FFFFFFFF : EndIf
  If minKey>maxKey
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"vkCreateSampler requires minLod no greater than maxLod.")
  EndIf
  If nativeLod=0 And ((minLodBits & $7FFFFFFF)<>0 Or (maxLodBits & $7FFFFFFF)<>0)
    ; Every image view exposes level zero only. With identical filters and
    ; zero inside the range, both minification and magnification use that level.
    If *ci\magFilter <> *ci\minFilter Or (minLodBits > 0 And minLodBits < $80000000) Or maxLodBits > $80000000
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateSampler requires matching filters and an LOD range containing zero when either LOD bound is nonzero.")
    EndIf
  EndIf
  last = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER : If #ANVIL_VK_GENERAL = 1 : last = #VK_SAMPLER_ADDRESS_MODE_MIRROR_CLAMP_TO_EDGE : EndIf
  If (*ci\addressModeU & $FFFFFFFF) > last Or (*ci\addressModeV & $FFFFFFFF) > last Or (*ci\addressModeW & $FFFFFFFF) > last
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateSampler requires a core Vulkan 1.0 address mode on each axis.")
  EndIf
  If *ci\addressModeU <> #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE Or *ci\addressModeV <> #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE Or *ci\addressModeW <> #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
    If avkBackendMoreCaps() & #ANVIL_VK_MORE_EQUAL_ADDRESS_MODES
      ; Images have two dimensions here, so W addresses nothing.
      If *ci\addressModeU <> *ci\addressModeV Or *ci\addressModeU = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER
        ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "This backend needs one address mode for U and V, and has no clamp to border.")
      EndIf
    ElseIf (avkBackendCaps() & #ANVIL_VK_CAP_SAMPLER_ADDRESS_MODES) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "This backend supports clamp-to-edge on all three sampler axes.")
    EndIf
  EndIf
  usesBorder = Bool(*ci\addressModeU = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER Or *ci\addressModeV = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER Or *ci\addressModeW = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER)
  If usesBorder <> 0
    If (*ci\borderColor & $FFFFFFFF) > #VK_BORDER_COLOR_INT_OPAQUE_WHITE
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateSampler requires a core border color when an axis uses clamp-to-border.")
    EndIf
  EndIf
  If *ci\anisotropyEnable <> #VK_FALSE And #ANVIL_VK_GENERAL = 0 : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkCreateSampler was asked for anisotropic filtering, which needs the samplerAnisotropy feature.") : EndIf
  If (*ci\compareEnable <> #VK_FALSE Or *ci\unnormalizedCoordinates <> #VK_FALSE) And #ANVIL_VK_GENERAL = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "This backend has no comparing samplers and no unnormalized coordinates.")
  EndIf
  If *ci\compareEnable <> #VK_FALSE And avkU32(@*ci\compareOp) > #VK_COMPARE_OP_ALWAYS : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateSampler was given a comparison outside VkCompareOp.") : EndIf
  If avkDevSamplerCount[d] >= #ANVIL_VK_DEVICE_SAMPLER_LIMIT : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  s = avkSampFreeHead
  If s <> 0
    avkSampFreeHead = avkSampFreeNext[s]
  Else
    If avkSampUsed >= #ANVIL_VK_MAX_SAMPLERS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
    avkSampUsed = avkSampUsed + 1 : s = avkSampUsed
  EndIf
  avkSampGen[s] = avkNextGen(avkSampGen[s])
  avkSampDev[s] = d
  avkDevSamplerCount[d] = avkDevSamplerCount[d] + 1
  avkSampMag[s] = *ci\magFilter & $FFFFFFFF
  avkSampMin[s] = *ci\minFilter
  avkSampMipFilter[s]=*ci\mipmapMode
  avkSampMinLod[s]=0 : avkSampMaxLod[s]=0 : avkSampLodBias[s]=0
  If nativeLod
    Define lod.i
    If (minLodBits & $80000000)=0
      lod=avkLodMagnitude(minLodBits) : If lod>3840 : lod=3840 : EndIf
      avkSampMinLod[s]=lod
    EndIf
    If (maxLodBits & $80000000)=0
      lod=avkLodMagnitude(maxLodBits) : If lod>3840 : lod=3840 : EndIf
      avkSampMaxLod[s]=lod
    EndIf
    lod=avkLodMagnitude(biasBits)
    If (biasBits & $80000000)
      avkSampLodBias[s]=-lod
    Else
      If lod>$7FFF : lod=$7FFF : EndIf
      avkSampLodBias[s]=lod
    EndIf
  EndIf
  avkSampAddress[s]\u = *ci\addressModeU
  avkSampAddress[s]\v = *ci\addressModeV
  avkSampAddress[s]\w = *ci\addressModeW
  avkSampAddress[s]\borderColor = #VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK
  If usesBorder <> 0
    avkSampAddress[s]\borderColor = *ci\borderColor
  EndIf
  avkSampCompare[s] = 0 : If *ci\compareEnable : avkSampCompare[s] = *ci\compareOp : EndIf
  avkSampPlain[s] = Bool(*ci\unnormalizedCoordinates)
  ; Up to 2, 4, 8 or 16 lookups a pixel: 1 to 4, or 0.
  avkSampAniso[s] = 0
  If *ci\anisotropyEnable And *ci\maxAnisotropy > 1.0 : avkSampAniso[s] = 1 + Bool(*ci\maxAnisotropy > 2.0) + Bool(*ci\maxAnisotropy > 4.0) + Bool(*ci\maxAnisotropy > 8.0) : EndIf
  avkSampInFlight[s] = 0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_SAMPLER, s, avkSampGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkSamplerDestroy(device.i, sampler.i)
  Define d.i
  Define s.i
  If sampler = #VK_NULL_HANDLE
    ProcedureReturn
  EndIf
  d = avkDevSlot(device)
  s = avkSamplerSlot(sampler)
  If s = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroySampler was given a VkSampler handle that is not live (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    ProcedureReturn
  EndIf
  If d = 0 Or avkSampDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroySampler was called through a device that does not own it (Anvil code -20003, wrong parent); destroy the sampler through the VkDevice that created it.")
    ProcedureReturn
  EndIf
  If avkSampInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroySampler was called while a submission is reading it (Anvil code -20004, resource in use); wait for the submission fence or call vkDeviceWaitIdle before destroying it.")
    ProcedureReturn
  EndIf
  avkSampDev[s] = 0
  avkDevSamplerCount[d] = avkDevSamplerCount[d] - 1
  avkSampFreeNext[s] = avkSampFreeHead
  avkSampFreeHead = s
EndProcedure

Procedure.i avkPipeSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_PIPELINE, #ANVIL_VK_MAX_PIPELINES)
  If s = 0 Or avkPipeLive[s] = 0 Or avkPipeGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

; ======================================================================
;  BUFFERS
; ======================================================================
Procedure.i AnvilVkBufferCreate(device.i, size.i, usage.i, sharing.i, *out)
  Define d.i
  Define s.i, address.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If size <= 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateBuffer was asked for a buffer of zero or negative bytes (Anvil code -20001, invalid argument); VkBufferCreateInfo.size must be greater than zero.")
  EndIf
  If sharing <> #VK_SHARING_MODE_EXCLUSIVE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateBuffer was asked for VK_SHARING_MODE_CONCURRENT (Anvil code -20005, unsupported sharing mode); there is one queue family on this device, so concurrent sharing has no second family to share with.")
  EndIf
  ; Every buffer can say its address: that usage needs nothing, and may be the only one.
  If #ANVIL_VK_GENERAL = 1 : address = usage & #VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT : usage = usage & ~address : EndIf
  If (usage = 0 And address = 0) Or (usage & (~(#VK_BUFFER_USAGE_UNIFORM_TEXEL_BUFFER_BIT | #VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT | #VK_BUFFER_USAGE_TRANSFER_SRC_BIT | #VK_BUFFER_USAGE_TRANSFER_DST_BIT | #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | #VK_BUFFER_USAGE_INDEX_BUFFER_BIT | #VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT | #VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT))) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateBuffer was asked for an unsupported usage; core 1.0 defines transfer, texel, uniform, storage, index, vertex and indirect buffer usages.")
  EndIf
  s = avkPlace(2, @avkBufLive[0], 1, #ANVIL_VK_MAX_BUFFERS)
  If s > #ANVIL_VK_MAX_BUFFERS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkBufGen[s] = avkNextGen(avkBufGen[s])
  avkBufLive[s] = 1
  avkBufDev[s] = d
  avkBufSize[s] = size
  avkBufUsage[s] = usage
  avkBufMemSlot[s] = 0
  avkBufMemOffset[s] = 0
  avkBufBound[s] = 0
  avkBufInFlight[s] = 0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_BUFFER, s, avkBufGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkBufferSize(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkBufSize[s]
EndProcedure

; What it is said to need of an allocation. A shader reads and writes up to sixteen
; bytes at once and only asks whether the first is inside, so the last sixteen are the
; buffer's as a whole.
Procedure.i avkBufferMemoryBytes(s.i)
  ProcedureReturn (avkBufSize[s] + 15) & ~15
EndProcedure

; A buffer's alignment is the page granularity the backend reports, the
; same rule an image follows: the GPU reaches both through one page
; table, so both are placed on a page.
Procedure.i AnvilVkBufferAlignment(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkBackendImageAlignment()
EndProcedure

Procedure.i AnvilVkBufferAddress(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 Or avkBufBound[s] = 0 : ProcedureReturn 0 : EndIf
  If avkHeapReady = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkHeapBase + avkMemOffset[avkBufMemSlot[s]] + avkBufMemOffset[s]
EndProcedure

Procedure.i AnvilVkBufferBindMemory(device.i, buffer.i, memory.i, memoryOffset.i)
  Define d.i
  Define s.i
  Define m.i
  Define align.i
  d = avkDevSlot(device)
  s = avkBufSlot(buffer)
  m = avkMemSlot(memory)
  If d = 0 Or s = 0 Or m = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkBufDev[s] <> d Or avkMemDev[m] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkBindBufferMemory was given a buffer and an allocation that do not both belong to the VkDevice it was called on (Anvil code -20003, wrong parent); bind a buffer to memory allocated from the same device.")
  EndIf
  If avkBufInFlight[s] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkBufBound[s] <> 0 Or avkBufMemOffset[s] = #ANVIL_VK_RELEASED_BINDING
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkBindBufferMemory was called on a buffer that is already bound (Anvil code -20004, already bound); a non-sparse buffer may be bound exactly once, and rebinding is not a way to move it.")
  EndIf
  align = avkBackendImageAlignment()
  If align < 1 Or (memoryOffset % align) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindBufferMemory was given a memoryOffset that is not a multiple of the alignment vkGetBufferMemoryRequirements reported (Anvil code -20001, misaligned bind); round the offset up to VkMemoryRequirements.alignment before binding.")
  EndIf
  If memoryOffset < 0 Or memoryOffset > avkMemSize[m]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindBufferMemory was given a memoryOffset outside the allocation (Anvil code -20001, offset out of range); the offset must be inside the VkDeviceMemory it names.")
  EndIf
  If (((avkMemSize[m] + 15) & ~15) - memoryOffset) < avkBufferMemoryBytes(s)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindBufferMemory was asked to place a buffer past the end of its allocation (Anvil code -20001, allocation too small); VkMemoryRequirements.size bytes must fit between memoryOffset and the end of the VkDeviceMemory.")
  EndIf
  If (avkResourceMemoryTypeBits(0) & (1<<avkMemType[m]))=0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The allocation has an incompatible buffer memory type.") : EndIf
  avkBufMemSlot[s] = m
  avkBufMemOffset[s] = memoryOffset
  avkBufBound[s] = 1
  avkMemBinds[m] = avkMemBinds[m] + 1
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkBufferDestroy(device.i, buffer.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkBufSlot(buffer)
  If s = 0
    If buffer <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyBuffer was given a VkBuffer handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed. A buffer handle does not come back after it is destroyed, so check for a double destroy.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkBufDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyBuffer was called with a device that does not own this buffer (Anvil code -20003, wrong parent); nothing was destroyed. Destroy a buffer through the VkDevice that created it.")
    ProcedureReturn
  EndIf
  If avkBufInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyBuffer was called while a submitted command buffer still reads this buffer (Anvil code -20004, resource in use); nothing was destroyed. Wait on the submission's fence with vkWaitForFences, or call vkDeviceWaitIdle, before destroying it.")
    ProcedureReturn
  EndIf
  If avkBufBound[s] <> 0
    avkMemBinds[avkBufMemSlot[s]] = avkMemBinds[avkBufMemSlot[s]] - 1
  EndIf
  avkBufLive[s] = 0
  avkBufBound[s] = 0
EndProcedure

Procedure.i avkTransferBufferResolve(buffer.i, deviceSlot.i, usage.i, offset.i, bytes.i, *baseOut)
  Define b.i
  Define base.i
  If *baseOut <> 0 : PokeI(*baseOut, 0) : EndIf
  b = avkBufSlot(buffer)
  If b = 0 Or avkBufDev[b] <> deviceSlot Or avkBufBound[b] = 0 : ProcedureReturn 0 : EndIf
  If (avkBufUsage[b] & usage) = 0 : ProcedureReturn 0 : EndIf
  If offset < 0 Or bytes < 1 Or offset >= avkBufSize[b] Or bytes > (avkBufSize[b] - offset) : ProcedureReturn 0 : EndIf
  base = AnvilVkBufferAddress(buffer)
  If base = 0 : ProcedureReturn 0 : EndIf
  If *baseOut <> 0 : PokeI(*baseOut, base + offset) : EndIf
  ProcedureReturn 1
EndProcedure

Procedure avkCopyBufferRetain(c.i)
  Define o.i
  Define b.i
  o = avkCbOpHead[c]
  While o <> 0
    If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE Or avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_FILL_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_UPDATE_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_BUFFER_BARRIER Or avkOpKind[o]=#ANVIL_VK_OP_PACKED_COPY Or avkOpKind[o]=#ANVIL_VK_OP_MIP_TRANSFER
      b = avkBufSlot(avkOpBuffer[o])
      If b <> 0
        avkBufInFlight[b] = avkBufInFlight[b] + 1
        avkMemInFlight[avkBufMemSlot[b]] = avkMemInFlight[avkBufMemSlot[b]] + 1
      EndIf
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER
        b = avkBufSlot(avkOpDstBuffer[o])
        If b <> 0
          avkBufInFlight[b] = avkBufInFlight[b] + 1
          avkMemInFlight[avkBufMemSlot[b]] = avkMemInFlight[avkBufMemSlot[b]] + 1
        EndIf
      EndIf
    EndIf
    o = avkOpNext[o]
  Wend
EndProcedure

Procedure avkCopyBufferRelease(c.i)
  Define o.i
  Define b.i
  o = avkCbOpHead[c]
  While o <> 0
    If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE Or avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_FILL_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_UPDATE_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_BUFFER_BARRIER Or avkOpKind[o]=#ANVIL_VK_OP_PACKED_COPY Or avkOpKind[o]=#ANVIL_VK_OP_MIP_TRANSFER
      b = avkBufSlot(avkOpBuffer[o])
      If b <> 0
        If avkBufInFlight[b] > 0 : avkBufInFlight[b] = avkBufInFlight[b] - 1 : EndIf
        If avkMemInFlight[avkBufMemSlot[b]] > 0 : avkMemInFlight[avkBufMemSlot[b]] = avkMemInFlight[avkBufMemSlot[b]] - 1 : EndIf
      EndIf
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER
        b = avkBufSlot(avkOpDstBuffer[o])
        If b <> 0
          If avkBufInFlight[b] > 0 : avkBufInFlight[b] = avkBufInFlight[b] - 1 : EndIf
          If avkMemInFlight[avkBufMemSlot[b]] > 0 : avkMemInFlight[avkBufMemSlot[b]] = avkMemInFlight[avkBufMemSlot[b]] - 1 : EndIf
        EndIf
      EndIf
    EndIf
    o = avkOpNext[o]
  Wend
EndProcedure

; ----------------------------------------------------------------------
;  THE SEAM vk_descriptor.pbi DECLARED. Buffer questions,
;  answered here because the buffer objects live in this file and the
;  descriptor objects are included before it and must not reach into it.
; ----------------------------------------------------------------------
Procedure.i avkDescBufferLive(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 Or avkBufBound[s] = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkDescBufferUniform(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 : ProcedureReturn 0 : EndIf
  If (avkBufUsage[s] & #VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkDescBufferStorage(buffer.i)
  Define s.i = avkBufSlot(buffer)
  If s = 0 : ProcedureReturn 0 : EndIf
  If (avkBufUsage[s] & #VK_BUFFER_USAGE_STORAGE_BUFFER_BIT) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkDescBufferSize(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkBufSize[s]
EndProcedure

Procedure.i avkDescBufferAddress(buffer.i)
  ProcedureReturn AnvilVkBufferAddress(buffer)
EndProcedure

Procedure.i avkDescBufferDevice(buffer.i)
  Define s.i
  s = avkBufSlot(buffer)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkBufDev[s]
EndProcedure

Procedure avkComputeBufferRefs(bufferSlot.i, memorySlot.i, delta.i)
  If bufferSlot : avkBufInFlight[bufferSlot] = avkBufInFlight[bufferSlot] + delta : EndIf
  If memorySlot : avkMemInFlight[memorySlot] = avkMemInFlight[memorySlot] + delta : EndIf
EndProcedure

; A module as it is, to be compiled with the pipeline, when the entry point and
; the specialization constants are known.
Procedure.i avkShaderModuleKeep(d.i, *code, bytes.i, *out)
  Define s.i
  s = avkPlace(9, @avkShLive[0], 1, #ANVIL_VK_MAX_SHADER_MODULES)
  If s > #ANVIL_VK_MAX_SHADER_MODULES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkShCode[s] = avkHostAlloc(bytes)
  If avkShCode[s] = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkCopyRecordedData(avkHostAddress(avkShCode[s]), *code, bytes)
  avkShGen[s] = avkNextGen(avkShGen[s]) : avkShIrGen[s] = 0
  avkShDev[s] = d : avkShStage[s] = #SpvExecutionModelGLCompute
  avkShWords[s] = bytes / 4
  CompilerIf #ANVIL_VK_GENERAL = 0 : avkShInstr[s] = 0 : CompilerEndIf
  avkShLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_SHADER_MODULE, s, avkShGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkShaderModuleCreate(device.i, *code, bytes.i, *out)
  Define d.i
  Define rc.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  rc = avkSpirvModels(*code, bytes)
  If rc < 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateShaderModule was not given a whole SPIR-V module in this machine's byte order.")
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 0
    If (rc & (1 << #SpvExecutionModelGLCompute)) = 0 : ProcedureReturn avkOlderShaderModule(d, *code, bytes, *out) : EndIf
    If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) = 0
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkCreateShaderModule was given a compute shader, and this device has no compute queue.")
    EndIf
  CompilerEndIf
  ProcedureReturn avkShaderModuleKeep(d, *code, bytes, *out)
EndProcedure

Procedure AnvilVkShaderModuleDestroy(device.i, module.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkShSlot(module)
  If s = 0
    If module <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyShaderModule was given a VkShaderModule handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkShDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyShaderModule was called with a device that does not own this module (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 0
    If s <= #ANVIL_VK_MAX_SHADER_IRS : avkShIr[s]\valid = 0 : EndIf
  CompilerEndIf
  avkHostFree(avkShCode[s]) : avkShCode[s] = 0
  avkShIrGen[s] = 0
  avkShLive[s] = 0
EndProcedure

; ======================================================================
;  PIPELINE LAYOUT
; ======================================================================
; Which entry of the push key a stage has: vertex, the tessellation and geometry
; stages, fragment, compute.
Procedure.i avkPushRangeOf(key0.i, key1.i, stage.i)
  Define n.i
  If stage = #VK_SHADER_STAGE_COMPUTE_BIT : ProcedureReturn key1 & $FFF : EndIf
  While (stage >> n) > 1 : n = n + 1 : Wend
  ProcedureReturn (key0 >> (n * 12)) & $FFF
EndProcedure
; How many bytes from the block's start a stage may read.
Procedure.i avkLayPushBytesOf(lay.i, stage.i)
  Define r.i = avkPushRangeOf(avkLayPushKey[lay * 2], avkLayPushKey[lay * 2 + 1], stage)
  If (r & 63) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn ((r >> 6) + (r & 63)) * 4
EndProcedure

Procedure.i AnvilVkPipelineLayoutCreate(device.i, setCount.i, *setLayouts, pushCount.i, *ranges, *out)
  Define d.i, s.i, n.i, k.i, dsl.i, key0.i, key1.i, stages.i, offset.i, size.i, word.i, *range.VkPushConstantRange
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If setCount<0 Or setCount>#ANVIL_VK_MAX_BOUND_SETS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The pipeline layout exceeds maxBoundDescriptorSets (Anvil code -20001, too many sets).")
  EndIf
  If (setCount And *setLayouts=0) Or (pushCount And *ranges=0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  For n=0 To setCount-1
    dsl=PeekI(*setLayouts+n*8)
    If avkSetLayoutSchema(dsl)=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If AnvilVkSetLayoutDeviceSlotOf(dsl)<>d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER,"A descriptor set layout belongs to another device.")
    EndIf
  Next
  For n=0 To pushCount-1
    *range=*ranges+n*SizeOf(VkPushConstantRange)
    stages=*range\stageFlags & $FFFFFFFF : offset=avkU32(@*range\offset) : size=avkU32(@*range\size)
    If stages=#VK_SHADER_STAGE_ALL : stages=#VK_SHADER_STAGE_ALL_GRAPHICS | #VK_SHADER_STAGE_COMPUTE_BIT : EndIf
    If stages=0 Or (stages & ~(#VK_SHADER_STAGE_ALL_GRAPHICS | #VK_SHADER_STAGE_COMPUTE_BIT))
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"A push constant range names no stage, or one Vulkan 1.0 does not have (Anvil code -20001, invalid stages).")
    EndIf
    If (offset & 3) Or (size & 3) Or size=0 Or offset>=#ANVIL_VK_PUSH_WORDS*4 Or size>#ANVIL_VK_PUSH_WORDS*4-offset
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"A push constant range is empty, not made of whole words, or reaches past maxPushConstantsSize (Anvil code -20001, invalid range).")
    EndIf
    word=((offset/4)<<6) | (size/4)
    For k=0 To 5
      If (stages & (1<<k))=0 : Continue : EndIf
      If avkPushRangeOf(key0,key1,1<<k)
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Two push constant ranges name the same stage (Anvil code -20001, invalid ranges).")
      EndIf
      If k=5 : key1=word : Else : key0=key0 | (word<<(k*12)) : EndIf
    Next
  Next
  s = avkPlace(3, @avkLayLive[0], 1, #ANVIL_VK_MAX_LAYOUTS)
  If s > #ANVIL_VK_MAX_LAYOUTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkLayGen[s] = avkNextGen(avkLayGen[s])
  avkLayDev[s] = d : avkLaySetCount[s] = setCount
  avkLayPushKey[s * 2] = key0 : avkLayPushKey[s * 2 + 1] = key1
  For n=0 To #ANVIL_VK_MAX_BOUND_SETS-1
    avkLaySchema[s*#ANVIL_VK_MAX_BOUND_SETS+n]=0
    If n<setCount
      avkLaySchema[s*#ANVIL_VK_MAX_BOUND_SETS+n]=avkSetLayoutSchema(PeekI(*setLayouts+n*8))
      avkSchemaHold(avkLaySchema[s*#ANVIL_VK_MAX_BOUND_SETS+n])
    EndIf
  Next
  avkLayLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_PIPELINE_LAYOUT, s, avkLayGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkPipelineLayoutDestroy(device.i, layout.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkLaySlot(layout)
  If s = 0
    If layout <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyPipelineLayout was given a VkPipelineLayout handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkLayDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyPipelineLayout was called with a device that does not own this layout (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  For d=0 To avkLaySetCount[s]-1 : avkSchemaDrop(avkLaySchema[s*#ANVIL_VK_MAX_BOUND_SETS+d]) : Next
  avkLayLive[s] = 0
EndProcedure

; Is what is bound in a slot compatible with this layout for sets 0 to last?
Procedure.i avkBoundMatches(bound.i,*pushKey,*schemas,count.i,last.i)
  Define n.i
  If last>=count Or avkCbDescPushKey[bound*2]<>PeekI(*pushKey) Or avkCbDescPushKey[bound*2+1]<>PeekI(*pushKey+8) : ProcedureReturn 0 : EndIf
  For n=0 To last
    If avkCbDescPrefix[bound*#ANVIL_VK_MAX_BOUND_SETS+n]<>PeekI(*schemas+n*8) : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure
; The set a pipeline would use at a number, or 0 when none compatible is bound.
Procedure.i avkSetForPipe(c.i,point.i,p.i,setNumber.i)
  Define bound.i=avkBoundSetSlot(c,point,setNumber)
  If avkCbDescSet[bound]=0 : ProcedureReturn 0 : EndIf
  If avkBoundMatches(bound,@avkPipePushKey[p*2],@avkPipeSchema[p*#ANVIL_VK_MAX_BOUND_SETS],avkPipeSetCount[p],setNumber)=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkCbDescSet[bound]
EndProcedure

; A pipeline holds its layout's schemas and push ranges, not the layout.
Procedure avkPipeTakeLayout(p.i,lay.i)
  Define n.i
  avkPipePushKey[p*2]=avkLayPushKey[lay*2] : avkPipePushKey[p*2+1]=avkLayPushKey[lay*2+1] : avkPipeSetCount[p]=avkLaySetCount[lay]
  For n=0 To #ANVIL_VK_MAX_BOUND_SETS-1
    avkPipeSchema[p*#ANVIL_VK_MAX_BOUND_SETS+n]=avkLaySchema[lay*#ANVIL_VK_MAX_BOUND_SETS+n]
    avkSchemaHold(avkPipeSchema[p*#ANVIL_VK_MAX_BOUND_SETS+n])
  Next
EndProcedure
Procedure avkPipeDropLayout(p.i)
  Define n.i
  For n=0 To #ANVIL_VK_MAX_BOUND_SETS-1
    avkSchemaDrop(avkPipeSchema[p*#ANVIL_VK_MAX_BOUND_SETS+n]) : avkPipeSchema[p*#ANVIL_VK_MAX_BOUND_SETS+n]=0
  Next
EndProcedure

Declare.i avkGeneralContinuation(device.i, renderPass.i, *out)
Declare.i avkGeneralTargetPitch(device.i, renderPass.i, framebuffer.i, width.i, height.i)
Procedure.i AnvilVkRenderPassContinuationCreate(device.i, renderPass.i, *out)
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkGeneralContinuation(device, renderPass, *out)
  CompilerElse
    Define rc.i=avkCreatePreservingAttachments(device,renderPass,*out)
    If rc=#VK_SUCCESS
      avkRenderPassSignatureCopy(@avkRpSignature[avkRpSlot(PeekI(*out))],@avkRpSignature[avkRpSlot(renderPass)])
    EndIf
    ProcedureReturn rc
  CompilerEndIf
EndProcedure

; ======================================================================
;  IMAGE VIEW and FRAMEBUFFER
; ======================================================================
Declare.i avkGeneralViewCheck(img.i, type.i, format.i, layer.i, count.i, baseMip.i, mips.i)
Procedure.i avkCreateLayerView(device.i,image.i,viewType.i,format.i,*out,layer.i,count.i,baseMip.i,mips.i)
  Define d.i
  Define s.i
  Define img.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  img = avkImgSlot(image)
  If d = 0 Or img = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkImgDev[img] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkCreateImageView was given an image that belongs to a different VkDevice (Anvil code -20003, wrong parent); create the view on the device that created the image.")
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    s=avkGeneralViewCheck(img,viewType,format,layer,count,baseMip,mips) : If s<>#VK_SUCCESS : ProcedureReturn s : EndIf
  CompilerElse
    If layer<0 Or layer>=avkImgLayers[img] Or count<1 Or count>avkImgLayers[img]-layer : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If avkImgType[img] = #VK_IMAGE_TYPE_1D
      If viewType <> #VK_IMAGE_VIEW_TYPE_1D And viewType <> #VK_IMAGE_VIEW_TYPE_1D_ARRAY
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A one-dimensional image requires a one-dimensional view.")
      EndIf
      If (avkImgUsage[img] & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A transfer-only image cannot back an image view.")
      EndIf
    ElseIf viewType = #VK_IMAGE_VIEW_TYPE_1D Or viewType = #VK_IMAGE_VIEW_TYPE_1D_ARRAY
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A one-dimensional view requires a one-dimensional image.")
    EndIf
    Select viewType
      Case #VK_IMAGE_VIEW_TYPE_1D, #VK_IMAGE_VIEW_TYPE_2D
        If count<>1 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"A non-array view covers one image layer.") : EndIf
      Case #VK_IMAGE_VIEW_TYPE_1D_ARRAY, #VK_IMAGE_VIEW_TYPE_2D_ARRAY
        If avkImageLayerLimit(format,avkImgUsage[img])=1 : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"This format and usage do not support array views.") : EndIf
      Default
        ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"Unsupported image view type.")
    EndSelect
    If baseMip<0 Or baseMip>=avkImgLevels[img] Or mips<1 Or mips>avkImgLevels[img]-baseMip
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The image view's mip range exceeds the image.")
    EndIf
    If format<>avkImgFormat[img]
      ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED,"This image view must match the format of its image.")
    EndIf
  CompilerEndIf
  s = avkPlace(4, @avkIvLive[0], 1, #ANVIL_VK_MAX_IMAGE_VIEWS)
  If s > #ANVIL_VK_MAX_IMAGE_VIEWS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkIvGen[s] = avkNextGen(avkIvGen[s])
  avkIvLive[s] = 1
  avkIvDev[s] = d
  avkIvLayerCount[s]=count : avkIvBaseLayer[s]=layer
  avkIvBaseMip[s]=baseMip : avkIvMipCount[s]=mips
  avkIvImage[s] = image
  avkIvImgSlot[s] = img
  avkIvInFlight[s] = 0
  avkIvType[s]=viewType : avkIvFormat[s]=format : avkIvSwizzle[s]=0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_IMAGE_VIEW, s, avkIvGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkImageViewDestroy(device.i, view.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkIvSlot(view)
  If s = 0
    If view <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyImageView was given a VkImageView handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkIvDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyImageView was called with a device that does not own this view (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  If avkIvInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyImageView was called while a submission is using it as an attachment or sampled view (Anvil code -20004, resource in use); wait for the submission fence or call vkDeviceWaitIdle before destroying it.")
    ProcedureReturn
  EndIf
  avkIvLive[s] = 0
EndProcedure

; Read-only whole-target preflight for renderer adapters. It borrows no
; lifetime: the caller still externally synchronizes object changes, and
; command recording/submission independently revalidate their references.
; Current scanout adapters require a single linear BGRA8 colour attachment.
Procedure.i AnvilVkFramebufferTargetCheck(device.i, renderPass.i, framebuffer.i, width.i, height.i, pitch.i)
  Define d.i, rp.i, fb.i, iv.i, img.i, mem.i
  If width < 1 Or height < 1 Or pitch < 1 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    d = avkGeneralTargetPitch(device, renderPass, framebuffer, width, height)
    If d < 0 : ProcedureReturn d : EndIf : If d <> pitch : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    ProcedureReturn #VK_SUCCESS
  CompilerElse
    d = avkDevSlot(device) : rp = avkRpSlot(renderPass) : fb = avkFbSlot(framebuffer)
    If d = 0 Or rp = 0 Or fb = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If avkFbSignature[fb]\colorTargetCount<>1 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
    If avkFbDepthView[fb] : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
    If avkFbDev[fb] <> d Or avkRpDev[rp] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
    If avkIvSlot(avkFbViewHandle[fb]) <> avkFbView[fb]
      ProcedureReturn #ANVIL_VK_ERR_STATE
    EndIf
    If avkRenderPassSignatureEqual(@avkFbSignature[fb], @avkRpSignature[rp]) = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    iv = avkFbView[fb]
    img = avkImgSlot(avkIvImage[iv])
    If img = 0 Or img <> avkIvImgSlot[iv] Or avkImgBound[img] = 0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    mem = avkMemSlot(avkImgMemory[img])
    If mem = 0 Or mem <> avkImgMemSlot[img] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    If avkIvDev[iv] <> d Or avkImgDev[img] <> d Or avkMemDev[mem] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
    If avkImgTiling[img] <> #VK_IMAGE_TILING_LINEAR Or avkImgFormat[img] <> #VK_FORMAT_B8G8R8A8_UNORM
      ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
    EndIf
    If (avkImgUsage[img] & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If width <> avkFbW[fb] Or height <> avkFbH[fb] Or width <> avkImgW[img] Or height <> avkImgH[img] Or pitch <> avkImgPitch[img]
      ProcedureReturn #ANVIL_VK_ERR_ARGS
    EndIf
    If avkImgMemOffset[img] < 0 Or avkImgMemOffset[img] > avkMemSize[mem] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    If avkImgSize[img] > avkMemSize[mem] - avkImgMemOffset[img] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    If avkFbInFlight[fb] <> 0 Or avkIvInFlight[iv] <> 0 Or avkImgInFlight[img] <> 0 Or avkMemInFlight[mem] <> 0
      ProcedureReturn #ANVIL_VK_ERR_STATE
    EndIf
    ProcedureReturn #VK_SUCCESS
  CompilerEndIf
EndProcedure

; Positive row pitch on success, an explicit negative Anvil error on refusal.
; Resolve only enough of the live dependency graph to obtain the pitch, then
; reuse the complete target preflight. No output is guessed from width.
Procedure.i AnvilVkFramebufferTargetPitch(device.i, renderPass.i, framebuffer.i, width.i, height.i)
  Define fb.i, iv.i, img.i, pitch.i, rc.i
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkGeneralTargetPitch(device, renderPass, framebuffer, width, height)
  CompilerElse
    fb = avkFbSlot(framebuffer)
    If fb = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    iv = avkIvSlot(avkFbViewHandle[fb])
    If iv = 0 Or iv <> avkFbView[fb] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    img = avkImgSlot(avkIvImage[iv])
    If img = 0 Or img <> avkIvImgSlot[iv] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    pitch = avkImgPitch[img]
    rc = AnvilVkFramebufferTargetCheck(device, renderPass, framebuffer, width, height, pitch)
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
    ProcedureReturn pitch
  CompilerEndIf
EndProcedure

; ======================================================================
;  THE GRAPHICS PIPELINE
; ======================================================================

XIncludeFile "Anvil/Graphics/Vulkan/vk_compute.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_image_general.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_graphics.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_graphics_run.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_picture.pbi"

Procedure AnvilVkPipelineDestroy(device.i, pipeline.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkPipeSlot(pipeline)
  If s = 0
    If pipeline <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyPipeline was given a VkPipeline handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkPipeDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyPipeline was called with a device that does not own this pipeline (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  If avkPipeInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyPipeline was called while a submitted command buffer still uses this pipeline (Anvil code -20004, resource in use); nothing was destroyed. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkProgramRelease(s)
  CompilerElse
    If avkPipeKind[s] = 0 : avkBackendPipelineRelease(s) : Else : avkProgramRelease(s) : EndIf
  CompilerEndIf
  If avkPipeCodeMem[s] <> 0
    avkInternalFree(avkPipeCodeMem[s])
    avkPipeCodeMem[s] = 0
  EndIf
  avkPipeDropLayout(s)
  avkPipeLive[s] = 0
  avkPipeKind[s] = 0
  CompilerIf #ANVIL_VK_GENERAL = 0
    avkPipeRestart[s] = 0 : avkPipeTopology[s] = 0
    avkPipeDiscard[s] = 0
    avkPipeDynamicBias[s]=0
    avkPipeDynamicBlend[s] = 0
    avkPipeDynamicLineWidth[s] = 0
    avkPipeDynamicViewport[s] = 0
    avkPipeDynamicScissor[s] = 0
    avkPipeScissorX[s] = 0 : avkPipeScissorY[s] = 0
    avkPipeScissorW[s] = 0 : avkPipeScissorH[s] = 0
  CompilerEndIf
EndProcedure

Procedure.i AnvilVkPipelineCodeBase(pipeline.i)
  Define s.i
  s = avkPipeSlot(pipeline)
  If s : ProcedureReturn avkPipeCodeBase[s] : EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkGpCodeBase(pipeline)
  CompilerElse
    ProcedureReturn 0
  CompilerEndIf
EndProcedure

; ======================================================================
;  RECORDING A RENDER PASS
; ======================================================================
;  The five commands below record ONE render pass holding ONE draw. They
;  are void, exactly as the registry declares them, so a refusal moves
;  the command buffer to the invalid state and vkEndCommandBuffer reports
;  it - the same contract vkCmdClearColorImage already follows.

; Internal-only compute recording. These functions are intentionally absent
; from vk_api.pbi and vk_dispatch.pbi until the queue can execute CSD jobs.
Procedure AnvilVkCmdBindComputePipeline(commandBuffer.i, pipeline.i)
  Define c.i, p.i, d.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "compute pipeline bind needs a live command buffer.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "compute pipeline bind requires a recording command buffer.")
    ProcedureReturn
  EndIf
  p = avkPipeSlot(pipeline)
  If p = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "compute pipeline bind found a stale pipeline generation.")
    ProcedureReturn
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If avkPipeDev[p] <> d
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "compute pipeline belongs to another device.")
    ProcedureReturn
  EndIf
  If avkPipeKind[p] <> 1
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindPipeline was given a graphics pipeline for the compute bind point.")
    ProcedureReturn
  EndIf
  avkCbComputePipe[c] = pipeline
EndProcedure

; Bind sets firstSet to firstSet+count-1 at a bind point. Sets bound before stay
; bound where this layout agrees with theirs.
Procedure avkCmdBindSets(commandBuffer.i,bindPoint.i,layout.i,firstSet.i,count.i,*sets,dynamicCount.i,*dynamic)
  Define c.i=avkCmdSlot(commandBuffer),lay.i=avkLaySlot(layout),d.i,schemas.i
  Define n.i,k.i,handle.i,bound.i,owner.i,need.i,have.i
  If c=0
    avkFault(#ANVIL_VK_ERR_HANDLE,"Descriptor binding requires a live command buffer.") : ProcedureReturn
  EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Descriptor binding requires a recording command buffer.") : ProcedureReturn
  EndIf
  If bindPoint<>#VK_PIPELINE_BIND_POINT_GRAPHICS And bindPoint<>#VK_PIPELINE_BIND_POINT_COMPUTE
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Descriptor binding was given a bind point that is neither graphics nor compute.") : ProcedureReturn
  EndIf
  d=avkPoolDev[avkCmdPool[c]]
  If lay=0
    avkCbFail(c,#ANVIL_VK_ERR_HANDLE,"Descriptor binding requires a live pipeline layout.") : ProcedureReturn
  EndIf
  If avkLayDev[lay]<>d
    avkCbFail(c,#ANVIL_VK_ERR_OWNER,"The pipeline layout belongs to another device.") : ProcedureReturn
  EndIf
  If firstSet<0 Or count<1 Or count>avkLaySetCount[lay]-firstSet Or *sets=0
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The descriptor set range exceeds the pipeline layout.") : ProcedureReturn
  EndIf
  schemas=@avkLaySchema[lay*#ANVIL_VK_MAX_BOUND_SETS]
  For n=0 To count-1
    handle=PeekI(*sets+n*8) : owner=AnvilVkDescriptorSetDeviceSlot(handle)
    If owner=0
      avkCbFail(c,#ANVIL_VK_ERR_HANDLE,"The descriptor set handle is stale.") : ProcedureReturn
    EndIf
    If owner<>d
      avkCbFail(c,#ANVIL_VK_ERR_OWNER,"The descriptor set belongs to another device.") : ProcedureReturn
    EndIf
    If avkSetSchema(handle)<>PeekI(schemas+(firstSet+n)*8)
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The descriptor set's layout is incompatible with the pipeline layout.") : ProcedureReturn
    EndIf
    k=avkSchemaSlot(avkSetSchema(handle)) : have=avkSchemaDynamic(k,avkSchemaDescriptors[k]) : need=need+have
    If have>#ANVIL_VK_MAX_DYNAMIC
      avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"A descriptor set has more than sixteen dynamic buffers.") : ProcedureReturn
    EndIf
  Next
  If need<>dynamicCount Or (need And *dynamic=0)
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"dynamicOffsetCount differs from the number of dynamic buffers in the sets.") : ProcedureReturn
  EndIf
  For n=0 To need-1
    If (PeekL(*dynamic+n*4) & (#ANVIL_VK_UNIFORM_ALIGN-1))
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"A dynamic offset is not a multiple of the device's buffer offset alignment.") : ProcedureReturn
    EndIf
  Next
  If bindPoint=#VK_PIPELINE_BIND_POINT_GRAPHICS : avkGsSaved[c]=0 : EndIf
  need=0
  For n=0 To #ANVIL_VK_MAX_BOUND_SETS-1
    bound=avkBoundSetSlot(c,bindPoint,n)
    If n<firstSet Or n>=firstSet+count
      ; A set stays where its layout and this one agree up to it, or up to the
      ; last set bound here when it stands behind that.
      k=n : If k>=firstSet+count : k=firstSet+count-1 : EndIf
      If avkCbDescSet[bound] And avkBoundMatches(bound,@avkLayPushKey[lay*2],schemas,avkLaySetCount[lay],k)=0 : avkCbDescSet[bound]=0 : EndIf
      Continue
    EndIf
    handle=PeekI(*sets+(n-firstSet)*8)
    avkCbDescSet[bound]=handle
    avkCbDescPushKey[bound*2]=avkLayPushKey[lay*2] : avkCbDescPushKey[bound*2+1]=avkLayPushKey[lay*2+1]
    For k=0 To n : avkCbDescPrefix[bound*#ANVIL_VK_MAX_BOUND_SETS+k]=PeekI(schemas+k*8) : Next
    k=avkSchemaSlot(avkSetSchema(handle)) : have=avkSchemaDynamic(k,avkSchemaDescriptors[k])
    For k=0 To have-1 : avkCbDescDynamic[bound*#ANVIL_VK_MAX_DYNAMIC+k]=PeekL(*dynamic+(need+k)*4) : Next
    need=need+have
  Next
EndProcedure

Procedure AnvilVkCmdPushConstants(commandBuffer.i, layout.i, stageFlags.i, offset.i, size.i, *values)
  Define c.i
  Define lay.i
  Define wordIndex.i
  Define byteIndex.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdPushConstants was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdPushConstants was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  lay = avkLaySlot(layout)
  If lay = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdPushConstants was given a VkPipelineLayout handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is now invalid and vkEndCommandBuffer will say so.")
    ProcedureReturn
  EndIf
  If avkLayDev[lay] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdPushConstants was given a pipeline layout from a different VkDevice from the command buffer (Anvil code -20003, wrong parent); no push-constant words were copied.")
    ProcedureReturn
  EndIf
  If stageFlags=#VK_SHADER_STAGE_ALL : stageFlags=#VK_SHADER_STAGE_ALL_GRAPHICS | #VK_SHADER_STAGE_COMPUTE_BIT : EndIf
  If *values = 0 Or offset < 0 Or size <= 0 Or (offset & 3) <> 0 Or (size & 3) <> 0 Or offset >= #ANVIL_VK_PUSH_WORDS*4 Or size > #ANVIL_VK_PUSH_WORDS*4 - offset
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPushConstants received no data, or a range that is empty, not made of whole words or past maxPushConstantsSize (Anvil code -20001, invalid range).")
    ProcedureReturn
  EndIf
  If stageFlags=0 Or (stageFlags & ~(#VK_SHADER_STAGE_ALL_GRAPHICS | #VK_SHADER_STAGE_COMPUTE_BIT))
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPushConstants names no stage, or one Vulkan 1.0 does not have (Anvil code -20001, invalid stages).")
    ProcedureReturn
  EndIf
  Define stage.i, range.i
  For stage=0 To 5
    If (stageFlags & (1<<stage))=0 : Continue : EndIf
    range=avkPushRangeOf(avkLayPushKey[lay*2],avkLayPushKey[lay*2+1],1<<stage)
    If (range & 63)=0 Or offset/4<(range>>6) Or (offset+size)/4>(range>>6)+(range & 63)
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPushConstants names a stage whose range in the pipeline layout does not cover the update (Anvil code -20001, layout mismatch).")
      ProcedureReturn
    EndIf
  Next
  avkGsSaved[c]=0
  byteIndex = 0
  While byteIndex < size
    wordIndex = (offset + byteIndex) / 4
    avkCbPushWord[c * #ANVIL_VK_PUSH_WORDS + wordIndex] = PeekL(*values + byteIndex) & $FFFFFFFF
    avkCbPushKey[(c * #ANVIL_VK_PUSH_WORDS + wordIndex) * 2] = avkLayPushKey[lay * 2]
    avkCbPushKey[(c * #ANVIL_VK_PUSH_WORDS + wordIndex) * 2 + 1] = avkLayPushKey[lay * 2 + 1]
    ; A complete block supplied with a layout whose fragment stage has all of it.
    If wordIndex < 4
      If avkLayPushBytesOf(lay,#VK_SHADER_STAGE_FRAGMENT_BIT) >= #ANVIL_VK_PUSH_BYTES
        avkCbPushMask[c]=avkCbPushMask[c] | (1<<wordIndex)
      Else
        avkCbPushMask[c]=avkCbPushMask[c] & (~(1<<wordIndex))
      EndIf
    EndIf
    byteIndex = byteIndex + 4
  Wend
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/vk_submit_batch.pbi"

XIncludeFile "Anvil/Graphics/Vulkan/vk_older_pipeline.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_late_inputs.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_older_batch.pbi"
