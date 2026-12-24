; Render passes, framebuffers, graphics pipelines and draws of every kind core
; Vulkan 1.0 has, for a backend that says GENERAL_GRAPHICS. The older files keep
; theirs for the others.
; SPDX-License-Identifier: MIT
;
; A subpass is one job of the backend: what an earlier one wrote is stored and
; loaded again. A recorded draw names a snapshot of everything bound; draws in a
; row share it, and with it the uniform words and records made for the job.

Procedure.i avkGeneralGraphics()
  ProcedureReturn Bool(avkBackendMoreCaps() & #ANVIL_VK_MORE_GENERAL_GRAPHICS)
EndProcedure

; ----------------------------------------------------------------------
;  RENDER PASSES AND FRAMEBUFFERS
; ----------------------------------------------------------------------
Structure AvkPassAttachment Align #PB_Structure_AlignC
  format.l : samples.l : load.l : store.l : stencilLoad.l : stencilStore.l
  first.l : last.l                       ; the subpasses that use it, -1 for none
EndStructure
Structure AvkPassSub Align #PB_Structure_AlignC
  colors.l : color.l[4] : resolve.l[4] : depth.l       ; attachments, -1 for none
EndStructure
Structure AvkPassObject Align #PB_Structure_AlignC
  generation.i : device.i : block.i : attachments.i : subs.i : inFlight.i
EndStructure
Structure AvkFrameObject Align #PB_Structure_AlignC
  generation.i : device.i : block.i : views.i : width.i : height.i : layers.i : inFlight.i
EndStructure
Global Dim avkPasses.AvkPassObject[#ANVIL_VK_PASS_SLOTS + 1]
Global Dim avkFrames.AvkFrameObject[#ANVIL_VK_FRAME_SLOTS + 1]

; Handles share the older objects' types with slots above theirs.
Procedure.i avkPassOf(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_RENDER_PASS, #ANVIL_VK_MAX_RENDER_PASSES + #ANVIL_VK_PASS_SLOTS) - #ANVIL_VK_MAX_RENDER_PASSES
  If s < 1 : ProcedureReturn 0 : EndIf
  If avkPasses[s]\device = 0 Or avkPasses[s]\generation <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkFrameOf(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_FRAMEBUFFER, #ANVIL_VK_MAX_FRAMEBUFFERS + #ANVIL_VK_FRAME_SLOTS) - #ANVIL_VK_MAX_FRAMEBUFFERS
  If s < 1 : ProcedureReturn 0 : EndIf
  If avkFrames[s]\device = 0 Or avkFrames[s]\generation <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkPassAttachmentAt(s.i, k.i)
  ProcedureReturn avkHostAddress(avkPasses[s]\block) + k * SizeOf(AvkPassAttachment)
EndProcedure
Procedure.i avkPassSubAt(s.i, k.i)
  ProcedureReturn avkHostAddress(avkPasses[s]\block) + avkPasses[s]\attachments * SizeOf(AvkPassAttachment) + k * SizeOf(AvkPassSub)
EndProcedure
Procedure.i avkFrameView(s.i, k.i)
  ProcedureReturn PeekI(avkHostAddress(avkFrames[s]\block) + k * 8)
EndProcedure

; A reference to an attachment by a subpass: -1 for none, -2 for a wrong one.
Procedure.i avkPassUse(s.i, *ref.VkAttachmentReference, sub.i)
  Define k.i, *a.AvkPassAttachment
  If *ref = 0 : ProcedureReturn -1 : EndIf
  k = avkU32(@*ref\attachment) : If k = #VK_ATTACHMENT_UNUSED : ProcedureReturn -1 : EndIf
  If k >= avkPasses[s]\attachments : ProcedureReturn -2 : EndIf
  *a = avkPassAttachmentAt(s, k)
  If *a\first < 0 : *a\first = sub : EndIf : *a\last = sub
  ProcedureReturn k
EndProcedure

Procedure.i avkGeneralPassCreate(device.i, *ci.VkRenderPassCreateInfo, *out)
  Define d.i = avkDevSlot(device), s.i, n.i = avkU32(@*ci\attachmentCount), m.i = avkU32(@*ci\subpassCount), k.i, j.i, r.i, bad.i, samples.i
  Define *in.VkAttachmentDescription, *a.AvkPassAttachment, *from.VkSubpassDescription, *sub.AvkPassSub, info.AnvilVkFormatInfo
  PokeI(*out, #VK_NULL_HANDLE)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If *ci\flags Or m < 1 Or *ci\pSubpasses = 0 Or (n And *ci\pAttachments = 0) Or (avkU32(@*ci\dependencyCount) And *ci\pDependencies = 0) : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateRenderPass needs a subpass, and an array for every count.") : EndIf
  s = 1 : While s <= #ANVIL_VK_PASS_SLOTS And avkPasses[s]\device : s = s + 1 : Wend
  If s > #ANVIL_VK_PASS_SLOTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkPasses[s]\block = avkHostAlloc(n * SizeOf(AvkPassAttachment) + m * SizeOf(AvkPassSub)) : If avkPasses[s]\block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkPasses[s]\attachments = n : avkPasses[s]\subs = m
  For k = 0 To n - 1
    *in = *ci\pAttachments + k * SizeOf(VkAttachmentDescription) : *a = avkPassAttachmentAt(s, k)
    *a\format = *in\format : *a\samples = *in\samples : *a\load = *in\loadOp : *a\store = *in\storeOp : *a\stencilLoad = *in\stencilLoadOp : *a\stencilStore = *in\stencilStoreOp : *a\first = -1 : *a\last = -1
    If avkBackendFormatInfo(avkU32(@*in\format), @info) = 0 Or (info\flags & (#ANVIL_VK_FORMAT_TARGET | #ANVIL_VK_FORMAT_DEPTH)) = 0 Or (*in\samples <> 1 And *in\samples <> 4) : bad = 1 : EndIf
  Next
  For k = 0 To m - 1
    *from = *ci\pSubpasses + k * SizeOf(VkSubpassDescription) : *sub = avkPassSubAt(s, k) : samples = 0
    If *from\pipelineBindPoint <> #VK_PIPELINE_BIND_POINT_GRAPHICS Or avkU32(@*from\colorAttachmentCount) > #ANVIL_VK_MAX_COLOR_TARGETS : bad = 2 : Break : EndIf
    *sub\colors = *from\colorAttachmentCount
    For j = 0 To 3
      *sub\color[j] = -1 : *sub\resolve[j] = -1
      If j < *sub\colors
        *sub\color[j] = avkPassUse(s, *from\pColorAttachments + j * SizeOf(VkAttachmentReference), k)
        If *from\pResolveAttachments : *sub\resolve[j] = avkPassUse(s, *from\pResolveAttachments + j * SizeOf(VkAttachmentReference), k) : EndIf
        If *sub\color[j] = -2 Or *sub\resolve[j] = -2 : bad = 2 : EndIf
      EndIf
    Next
    *sub\depth = avkPassUse(s, *from\pDepthStencilAttachment, k) : If *sub\depth = -2 : bad = 2 : EndIf
    For j = 0 To avkU32(@*from\inputAttachmentCount) - 1
      If avkPassUse(s, *from\pInputAttachments + j * SizeOf(VkAttachmentReference), k) = -2 : bad = 2 : EndIf
    Next
    ; What a subpass has to keep is used by it for the driver's purposes.
    For j = 0 To avkU32(@*from\preserveAttachmentCount) - 1
      r = avkU32(*from\pPreserveAttachments + j * 4) : If r >= n : bad = 2 : Else : *a = avkPassAttachmentAt(s, r) : If *a\first >= 0 : *a\last = k : EndIf : EndIf
    Next
  Next
  If bad
    avkHostFree(avkPasses[s]\block)
    If bad = 1 : ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateRenderPass was given an attachment of a format or sample count this device cannot render.") : EndIf
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateRenderPass was given a subpass that is no graphics subpass, has more than four colors, or names an attachment the pass does not have.")
  EndIf
  avkPasses[s]\generation = avkNextGen(avkPasses[s]\generation) : avkPasses[s]\device = d : avkPasses[s]\inFlight = 0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_RENDER_PASS, #ANVIL_VK_MAX_RENDER_PASSES + s, avkPasses[s]\generation))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure avkGeneralPassDestroy(device.i, h.i)
  Define s.i = avkPassOf(h)
  If h = 0 : ProcedureReturn : EndIf
  If s = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyRenderPass was given a render pass that is not live.") : ProcedureReturn : EndIf
  If avkPasses[s]\device <> avkDevSlot(device) Or avkPasses[s]\inFlight : avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyRenderPass was given a render pass of another device, or one a submission still uses.") : ProcedureReturn : EndIf
  avkHostFree(avkPasses[s]\block) : avkPasses[s]\device = 0
EndProcedure

; The same pass, but everything it finds is kept: to go on where one ended.
Procedure.i avkGeneralContinuation(device.i, renderPass.i, *out)
  Define p.i = avkPassOf(renderPass), s.i, bytes.i, k.i, *a.AvkPassAttachment
  PokeI(*out, #VK_NULL_HANDLE)
  If p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkPasses[p]\device <> avkDevSlot(device) : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  s = 1 : While s <= #ANVIL_VK_PASS_SLOTS And avkPasses[s]\device : s = s + 1 : Wend
  If s > #ANVIL_VK_PASS_SLOTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  bytes = avkPasses[p]\attachments * SizeOf(AvkPassAttachment) + avkPasses[p]\subs * SizeOf(AvkPassSub)
  avkPasses[s]\block = avkHostAlloc(bytes) : If avkPasses[s]\block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkCopyRecordedData(avkHostAddress(avkPasses[s]\block), avkHostAddress(avkPasses[p]\block), bytes)
  avkPasses[s]\attachments = avkPasses[p]\attachments : avkPasses[s]\subs = avkPasses[p]\subs : avkPasses[s]\inFlight = 0
  For k = 0 To avkPasses[s]\attachments - 1 : *a = avkPassAttachmentAt(s, k) : *a\load = #VK_ATTACHMENT_LOAD_OP_LOAD : *a\stencilLoad = #VK_ATTACHMENT_LOAD_OP_LOAD : *a\store = #VK_ATTACHMENT_STORE_OP_STORE : Next
  avkPasses[s]\generation = avkNextGen(avkPasses[s]\generation) : avkPasses[s]\device = avkPasses[p]\device
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_RENDER_PASS, #ANVIL_VK_MAX_RENDER_PASSES + s, avkPasses[s]\generation))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkGeneralFrameCreate(device.i, *ci.VkFramebufferCreateInfo, *out)
  Define d.i = avkDevSlot(device), s.i, p.i = avkPassOf(*ci\renderPass), n.i = avkU32(@*ci\attachmentCount), k.i, iv.i, img.i, level.i, w.i = avkU32(@*ci\width), h.i = avkU32(@*ci\height), *a.AvkPassAttachment
  PokeI(*out, #VK_NULL_HANDLE)
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If n <> avkPasses[p]\attachments Or (n And *ci\pAttachments = 0) Or *ci\flags Or w < 1 Or h < 1 Or w > #ANVIL_VK_MAX_IMAGE_EXTENT Or h > #ANVIL_VK_MAX_IMAGE_EXTENT Or avkU32(@*ci\layers) < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer needs as many views as the render pass has attachments, and an extent inside the device's limits.")
  EndIf
  For k = 0 To n - 1
    iv = avkIvSlot(PeekI(*ci\pAttachments + k * 8)) : If iv = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    img = avkImgSlot(avkIvImage[iv]) : *a = avkPassAttachmentAt(p, k) : level = avkIvBaseMip[iv]
    If img = 0 Or avkIvDev[iv] <> d Or avkIvFormat[iv] <> avkU32(@*a\format) Or avkImgSamples[img] <> *a\samples Or avkIvMipCount[iv] <> 1 Or w > avkMipDimension(avkImgW[img], level) Or h > avkMipDimension(avkImgH[img], level)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer was given a view that does not fit its attachment: another format or sample count, more than one level, or smaller than the framebuffer.")
    EndIf
  Next
  s = 1 : While s <= #ANVIL_VK_FRAME_SLOTS And avkFrames[s]\device : s = s + 1 : Wend
  If s > #ANVIL_VK_FRAME_SLOTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkFrames[s]\block = avkHostAlloc(n * 8 + 8) : If avkFrames[s]\block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkCopyRecordedData(avkHostAddress(avkFrames[s]\block), *ci\pAttachments, n * 8)
  avkFrames[s]\views = n : avkFrames[s]\width = w : avkFrames[s]\height = h : avkFrames[s]\layers = avkU32(@*ci\layers)
  avkFrames[s]\generation = avkNextGen(avkFrames[s]\generation) : avkFrames[s]\device = d : avkFrames[s]\inFlight = 0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_FRAMEBUFFER, #ANVIL_VK_MAX_FRAMEBUFFERS + s, avkFrames[s]\generation))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure avkGeneralFrameDestroy(device.i, h.i)
  Define s.i = avkFrameOf(h)
  If h = 0 : ProcedureReturn : EndIf
  If s = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyFramebuffer was given a framebuffer that is not live.") : ProcedureReturn : EndIf
  If avkFrames[s]\device <> avkDevSlot(device) Or avkFrames[s]\inFlight : avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyFramebuffer was given a framebuffer of another device, or one a submission still uses.") : ProcedureReturn : EndIf
  avkHostFree(avkFrames[s]\block) : avkFrames[s]\device = 0
EndProcedure

; The one linear BGRA8 image a framebuffer for a display has: its bytes a row, or
; what stands against using it now.
Procedure.i avkGeneralTargetPitch(device.i, renderPass.i, framebuffer.i, width.i, height.i)
  Define d.i = avkDevSlot(device), p.i = avkPassOf(renderPass), f.i = avkFrameOf(framebuffer), iv.i, img.i
  If d = 0 Or p = 0 Or f = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkPasses[p]\device <> d Or avkFrames[f]\device <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkFrames[f]\views <> 1 Or avkPasses[p]\attachments <> 1 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  iv = avkIvSlot(avkFrameView(f, 0)) : If iv = 0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  img = avkImgSlot(avkIvImage[iv]) : If img = 0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkImgBound[img] = 0 Or avkFrames[f]\inFlight Or avkImgInFlight[img] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkImgTiling[img] <> #VK_IMAGE_TILING_LINEAR Or avkImgFormat[img] <> #VK_FORMAT_B8G8R8A8_UNORM : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If width < 1 Or height < 1 Or width <> avkFrames[f]\width Or height <> avkFrames[f]\height Or width <> avkImgW[img] Or height <> avkImgH[img] : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ProcedureReturn avkImgPitch[img]
EndProcedure

; ----------------------------------------------------------------------
;  GRAPHICS PIPELINES
; ----------------------------------------------------------------------
Structure AvkGraphicsPipeline Align #PB_Structure_AlignC
  generation.i : device.i : inFlight.i
  code.i                                  ; the internal allocation with the three programs
  source.i                                ; host block: the shaders as they were given, when a twin may be needed
  twin.i                                  ; the same pipeline, whose fragment shader maps the depth itself
  g.AnvilVkGraphics
  program.AnvilVkComputeProgram[3]        ; binning, vertex, fragment
EndStructure
Global Dim avkGp.AvkGraphicsPipeline[#ANVIL_VK_GRAPHICS_PIPELINES + 1]
#ANVIL_VK_BINNING = 0 : #ANVIL_VK_VERTEX = 1 : #ANVIL_VK_FRAGMENT = 2

Procedure.i avkGpOf(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_PIPELINE, #ANVIL_VK_MAX_PIPELINES + #ANVIL_VK_GRAPHICS_PIPELINES) - #ANVIL_VK_MAX_PIPELINES
  If s < 1 : ProcedureReturn 0 : EndIf
  If avkGp[s]\device = 0 Or avkGp[s]\generation <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkIsDynamic(*g.AnvilVkGraphics, state.i)
  ProcedureReturn Bool(*g\dynamic & (1 << state))
EndProcedure

; What a pipeline of the driver's own is: 1 clears to fractions, 2 to words. A
; picture (vk_picture.pbi) has bits of its own: whole numbers, between the texels,
; and from bit 7 on the kind of its source.
#ANVIL_VK_OWN_PICTURE = 16 : #ANVIL_VK_OWN_WORDS = 32 : #ANVIL_VK_OWN_SMOOTH = 64 : #ANVIL_VK_OWN_KIND = 7
Global Dim avkOwnMap.l[8]
Global Dim avkOwnData.l[2]
; A shader stage as the application gave it, in the compiler's words.
Procedure.i avkStageSource(d.i, *st.VkPipelineShaderStageCreateInfo, *job.AnvilVkBackendProgram)
  Define sh.i = avkShSlot(*st\module), *spec.VkSpecializationInfo = *st\pSpecializationInfo
  If sh = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkShDev[sh] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  *job\code = avkHostAddress(avkShCode[sh]) : *job\codeBytes = avkShWords[sh] * 4 : *job\entry = *st\pName
  If *spec
    *job\specMap = *spec\pMapEntries : *job\specCount = avkU32(@*spec\mapEntryCount) : *job\specData = *spec\pData : *job\specBytes = *spec\dataSize
    If *job\specCount And (*job\specMap = 0 Or *job\specData = 0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure
; Keep both stages in one block: seven words each (code and its bytes, name, map,
; entries, data and its bytes) with places in the block for addresses.
Procedure.i avkKeepPart(block.i, *at, from.i, bytes.i)
  Define here.i = PeekI(*at)
  If from = 0 Or bytes = 0 : ProcedureReturn 0 : EndIf
  If block : avkCopyRecordedData(avkHostAddress(block) + here, from, bytes) : EndIf
  PokeI(*at, (here + bytes + 7) & ~7)
  ProcedureReturn here
EndProcedure
Procedure.i avkKeepStages(d.i, *vs.VkPipelineShaderStageCreateInfo, *fs.VkPipelineShaderStageCreateInfo)
  Define k.i, turn.i, block.i, at.i, base.i, name.i, *st, Dim job.AnvilVkBackendProgram[2], Dim w.i[7]
  If avkStageSource(d, *vs, @job[0]) <> #VK_SUCCESS : ProcedureReturn 0 : EndIf
  If *fs : If avkStageSource(d, *fs, @job[1]) <> #VK_SUCCESS : ProcedureReturn 0 : EndIf : EndIf
  For turn = 0 To 1
    at = 112
    For k = 0 To 1
      name = 0 : If job[k]\entry : While PeekA(job[k]\entry + name) : name = name + 1 : Wend : name = name + 1 : EndIf
      w[0] = avkKeepPart(block, @at, job[k]\code, job[k]\codeBytes) : w[1] = job[k]\codeBytes : w[2] = avkKeepPart(block, @at, job[k]\entry, name)
      w[3] = avkKeepPart(block, @at, job[k]\specMap, job[k]\specCount * SizeOf(VkSpecializationMapEntry)) : w[4] = job[k]\specCount
      w[5] = avkKeepPart(block, @at, job[k]\specData, job[k]\specBytes) : w[6] = job[k]\specBytes
      If block : avkCopyRecordedData(avkHostAddress(block) + k * 56, @w[0], 56) : EndIf
    Next
    If turn = 0 : block = avkHostAlloc(at) : If block = 0 : ProcedureReturn 0 : EndIf : avkStageSource(d, *vs, @job[0]) : If *fs : avkStageSource(d, *fs, @job[1]) : EndIf : EndIf
  Next
  ProcedureReturn block
EndProcedure
Procedure.i avkKeptSource(block.i, which.i, *job.AnvilVkBackendProgram)
  Define base.i = avkHostAddress(block), w.i = base + which * 56
  If PeekI(w) = 0 : ProcedureReturn 0 : EndIf
  *job\code = base + PeekI(w) : *job\codeBytes = PeekI(w + 8) : *job\entry = base + PeekI(w + 16) : *job\specCount = PeekI(w + 32) : *job\specBytes = PeekI(w + 48)
  If *job\specCount : *job\specMap = base + PeekI(w + 24) : *job\specData = base + PeekI(w + 40) : EndIf
  ProcedureReturn 1
EndProcedure

; Compile one stage and keep its recipe. What it says about itself stands in *job\info.
; Without *st it is one of the driver's own.
Procedure.i avkStageCompile(s.i, which.i, *st.VkPipelineShaderStageCreateInfo, lay.i, *job.AnvilVkBackendProgram, own.i)
  Define rc.i, bit.i = #VK_SHADER_STAGE_VERTEX_BIT, kept.i
  *job\stage = #SpvExecutionModelVertex : If which = #ANVIL_VK_FRAGMENT : *job\stage = #SpvExecutionModelFragment : bit = #VK_SHADER_STAGE_FRAGMENT_BIT : EndIf
  If avkGp[s]\source And lay < 0 : kept = avkKeptSource(avkGp[s]\source, Bool(which = #ANVIL_VK_FRAGMENT), *job) : EndIf
  If *st
    rc = avkStageSource(avkGp[s]\device, *st, *job) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ElseIf kept = 0
    *job\entry = "main"
    If which < #ANVIL_VK_FRAGMENT : *job\code = ?avkShader_clear : *job\codeBytes = #ANVIL_VK_CLEAR_BYTES
    ElseIf own & #ANVIL_VK_OWN_PICTURE
      *job\code = ?avkShader_picture_float : *job\codeBytes = #ANVIL_VK_PICTURE_FLOAT_BYTES : If own & #ANVIL_VK_OWN_WORDS : *job\code = ?avkShader_picture_word : *job\codeBytes = #ANVIL_VK_PICTURE_WORD_BYTES : EndIf
      avkOwnMap[2] = 4 : avkOwnMap[4] = 1 : avkOwnMap[5] = 4 : avkOwnMap[6] = 4 : avkOwnData[0] = own >> #ANVIL_VK_OWN_KIND : avkOwnData[1] = Bool(own & #ANVIL_VK_OWN_SMOOTH)
      *job\specMap = @avkOwnMap[0] : *job\specCount = 2 : *job\specData = @avkOwnData[0] : *job\specBytes = 8
    ElseIf own = 1 And avkGp[s]\g\colors : *job\code = ?avkShader_clear_float : *job\codeBytes = #ANVIL_VK_CLEAR_FLOAT_BYTES
    ElseIf own = 2 And avkGp[s]\g\colors : *job\code = ?avkShader_clear_word : *job\codeBytes = #ANVIL_VK_CLEAR_WORD_BYTES
    Else : *job\code = ?avkShader_nothing : *job\codeBytes = #ANVIL_VK_NOTHING_BYTES : EndIf      ; a pipeline without a fragment shader still runs one
  EndIf
  rc = avkBackendProgramCompile(*job) : If rc <> #VK_SUCCESS : ProcedureReturn avkFault(rc, *job\error) : EndIf
  ProcedureReturn avkProgramKeep(@avkGp[s]\program[which], lay, *job, bit)
EndProcedure

Procedure avkGpFree(s.i)
  Define k.i
  For k = 0 To 2 : If avkGp[s]\program[k]\store : avkHostFree(avkGp[s]\program[k]\store) : avkGp[s]\program[k]\store = 0 : EndIf : Next
  If avkGp[s]\code : avkInternalFree(avkGp[s]\code) : avkGp[s]\code = 0 : EndIf
  If avkGp[s]\source : avkHostFree(avkGp[s]\source) : avkGp[s]\source = 0 : EndIf
  avkGp[s]\device = 0
EndProcedure
Procedure avkGpDrop(s.i)
  Define t.i = avkGp[s]\twin
  If t : avkGp[t]\source = 0 : avkGp[s]\twin = 0 : avkGpFree(t) : EndIf
  avkGpFree(s)
EndProcedure

; The three programs of a pipeline whose fixed part is filled in, and the attributes'
; default values behind them. The pipeline is gone when it fails.
Procedure.i avkGpBuild(s.i, *vs.VkPipelineShaderStageCreateInfo, *fs.VkPipelineShaderStageCreateInfo, lay.i, own.i, first.i)
  Define k.i, n.i, rc.i, bytes.i, base.i, *g.AnvilVkGraphics = @avkGp[s]\g, *st, Dim job.AnvilVkBackendProgram[3], Dim list.l[#ANVIL_VK_MAX_VARYINGS], Dim at.i[3]
  ; --- the programs: the fragment shader says what the vertex shader hands on
  For n = 2 To 0 Step -1
    job[n]\key\points = Bool(*g\topology = #VK_PRIMITIVE_TOPOLOGY_POINT_LIST) : job[n]\key\samples = *g\samples : job[n]\key\alphaCover = *g\alphaCover : job[n]\key\blueFirst = *g\blueFirst : job[n]\key\first = first : job[n]\key\flatDepth = *g\flatDepth
    For k = 0 To *g\colors - 1 : job[n]\key\format[k] = *g\format[k] : Next
    If n < 2 : job[n]\key\list = @list[0] : job[n]\key\count = *g\info[2]\varyCount : job[n]\key\coordinate = Bool(n = 0) : *st = *vs : Else : *st = *fs : EndIf
    ; A program that reads instance or vertex numbers needs the first attribute as well.
    If n = 0 : job[0]\key\first = 0 : For k = #ANVIL_VK_MAX_VERTEX_ATTRIBUTES - 1 To 0 Step -1 : If *g\info[1]\attribute[k] : job[0]\key\first = k + 1 : EndIf : Next : EndIf
    rc = avkStageCompile(s, n, *st, lay, @job[n], own)
    If rc = #VK_SUCCESS
      avkCopyRecordedData(@*g\info[n], @job[n]\info, SizeOf(AnvilVkStageInfo))
      If n = 2 : For k = 0 To *g\info[2]\varyCount - 1 : list[k] = *g\info[2]\vary[k] & $FFFF : Next : EndIf
      ; The compiler's memory is the next one's: the words move out at once.
      at[n] = avkHostAlloc(job[n]\programBytes) : If at[n] = 0 : rc = #VK_ERROR_OUT_OF_HOST_MEMORY : Else : avkCopyRecordedData(avkHostAddress(at[n]), job[n]\program, job[n]\programBytes) : EndIf
    EndIf
    If rc <> #VK_SUCCESS : For k = 0 To 2 : If at[k] : avkHostFree(at[k]) : EndIf : Next : avkGpDrop(s) : ProcedureReturn rc : EndIf
  Next
  For n = 0 To 2 : *g\codeAt[n] = bytes : bytes = (bytes + job[n]\programBytes + 63) & ~63 : Next
  *g\defaultsAt = bytes : bytes = bytes + #ANVIL_VK_MAX_VERTEX_ATTRIBUTES * 16
  rc = avkHeapBind() : If rc = #VK_SUCCESS : avkGp[s]\code = avkInternalAlloc(bytes) : If avkGp[s]\code = 0 : rc = #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf : EndIf
  If rc = #VK_SUCCESS
    base = avkInternalBase(avkGp[s]\code)
    For n = 0 To 2 : avkCopyRecordedData(base + *g\codeAt[n], avkHostAddress(at[n]), job[n]\programBytes) : Next
    *g\codeBase = base : avkBackendGraphicsReady(*g) : avkBackendProgramReady(base, bytes)
  EndIf
  For k = 0 To 2 : avkHostFree(at[k]) : Next
  If rc <> #VK_SUCCESS : avkGpDrop(s) : ProcedureReturn rc : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkNearlyFlat(*view.AnvilVkFloats)
  Define span.f = *view\v[5] - *view\v[4], least.f = 0.0005
  ProcedureReturn Bool(span < least And span > -least)
EndProcedure
; The pipeline a state runs with: its own, or the twin that maps the depth. 0 when
; that cannot be made.
Procedure.i avkGpFor(g.i, *s.AnvilVkDrawState)
  Define t.i, k.i
  If avkGp[g]\source = 0 Or avkGp[g]\g\flatDepth : ProcedureReturn g : EndIf
  If avkNearlyFlat(@*s\viewport[0]) = 0 : ProcedureReturn g : EndIf
  If avkGp[g]\twin : ProcedureReturn avkGp[g]\twin : EndIf
  t = 1 : While t <= #ANVIL_VK_GRAPHICS_PIPELINES And avkGp[t]\device : t = t + 1 : Wend
  If t > #ANVIL_VK_GRAPHICS_PIPELINES : avkFault(#VK_ERROR_TOO_MANY_OBJECTS, "A viewport with equal depths needs a pipeline of its own, and there are too many.") : ProcedureReturn 0 : EndIf
  avkGp[t]\device = avkGp[g]\device : avkGp[t]\inFlight = 0 : avkGp[t]\code = 0 : avkGp[t]\twin = 0 : avkGp[t]\source = avkGp[g]\source : For k = 0 To 2 : avkGp[t]\program[k]\store = 0 : Next
  avkCopyRecordedData(@avkGp[t]\g, @avkGp[g]\g, SizeOf(AnvilVkGraphics)) : avkGp[t]\g\flatDepth = 1
  k = avkGp[g]\source : If avkGpBuild(t, 0, 0, -1, 0, 0) <> #VK_SUCCESS : avkGp[g]\source = 0 : ProcedureReturn 0 : EndIf
  avkGp[g]\twin = t
  ProcedureReturn t
EndProcedure

Procedure.i avkGpInput(*g.AnvilVkGraphics, *vi.VkPipelineVertexInputStateCreateInfo)
  Define k.i, n.i, loc.i, how.i, *a.VkVertexInputAttributeDescription, *b.VkVertexInputBindingDescription
  If *vi = 0 : ProcedureReturn 1 : EndIf
  For k = 0 To avkU32(@*vi\vertexBindingDescriptionCount) - 1
    *b = *vi\pVertexBindingDescriptions + k * SizeOf(VkVertexInputBindingDescription) : n = avkU32(@*b\binding) : If n >= #ANVIL_VK_MAX_VERTEX_BINDINGS : ProcedureReturn 0 : EndIf
    *g\stride[n] = *b\stride : *g\rate[n] = *b\inputRate
  Next
  For k = 0 To avkU32(@*vi\vertexAttributeDescriptionCount) - 1
    *a = *vi\pVertexAttributeDescriptions + k * SizeOf(VkVertexInputAttributeDescription) : loc = avkU32(@*a\location)
    If loc >= #ANVIL_VK_MAX_VERTEX_ATTRIBUTES Or avkU32(@*a\binding) >= #ANVIL_VK_MAX_VERTEX_BINDINGS Or avkBackendVertexFormat(avkU32(@*a\format), @how) = 0 : ProcedureReturn 0 : EndIf
    *g\attribute[loc]\format = *a\format : *g\attribute[loc]\binding = *a\binding : *g\attribute[loc]\offset = *a\offset
    If how & $100 : *g\blueFirst = *g\blueFirst | (1 << loc) : EndIf
  Next
  ProcedureReturn 1
EndProcedure

Procedure.i avkGeneralPipelineCreate(device.i, *ci.VkGraphicsPipelineCreateInfo, *out)
  Define d.i = avkDevSlot(device), s.i, k.i, rc.i, lay.i = avkLaySlot(*ci\layout), pass.i = avkPassOf(*ci\renderPass), *g.AnvilVkGraphics, *sub.AvkPassSub, *a.AvkPassAttachment
  Define *st.VkPipelineShaderStageCreateInfo, *vs.VkPipelineShaderStageCreateInfo, *fs.VkPipelineShaderStageCreateInfo, *ia.VkPipelineInputAssemblyStateCreateInfo = *ci\pInputAssemblyState
  Define *rs.VkPipelineRasterizationStateCreateInfo = *ci\pRasterizationState, *vp.VkPipelineViewportStateCreateInfo = *ci\pViewportState, *ms.VkPipelineMultisampleStateCreateInfo = *ci\pMultisampleState
  Define *ds.VkPipelineDepthStencilStateCreateInfo = *ci\pDepthStencilState, *cb.VkPipelineColorBlendStateCreateInfo = *ci\pColorBlendState, *dy.VkPipelineDynamicStateCreateInfo = *ci\pDynamicState
  PokeI(*out, #VK_NULL_HANDLE)
  If d = 0 Or lay = 0 Or pass = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkLayDev[lay] <> d Or avkPasses[pass]\device <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkU32(@*ci\subpass) >= avkPasses[pass]\subs Or *ci\pStages = 0 Or *ia = 0 Or *rs = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines needs stages, input assembly, rasterization and a subpass of its render pass.") : EndIf
  For k = 0 To avkU32(@*ci\stageCount) - 1
    *st = *ci\pStages + k * SizeOf(VkPipelineShaderStageCreateInfo)
    If *st\pName = 0 Or *st\pNext Or *st\flags : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A shader stage needs the name of its entry point, and has no extensions here.") : EndIf
    Select avkU32(@*st\stage)
      Case #VK_SHADER_STAGE_VERTEX_BIT : *vs = *st
      Case #VK_SHADER_STAGE_FRAGMENT_BIT : *fs = *st
      Default : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Geometry and tessellation shaders need features this device does not have.")
    EndSelect
  Next
  If *vs = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A graphics pipeline needs a vertex shader.") : EndIf
  s = 1 : While s <= #ANVIL_VK_GRAPHICS_PIPELINES And avkGp[s]\device : s = s + 1 : Wend
  If s > #ANVIL_VK_GRAPHICS_PIPELINES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  *g = @avkGp[s]\g : For k = 0 To SizeOf(AnvilVkGraphics) - 8 Step 8 : PokeI(*g + k, 0) : Next
  avkGp[s]\device = d : avkGp[s]\inFlight = 0 : avkGp[s]\code = 0 : For k = 0 To 2 : avkGp[s]\program[k]\store = 0 : Next
  ; --- fixed functions
  *g\topology = *ia\topology : *g\restart = *ia\primitiveRestartEnable : *g\discard = *rs\rasterizerDiscardEnable
  *g\cull = *rs\cullMode : *g\front = *rs\frontFace : *g\biasOn = *rs\depthBiasEnable : *g\bias[0] = PeekL(@*rs\depthBiasConstantFactor) : *g\bias[1] = PeekL(@*rs\depthBiasClamp) : *g\bias[2] = PeekL(@*rs\depthBiasSlopeFactor) : *g\lineWidth = PeekL(@*rs\lineWidth)
  If *g\topology > #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Primitives with neighbours and patches need features this device does not have.") : EndIf
  If *rs\polygonMode Or *rs\depthClampEnable : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Depth clamping and polygons as lines or points need features this device does not have.") : EndIf
  If *dy : For k = 0 To avkU32(@*dy\dynamicStateCount) - 1 : *g\dynamic = *g\dynamic | (1 << avkU32(*dy\pDynamicStates + k * 4)) : Next : EndIf
  *g\samples = 1 : *g\sampleMask = -1
  *sub = avkPassSubAt(pass, avkU32(@*ci\subpass)) : *g\colors = *sub\colors
  For k = 0 To *g\colors - 1 : If *sub\color[k] >= 0 : *a = avkPassAttachmentAt(pass, *sub\color[k]) : *g\format[k] = *a\format : EndIf : Next
  If *sub\depth >= 0 : *a = avkPassAttachmentAt(pass, *sub\depth) : *g\depthFormat = *a\format : EndIf
  If *g\discard = 0
    If *ms
      *g\samples = *ms\rasterizationSamples : *g\alphaCover = *ms\alphaToCoverageEnable : If *ms\pSampleMask : *g\sampleMask = PeekL(*ms\pSampleMask) : EndIf
      If (*g\samples <> 1 And *g\samples <> 4) Or *ms\sampleShadingEnable Or *ms\alphaToOneEnable : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "This device renders one or four samples, without shading each of them and without alpha to one.") : EndIf
    EndIf
    If *vp
      If avkIsDynamic(*g, #VK_DYNAMIC_STATE_VIEWPORT) = 0 And *vp\pViewports : avkCopyRecordedData(@*g\viewport[0], *vp\pViewports, 24) : EndIf
      If avkIsDynamic(*g, #VK_DYNAMIC_STATE_SCISSOR) = 0 And *vp\pScissors : avkCopyRecordedData(@*g\scissor[0], *vp\pScissors, 16) : EndIf
    EndIf
    If *ds And *g\depthFormat
      *g\depthTest = *ds\depthTestEnable : *g\depthWrite = *ds\depthWriteEnable : *g\depthCompare = *ds\depthCompareOp : *g\stencilTest = *ds\stencilTestEnable
      avkCopyRecordedData(@*g\stencil[0], @*ds\front, SizeOf(VkStencilOpState)) : avkCopyRecordedData(@*g\stencil[1], @*ds\back, SizeOf(VkStencilOpState))
    EndIf
    If *cb
      For k = 0 To avkU32(@*cb\attachmentCount) - 1
        If k < 4 : avkCopyRecordedData(@*g\blend[k], *cb\pAttachments + k * SizeOf(VkPipelineColorBlendAttachmentState), SizeOf(VkPipelineColorBlendAttachmentState)) : EndIf
      Next
      For k = 0 To 3 : *g\constants[k] = PeekL(@*cb\blendConstants + k * 4) : Next
      If *cb\logicOpEnable : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Logic operations need a feature this device does not have.") : EndIf
    EndIf
  EndIf
  If avkGpInput(*g, *ci\pVertexInputState) = 0 : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "A vertex attribute has a format, a location or a binding outside this device's limits.") : EndIf
  *g\outputs = (1 << *g\colors) - 1 : If *g\discard : *fs = 0 : EndIf
  ; A viewport whose depths are (nearly) one has no scale the chip can clip with: then
  ; the fragment shader maps the depth. With a viewport that comes later the shaders
  ; are kept, in case that needs such a twin.
  If *g\depthFormat And *g\discard = 0
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_VIEWPORT) = 0 : *g\flatDepth = avkNearlyFlat(@*g\viewport[0])
    Else : avkGp[s]\source = avkKeepStages(d, *vs, *fs) : If avkGp[s]\source = 0 : avkGpDrop(s) : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf : EndIf
  EndIf
  rc = avkGpBuild(s, *vs, *fs, lay, 0, 0) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  avkPipeTakeLayout(#ANVIL_VK_MAX_PIPELINES + s, lay)
  avkGp[s]\generation = avkNextGen(avkGp[s]\generation)
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_PIPELINE, #ANVIL_VK_MAX_PIPELINES + s, avkGp[s]\generation))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure avkGeneralPipelineDestroy(device.i, h.i)
  Define s.i = avkGpOf(h)
  If s = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyPipeline was given a pipeline that is not live.") : ProcedureReturn : EndIf
  If avkGp[s]\device <> avkDevSlot(device) Or avkGp[s]\inFlight : avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyPipeline was given a pipeline of another device, or one a submission still uses.") : ProcedureReturn : EndIf
  avkPipeDropLayout(#ANVIL_VK_MAX_PIPELINES + s) : avkGpDrop(s)
EndProcedure

; ----------------------------------------------------------------------
;  RECORDING
; ----------------------------------------------------------------------
Global Dim avkGs.AnvilVkDrawState[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]      ; what is bound now
Global Dim avkGsSaved.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]                ; the snapshot that still says it, 0 when something changed
Global Dim avkSnap.AnvilVkDrawState[#ANVIL_VK_MAX_DRAW_STATES + 1]
Global Dim avkSnapUses.i[#ANVIL_VK_MAX_DRAW_STATES + 1]
Global avkSnapNext.i
Global Dim avkDraw.AnvilVkGraphicsOp[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkCbSubNow.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

Procedure avkGraphicsReset(c.i)
  Define k.i
  For k = 0 To SizeOf(AnvilVkDrawState) - 8 Step 8 : PokeI(@avkGs[c] + k, 0) : Next
  avkGsSaved[c] = 0
EndProcedure
Procedure avkSnapDrop(n.i)
  If n : avkSnapUses[n] = avkSnapUses[n] - 1 : EndIf
EndProcedure
Procedure avkGraphicsOpFree(op.i)
  Select avkOpKind[op]
    Case #ANVIL_VK_OP_DRAW : avkSnapDrop(avkDraw[op]\state)
    Case #ANVIL_VK_OP_PASS : If avkDraw[op]\clears : avkHostFree(avkDraw[op]\clears) : EndIf
  EndSelect
EndProcedure
; Copy an operation of a secondary command buffer into a primary one.
Procedure avkGraphicsOpCopy(into.i, from.i)
  avkCopyRecordedData(@avkDraw[into], @avkDraw[from], SizeOf(AnvilVkGraphicsOp))
  If avkOpKind[from] = #ANVIL_VK_OP_DRAW : avkSnapUses[avkDraw[from]\state] = avkSnapUses[avkDraw[from]\state] + 1 : EndIf
EndProcedure
; The command buffer, when it records and, with inside set, is in a render pass or not.
Procedure.i avkRecording(commandBuffer.i, inside.i)
  Define c.i = avkCmdSlot(commandBuffer)
  If c = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "A graphics command was given a command buffer that is not live.") : ProcedureReturn 0 : EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A graphics command needs a command buffer that is recording.") : ProcedureReturn 0 : EndIf
  If inside >= 0 And Bool(avkCbRpActive[c]) <> inside : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A graphics command stands inside a render pass where it must be outside, or outside where it must be inside.") : ProcedureReturn 0 : EndIf
  ProcedureReturn c
EndProcedure
Procedure.i avkGraphicsOp(c.i, kind.i)
  Define op.i = avkOpAppend(c, kind), k.i
  If op = 0 : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The command operation pool is full.") : ProcedureReturn 0 : EndIf
  For k = 0 To SizeOf(AnvilVkGraphicsOp) - 8 Step 8 : PokeI(@avkDraw[op] + k, 0) : Next
  ProcedureReturn op
EndProcedure

Procedure avkGeneralBegin(commandBuffer.i, *bi.VkRenderPassBeginInfo)
  Define c.i = avkRecording(commandBuffer, 0), op.i, p.i = avkPassOf(*bi\renderPass), f.i = avkFrameOf(*bi\framebuffer), n.i = avkU32(@*bi\clearValueCount), k.i
  If c = 0 : ProcedureReturn : EndIf
  If p = 0 Or f = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBeginRenderPass was given a render pass or framebuffer that is not live.") : ProcedureReturn : EndIf
  If avkFrames[f]\views <> avkPasses[p]\attachments Or avkCmdLevel[c] <> #VK_COMMAND_BUFFER_LEVEL_PRIMARY : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass needs a primary command buffer and a framebuffer made for a compatible render pass.") : ProcedureReturn : EndIf
  If n > avkPasses[p]\attachments : n = avkPasses[p]\attachments : EndIf
  op = avkGraphicsOp(c, #ANVIL_VK_OP_PASS) : If op = 0 : ProcedureReturn : EndIf
  avkDraw[op]\pass = *bi\renderPass : avkDraw[op]\framebuffer = *bi\framebuffer
  avkDraw[op]\x = *bi\renderArea\offset\x : avkDraw[op]\y = *bi\renderArea\offset\y : avkDraw[op]\w = avkU32(@*bi\renderArea\extent\width) : avkDraw[op]\h = avkU32(@*bi\renderArea\extent\height)
  If avkDraw[op]\x < 0 Or avkDraw[op]\y < 0 Or avkDraw[op]\w > avkFrames[f]\width - avkDraw[op]\x Or avkDraw[op]\h > avkFrames[f]\height - avkDraw[op]\y : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The render area reaches outside the framebuffer.") : ProcedureReturn : EndIf
  If avkPasses[p]\attachments
    k = avkHostAlloc(avkPasses[p]\attachments * 16) : If k = 0 : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "No memory for the clear values.") : ProcedureReturn : EndIf
    avkDraw[op]\clears = k : k = avkHostAddress(k)
    If *bi\pClearValues : avkCopyRecordedData(k, *bi\pClearValues, n * 16) : Else : n = 0 : EndIf
    While n < avkPasses[p]\attachments : PokeI(k + n * 16, 0) : PokeI(k + n * 16 + 8, 0) : n = n + 1 : Wend
  EndIf
  avkCbRpActive[c] = 1 : avkCbRpHandle[c] = *bi\renderPass : avkCbSubNow[c] = 0
EndProcedure
Procedure avkGeneralNext(commandBuffer.i, contents.i)
  Define c.i = avkRecording(commandBuffer, 1)
  If c = 0 : ProcedureReturn : EndIf
  If avkCbQueryInPass[c] Or avkCbSubNow[c] + 1 >= avkPasses[avkPassOf(avkCbRpHandle[c])]\subs : avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdNextSubpass found no further subpass, or a query that has to end first.") : ProcedureReturn : EndIf
  If avkGraphicsOp(c, #ANVIL_VK_OP_NEXT) : avkCbSubNow[c] = avkCbSubNow[c] + 1 : avkCbSecondaryContents[c] = Bool(contents = #VK_SUBPASS_CONTENTS_SECONDARY_COMMAND_BUFFERS) : EndIf
EndProcedure
Procedure avkGeneralEnd(commandBuffer.i)
  Define c.i = avkRecording(commandBuffer, 1)
  If c = 0 : ProcedureReturn : EndIf
  If avkCbQueryInPass[c] Or avkCmdLevel[c] <> #VK_COMMAND_BUFFER_LEVEL_PRIMARY Or avkCbSubNow[c] + 1 <> avkPasses[avkPassOf(avkCbRpHandle[c])]\subs : avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdEndRenderPass needs the last subpass, the primary command buffer and no open query.") : ProcedureReturn : EndIf
  If avkGraphicsOp(c, #ANVIL_VK_OP_PASS_END) : avkCbRpActive[c] = 0 : avkCbRpDone[c] = avkCbRpDone[c] + 1 : EndIf
EndProcedure

Procedure avkGeneralBind(c.i, h.i)
  Define s.i = avkGpOf(h)
  If s = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindPipeline was given a graphics pipeline that is not live.") : ProcedureReturn : EndIf
  If avkGp[s]\device <> avkPoolDev[avkCmdPool[c]] : avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdBindPipeline was given a pipeline of another device.") : ProcedureReturn : EndIf
  avkGs[c]\bind\pipeline = h : avkGsSaved[c] = 0
EndProcedure
; Dynamic state: count words at *from into the current state.
Procedure avkGeneralSet(commandBuffer.i, *into, *from, words.i)
  Define c.i = avkRecording(commandBuffer, -1)
  If c = 0 Or *from = 0 : ProcedureReturn : EndIf
  avkCopyRecordedData(@avkGs[c] + *into, *from, words * 4) : avkGsSaved[c] = 0
EndProcedure
Procedure avkGeneralStencil(commandBuffer.i, faces.i, which.i, value.i)
  Define c.i = avkRecording(commandBuffer, -1), k.i
  If c = 0 : ProcedureReturn : EndIf
  For k = 0 To 1 : If faces & (1 << k) : avkGs[c]\stencil[k * 3 + which] = value : EndIf : Next
  avkGsSaved[c] = 0
EndProcedure
Procedure avkGeneralVertexBuffers(commandBuffer.i, first.i, count.i, *buffers, *offsets)
  Define c.i = avkRecording(commandBuffer, -1), k.i, b.i
  If c = 0 : ProcedureReturn : EndIf
  If first < 0 Or count < 1 Or count > #ANVIL_VK_MAX_VERTEX_BINDINGS - first : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindVertexBuffers names bindings beyond maxVertexInputBindings.") : ProcedureReturn : EndIf
  For k = 0 To count - 1
    b = avkBufSlot(PeekI(*buffers + k * 8))
    If b = 0 Or PeekI(*offsets + k * 8) < 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindVertexBuffers was given a buffer that is not live, or a bad offset.") : ProcedureReturn : EndIf
    If (avkBufUsage[b] & #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT) = 0 Or PeekI(*offsets + k * 8) >= avkBufSize[b] : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindVertexBuffers needs vertex buffers and offsets inside them.") : ProcedureReturn : EndIf
    avkGs[c]\vertexBuffer[first + k] = PeekI(*buffers + k * 8) : avkGs[c]\vertexOffset[first + k] = PeekI(*offsets + k * 8)
  Next
  avkGsSaved[c] = 0
EndProcedure
Procedure avkGeneralIndexBuffer(commandBuffer.i, buffer.i, offset.i, type.i)
  Define c.i = avkRecording(commandBuffer, -1), b.i = avkBufSlot(buffer)
  If c = 0 : ProcedureReturn : EndIf
  If b = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindIndexBuffer was given a buffer that is not live.") : ProcedureReturn : EndIf
  If type < 0 Or type > 1 Or offset < 0 Or offset >= avkBufSize[b] Or offset % (2 << type) Or (avkBufUsage[b] & #VK_BUFFER_USAGE_INDEX_BUFFER_BIT) = 0 : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindIndexBuffer needs an index buffer, 16- or 32-bit indices and an aligned offset inside it.") : ProcedureReturn : EndIf
  avkGs[c]\indexBuffer = buffer : avkGs[c]\indexOffset = offset : avkGs[c]\indexType = type : avkGsSaved[c] = 0
EndProcedure

; The state as it is now, as a snapshot. 0 when something the pipeline needs is missing.
Procedure.i avkSnapshot(c.i)
  Define gp.i = avkGpOf(avkGs[c]\bind\pipeline), n.i, k.i, bound.i, sets.i, *s.AnvilVkDrawState, *g.AnvilVkGraphics, i.i
  If avkGsSaved[c] : ProcedureReturn avkGsSaved[c] : EndIf
  If gp = 0 : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A draw needs a bound, live graphics pipeline.") : ProcedureReturn 0 : EndIf
  i = 1 : While i <= #ANVIL_VK_MAX_DRAW_STATES : avkSnapNext = avkSnapNext % #ANVIL_VK_MAX_DRAW_STATES + 1 : If avkSnapUses[avkSnapNext] = 0 : Break : EndIf : i = i + 1 : Wend
  If i > #ANVIL_VK_MAX_DRAW_STATES : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The recorded draws have more different states than the device keeps.") : ProcedureReturn 0 : EndIf
  *s = @avkSnap[avkSnapNext] : *g = @avkGp[gp]\g : avkCopyRecordedData(*s, @avkGs[c], SizeOf(AnvilVkDrawState))
  ; What is not dynamic comes from the pipeline.
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_VIEWPORT) = 0 : avkCopyRecordedData(@*s\viewport[0], @*g\viewport[0], 24) : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_SCISSOR) = 0 : avkCopyRecordedData(@*s\scissor[0], @*g\scissor[0], 16) : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_LINE_WIDTH) = 0 : *s\lineWidth = *g\lineWidth : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_DEPTH_BIAS) = 0 : avkCopyRecordedData(@*s\bias[0], @*g\bias[0], 12) : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_BLEND_CONSTANTS) = 0 : avkCopyRecordedData(@*s\constants[0], @*g\constants[0], 16) : EndIf
  For k = 0 To 1
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK) = 0 : *s\stencil[k * 3] = *g\stencil[k]\compareMask : EndIf
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_STENCIL_WRITE_MASK) = 0 : *s\stencil[k * 3 + 1] = *g\stencil[k]\writeMask : EndIf
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_STENCIL_REFERENCE) = 0 : *s\stencil[k * 3 + 2] = *g\stencil[k]\reference : EndIf
  Next
  sets = avkGp[gp]\program[0]\sets | avkGp[gp]\program[1]\sets | avkGp[gp]\program[2]\sets
  For n = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1
    *s\bind\sets[n] = 0
    If (sets & (1 << n)) = 0 : Continue : EndIf
    If avkSetForPipe(c, 0, #ANVIL_VK_MAX_PIPELINES + gp, n) = 0 : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A draw found no descriptor set compatible with the pipeline at a set number its shaders read.") : ProcedureReturn 0 : EndIf
    bound = avkBoundSetSlot(c, 0, n) : *s\bind\sets[n] = avkCbDescSet[bound]
    For k = 0 To #ANVIL_VK_MAX_DYNAMIC - 1 : *s\bind\dynamic[n * #ANVIL_VK_MAX_DYNAMIC + k] = avkCbDescDynamic[bound * #ANVIL_VK_MAX_DYNAMIC + k] : Next
  Next
  For k = 0 To #ANVIL_VK_PUSH_WORDS - 1 : *s\bind\push[k] = avkCbPushWord[c * #ANVIL_VK_PUSH_WORDS + k] : Next
  For k = 0 To #ANVIL_VK_MAX_VERTEX_ATTRIBUTES - 1
    If *g\info[1]\attribute[k] And *s\vertexBuffer[*g\attribute[k]\binding] = 0 : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A draw reads a vertex buffer binding that has no buffer.") : ProcedureReturn 0 : EndIf
  Next
  avkGsSaved[c] = avkSnapNext
  ProcedureReturn avkSnapNext
EndProcedure

Procedure avkGeneralDraw(commandBuffer.i, indexed.i, count.i, instances.i, first.i, vertexOffset.i, firstInstance.i, buffer.i, offset.i, draws.i, stride.i)
  Define c.i = avkRecording(commandBuffer, 1), n.i, op.i, bytes.i = 16 + 4 * indexed
  If c = 0 : ProcedureReturn : EndIf
  If buffer = 0 And (count = 0 Or instances = 0) : ProcedureReturn : EndIf
  If buffer
    If draws = 0 : ProcedureReturn : EndIf
    If (draws > 1 And (stride < bytes Or (stride & 3))) Or (offset & 3) Or avkTransferBufferResolve(buffer, avkPoolDev[avkCmdPool[c]], #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, offset, (draws - 1) * stride * Bool(draws > 1) + bytes, 0) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "An indirect draw needs its arguments in a bound indirect buffer, at an aligned offset and stride.") : ProcedureReturn
    EndIf
  EndIf
  n = avkSnapshot(c) : If n = 0 : ProcedureReturn : EndIf
  If indexed And avkGs[c]\indexBuffer = 0 : avkCbFail(c, #ANVIL_VK_ERR_STATE, "An indexed draw needs an index buffer.") : ProcedureReturn : EndIf
  op = avkGraphicsOp(c, #ANVIL_VK_OP_DRAW) : If op = 0 : ProcedureReturn : EndIf
  avkSnapUses[n] = avkSnapUses[n] + 1 : avkDraw[op]\state = n
  avkDraw[op]\indexed = indexed : avkDraw[op]\count = count : avkDraw[op]\instances = instances : avkDraw[op]\first = first : avkDraw[op]\vertexOffset = vertexOffset : avkDraw[op]\firstInstance = firstInstance
  avkDraw[op]\buffer = buffer : avkDraw[op]\offset = offset : avkDraw[op]\draws = draws : avkDraw[op]\stride = stride
EndProcedure

Procedure avkGeneralClearAttachments(commandBuffer.i, count.i, *what.VkClearAttachment, many.i, *rects)
  Define c.i = avkRecording(commandBuffer, 1), k.i, j.i, op.i, *a.VkClearAttachment, *r.VkClearRect, *sub.AvkPassSub
  If c = 0 : ProcedureReturn : EndIf
  *sub = avkPassSubAt(avkPassOf(avkCbRpHandle[c]), avkCbSubNow[c])
  For k = 0 To count - 1
    *a = *what + k * SizeOf(VkClearAttachment)
    If (*a\aspectMask & #VK_IMAGE_ASPECT_COLOR_BIT) And avkU32(@*a\colorAttachment) >= *sub\colors : Continue : EndIf      ; an unused attachment: nothing to do
    For j = 0 To many - 1
      *r = *rects + j * SizeOf(VkClearRect)
      op = avkGraphicsOp(c, #ANVIL_VK_OP_CLEAR_RECT) : If op = 0 : ProcedureReturn : EndIf
      avkDraw[op]\count = *a\aspectMask : avkDraw[op]\first = avkU32(@*a\colorAttachment)
      avkDraw[op]\x = *r\rect\offset\x : avkDraw[op]\y = *r\rect\offset\y : avkDraw[op]\w = avkU32(@*r\rect\extent\width) : avkDraw[op]\h = avkU32(@*r\rect\extent\height)
      avkCopyRecordedData(@avkDraw[op]\value[0], @*a\clearValue, 16)
    Next
  Next
EndProcedure

; ----------------------------------------------------------------------
;  WHAT SUCH A DEVICE CAN DO
; ----------------------------------------------------------------------
; The features of VkPhysicalDeviceFeatures beyond the older path's, by their place.
Procedure.i avkGeneralFeature(at.i)
  If avkGeneralGraphics() = 0 : ProcedureReturn 0 : EndIf
  Select at
    Case OffsetOf(VkPhysicalDeviceFeatures\imageCubeArray), OffsetOf(VkPhysicalDeviceFeatures\independentBlend), OffsetOf(VkPhysicalDeviceFeatures\multiDrawIndirect) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\drawIndirectFirstInstance), OffsetOf(VkPhysicalDeviceFeatures\depthBiasClamp), OffsetOf(VkPhysicalDeviceFeatures\wideLines) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\largePoints), OffsetOf(VkPhysicalDeviceFeatures\samplerAnisotropy), OffsetOf(VkPhysicalDeviceFeatures\occlusionQueryPrecise) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\inheritedQueries), OffsetOf(VkPhysicalDeviceFeatures\shaderStorageImageExtendedFormats), OffsetOf(VkPhysicalDeviceFeatures\shaderImageGatherExtended) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\fragmentStoresAndAtomics), OffsetOf(VkPhysicalDeviceFeatures\vertexPipelineStoresAndAtomics) : ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure

#ANVIL_VK_STAGE_DESCRIPTORS = 128 : #ANVIL_VK_SET_DESCRIPTORS = 512
Procedure avkSetFloat(*at, whole.i)
  Define v.f = whole : PokeL(*at, PeekL(@v))
EndProcedure
; Everything but what the older path answers already.
Procedure avkGeneralLimits(*l.VkPhysicalDeviceLimits)
  *l\maxUniformBufferRange = 134217728 : *l\maxDrawIndirectCount = $FFFF
  *l\maxPerStageDescriptorSamplers = #ANVIL_VK_STAGE_DESCRIPTORS : *l\maxPerStageDescriptorUniformBuffers = #ANVIL_VK_STAGE_DESCRIPTORS : *l\maxPerStageDescriptorStorageBuffers = #ANVIL_VK_STAGE_DESCRIPTORS
  *l\maxPerStageDescriptorSampledImages = #ANVIL_VK_STAGE_DESCRIPTORS : *l\maxPerStageDescriptorStorageImages = #ANVIL_VK_STAGE_DESCRIPTORS : *l\maxPerStageDescriptorInputAttachments = 8
  *l\maxPerStageResources = 256
  *l\maxDescriptorSetSamplers = #ANVIL_VK_SET_DESCRIPTORS : *l\maxDescriptorSetUniformBuffers = #ANVIL_VK_SET_DESCRIPTORS : *l\maxDescriptorSetStorageBuffers = #ANVIL_VK_SET_DESCRIPTORS
  *l\maxDescriptorSetSampledImages = #ANVIL_VK_SET_DESCRIPTORS : *l\maxDescriptorSetStorageImages = #ANVIL_VK_SET_DESCRIPTORS : *l\maxDescriptorSetInputAttachments = 8
  *l\maxDescriptorSetUniformBuffersDynamic = #ANVIL_VK_MAX_DYNAMIC / 2 : *l\maxDescriptorSetStorageBuffersDynamic = #ANVIL_VK_MAX_DYNAMIC / 2
  *l\maxVertexInputAttributes = #ANVIL_VK_MAX_VERTEX_ATTRIBUTES : *l\maxVertexInputBindings = #ANVIL_VK_MAX_VERTEX_BINDINGS
  *l\maxVertexOutputComponents = #ANVIL_VK_MAX_FRAGMENT_INPUTS : *l\maxFragmentInputComponents = #ANVIL_VK_MAX_FRAGMENT_INPUTS
  *l\maxFragmentCombinedOutputResources = #ANVIL_VK_MAX_COLOR_TARGETS + 2 * #ANVIL_VK_STAGE_DESCRIPTORS
  avkSetFloat(@*l\maxSamplerAnisotropy, 16)
  *l\minTexelOffset = -8 : *l\maxTexelOffset = 7 : *l\minTexelGatherOffset = -8 : *l\maxTexelGatherOffset = 7
  *l\maxFramebufferWidth = #ANVIL_VK_MAX_IMAGE_EXTENT : *l\maxFramebufferHeight = #ANVIL_VK_MAX_IMAGE_EXTENT : *l\maxFramebufferLayers = #ANVIL_VK_MAX_IMAGE_LAYERS
  *l\sampledImageColorSampleCounts = 5 : *l\sampledImageIntegerSampleCounts = 5 : *l\sampledImageDepthSampleCounts = 5 : *l\sampledImageStencilSampleCounts = 5 : *l\storageImageSampleCounts = 1
  *l\discreteQueuePriorities = 2
  avkSetFloat(@*l\pointSizeRange, 1) : avkSetFloat(@*l\pointSizeRange + 4, 512) : PokeL(@*l\pointSizeGranularity, $3E000000)      ; an eighth
  avkSetFloat(@*l\lineWidthRange, 1) : avkSetFloat(@*l\lineWidthRange + 4, 32) : PokeL(@*l\lineWidthGranularity, $3E000000)
  *l\standardSampleLocations = #VK_FALSE : *l\strictLines = #VK_TRUE
  *l\optimalBufferCopyRowPitchAlignment = 1
EndProcedure
