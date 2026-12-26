; Render passes, framebuffers, graphics pipelines and draws of every kind core
; Vulkan 1.0 has, where #ANVIL_VK_GENERAL is 1 (vk_sizes.pbi). The files
; vk_older_*.pbi have theirs for the others.
; SPDX-License-Identifier: MIT
;
; A subpass is one job of the backend: what an earlier one wrote is stored and
; loaded again. A recorded draw names a snapshot of everything bound; draws in a
; row share it, and with it the uniform words and records made for the job.

; ----------------------------------------------------------------------
;  RENDER PASSES AND FRAMEBUFFERS
; ----------------------------------------------------------------------
Structure AvkPassAttachment Align #PB_Structure_AlignC
  format.l : samples.l : load.l : store.l : stencilLoad.l : stencilStore.l
  first.l : last.l                       ; the subpasses that use it, -1 for none
EndStructure
Structure AvkPassSub Align #PB_Structure_AlignC
  colors.l : color.l[4] : resolve.l[4] : depth.l       ; attachments, -1 for none
  depthResolve.l : resolved.l                          ; and which aspects go there, bit 0 depth, bit 1 stencil
  views.l                                              ; a bit a view, 0 without multiview
  uses.q                                               ; a bit an attachment, for passes with views
EndStructure
Structure AvkPassObject Align #PB_Structure_AlignC
  generation.i : device.i : block.i : attachments.i : subs.i : inFlight.i
EndStructure
Structure AvkFrameObject Align #PB_Structure_AlignC
  generation.i : device.i : block.i : views.i : width.i : height.i : layers.i : inFlight.i
  later.i                                ; the views come with the command that begins the pass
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
  Define k.i, *a.AvkPassAttachment, *b.AvkPassSub
  If *ref = 0 : ProcedureReturn -1 : EndIf
  k = avkU32(@*ref\attachment) : If k = #VK_ATTACHMENT_UNUSED : ProcedureReturn -1 : EndIf
  If k >= avkPasses[s]\attachments : ProcedureReturn -2 : EndIf
  *a = avkPassAttachmentAt(s, k) : *b = avkPassSubAt(s, sub) : If k < 64 : *b\uses = *b\uses | (1 << k) : EndIf
  If *a\first < 0 Or *a\first > sub : *a\first = sub : EndIf : If *a\last < sub : *a\last = sub : EndIf
  ProcedureReturn k
EndProcedure

; Is attachment at used before (or after) subpass which, by a subpass that has the
; view if views matter?
Procedure.i avkPassElsewhere(s.i, at.i, which.i, view.i, after.i)
  Define *a.AvkPassAttachment = avkPassAttachmentAt(s, at), *b.AvkPassSub, k.i, last.i = which - 1
  If view < 0 : If after : ProcedureReturn Bool(*a\last > which) : EndIf : ProcedureReturn Bool(*a\first < which) : EndIf
  If after : k = which + 1 : last = avkPasses[s]\subs - 1 : EndIf
  While k <= last
    *b = avkPassSubAt(s, k) : If (*b\uses & (1 << at)) And (*b\views & (1 << view)) : ProcedureReturn 1 : EndIf
    k = k + 1
  Wend
  ProcedureReturn 0
EndProcedure
; A place for a pass with zeros in it: its slot, or an error below 0.
Procedure.i avkPassMake(d.i, attachments.i, subs.i)
  Define s.i, k.i, bytes.i = attachments * SizeOf(AvkPassAttachment) + subs * SizeOf(AvkPassSub), at.i
  s = avkPlace(0, @avkPasses[0]\device, SizeOf(AvkPassObject), #ANVIL_VK_PASS_SLOTS)
  If s > #ANVIL_VK_PASS_SLOTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkPasses[s]\block = avkHostAlloc(bytes) : If avkPasses[s]\block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  at = avkHostAddress(avkPasses[s]\block) : For k = 0 To bytes - 4 Step 4 : PokeL(at + k, 0) : Next
  avkPasses[s]\attachments = attachments : avkPasses[s]\subs = subs : avkPasses[s]\inFlight = 0
  ProcedureReturn s
EndProcedure
; Only the first n attachments of a pass are used: its subpass moves up behind them.
Procedure avkCompactPass(s.i, n.i)
  Define sub.AvkPassSub
  avkCopyRecordedData(@sub, avkPassSubAt(s, 0), SizeOf(AvkPassSub)) : avkPasses[s]\attachments = n : avkCopyRecordedData(avkPassSubAt(s, 0), @sub, SizeOf(AvkPassSub))
EndProcedure
Procedure.i avkPassToken(s.i, d.i)
  avkPasses[s]\generation = avkNextGen(avkPasses[s]\generation) : avkPasses[s]\device = d
  ProcedureReturn avkToken(#ANVIL_VK_TYPE_RENDER_PASS, #ANVIL_VK_MAX_RENDER_PASSES + s, avkPasses[s]\generation)
EndProcedure

Procedure.i avkGeneralPassCreate(device.i, *ci.VkRenderPassCreateInfo, *out)
  Define d.i = avkDevSlot(device), s.i, n.i = avkU32(@*ci\attachmentCount), m.i = avkU32(@*ci\subpassCount), k.i, j.i, r.i, bad.i, samples.i
  Define *in.VkAttachmentDescription, *a.AvkPassAttachment, *from.VkSubpassDescription, *sub.AvkPassSub, info.AnvilVkFormatInfo, *views.VkRenderPassMultiviewCreateInfo = avkNext(*ci, #VK_STRUCTURE_TYPE_RENDER_PASS_MULTIVIEW_CREATE_INFO)
  PokeI(*out, #VK_NULL_HANDLE)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If *ci\flags Or m < 1 Or *ci\pSubpasses = 0 Or (n And *ci\pAttachments = 0) Or (avkU32(@*ci\dependencyCount) And *ci\pDependencies = 0) : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateRenderPass needs a subpass, and an array for every count.") : EndIf
  s = avkPassMake(d, n, m) : If s < 1 : ProcedureReturn s : EndIf
  For k = 0 To n - 1
    *in = *ci\pAttachments + k * SizeOf(VkAttachmentDescription) : *a = avkPassAttachmentAt(s, k)
    *a\format = *in\format : *a\samples = *in\samples : *a\load = *in\loadOp : *a\store = *in\storeOp : *a\stencilLoad = *in\stencilLoadOp : *a\stencilStore = *in\stencilStoreOp : *a\first = -1 : *a\last = -1
    If avkBackendFormatInfo(avkU32(@*in\format), @info) = 0 Or (info\flags & (#ANVIL_VK_FORMAT_TARGET | #ANVIL_VK_FORMAT_DEPTH)) = 0 Or (*in\samples <> 1 And *in\samples <> 4) : bad = 1 : EndIf
  Next
  For k = 0 To m - 1
    *from = *ci\pSubpasses + k * SizeOf(VkSubpassDescription) : *sub = avkPassSubAt(s, k) : samples = 0
    If *from\pipelineBindPoint <> #VK_PIPELINE_BIND_POINT_GRAPHICS Or avkU32(@*from\colorAttachmentCount) > #ANVIL_VK_MAX_COLOR_TARGETS : bad = 2 : Break : EndIf
    *sub\colors = *from\colorAttachmentCount : *sub\depthResolve = -1
    If *views : If k < avkU32(@*views\subpassCount) : *sub\views = PeekL(*views\pViewMasks + k * 4) : EndIf : EndIf
    If *sub\views And n > 64 : bad = 2 : EndIf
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
      r = avkU32(*from\pPreserveAttachments + j * 4) : If r >= n : bad = 2 : Else : *a = avkPassAttachmentAt(s, r) : If *a\first >= 0 : *a\last = k : If r < 64 : *sub\uses = *sub\uses | (1 << r) : EndIf : EndIf : EndIf
    Next
  Next
  If bad
    avkHostFree(avkPasses[s]\block)
    If bad = 1 : ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateRenderPass was given an attachment of a format or sample count this device cannot render.") : EndIf
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateRenderPass was given a subpass that is no graphics subpass, has more than four colors, or names an attachment the pass does not have.")
  EndIf
  PokeI(*out, avkPassToken(s, d))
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
  s = avkPlace(0, @avkPasses[0]\device, SizeOf(AvkPassObject), #ANVIL_VK_PASS_SLOTS)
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
  Define d.i = avkDevSlot(device), s.i, p.i = avkPassOf(*ci\renderPass), n.i = avkU32(@*ci\attachmentCount), k.i, iv.i, img.i, level.i, w.i = avkU32(@*ci\width), h.i = avkU32(@*ci\height), *a.AvkPassAttachment, later.i = Bool(*ci\flags & #VK_FRAMEBUFFER_CREATE_IMAGELESS_BIT)
  PokeI(*out, #VK_NULL_HANDLE)
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If n <> avkPasses[p]\attachments Or (n And *ci\pAttachments = 0 And later = 0) Or (*ci\flags & ~#VK_FRAMEBUFFER_CREATE_IMAGELESS_BIT) Or w < 1 Or h < 1 Or w > #ANVIL_VK_MAX_IMAGE_EXTENT Or h > #ANVIL_VK_MAX_IMAGE_EXTENT Or avkU32(@*ci\layers) < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer needs as many views as the render pass has attachments, and an extent inside the device's limits.")
  EndIf
  For k = 0 To (n - 1) * Bool(later = 0) - later
    iv = avkIvSlot(PeekI(*ci\pAttachments + k * 8)) : If iv = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    img = avkImgSlot(avkIvImage[iv]) : *a = avkPassAttachmentAt(p, k) : level = avkIvBaseMip[iv]
    If img = 0 Or avkIvDev[iv] <> d Or avkIvFormat[iv] <> avkU32(@*a\format) Or avkImgSamples[img] <> *a\samples Or avkIvMipCount[iv] <> 1 Or w > avkMipDimension(avkImgW[img], level) Or h > avkMipDimension(avkImgH[img], level)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer was given a view that does not fit its attachment: another format or sample count, more than one level, or smaller than the framebuffer.")
    EndIf
  Next
  s = avkPlace(1, @avkFrames[0]\device, SizeOf(AvkFrameObject), #ANVIL_VK_FRAME_SLOTS)
  If s > #ANVIL_VK_FRAME_SLOTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkFrames[s]\block = avkHostAlloc(n * 8 + 8) : If avkFrames[s]\block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  If later = 0 : avkCopyRecordedData(avkHostAddress(avkFrames[s]\block), *ci\pAttachments, n * 8) : EndIf
  avkFrames[s]\later = later : avkFrames[s]\views = n : avkFrames[s]\width = w : avkFrames[s]\height = h : avkFrames[s]\layers = avkU32(@*ci\layers)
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
; A pipeline's record is made with it and goes with it: 2,350 bytes that sixteen
; thousand places would take all the time. What outlives it is the count of its
; place, so that a handle of the one before is not taken for the next.
Global Dim avkGpAt.i[#ANVIL_VK_GRAPHICS_PIPELINES + 1]
Global Dim avkGpStore.i[#ANVIL_VK_GRAPHICS_PIPELINES + 1]
Global Dim avkGpGen.l[#ANVIL_VK_GRAPHICS_PIPELINES + 1]
; A free place with an empty record that belongs to device d; 0 when there is none, *rc says why.
Procedure.i avkGpNew(d.i, *rc)
  Define s.i, k.i, *p.AvkGraphicsPipeline
  s = avkPlace(12, @avkGpStore[0], SizeOf(.i), #ANVIL_VK_GRAPHICS_PIPELINES)
  If s > #ANVIL_VK_GRAPHICS_PIPELINES : PokeI(*rc, #VK_ERROR_TOO_MANY_OBJECTS) : ProcedureReturn 0 : EndIf
  avkGpStore[s] = avkHostAlloc(SizeOf(AvkGraphicsPipeline))
  If avkGpStore[s] = 0 : PokeI(*rc, #VK_ERROR_OUT_OF_HOST_MEMORY) : ProcedureReturn 0 : EndIf
  *p = avkHostAddress(avkGpStore[s]) : For k = 0 To SizeOf(AvkGraphicsPipeline) - 8 Step 8 : PokeI(*p + k, 0) : Next
  avkGpAt[s] = *p : *p\device = d
  ProcedureReturn s
EndProcedure
Procedure avkGpGone(s.i)
  avkHostFree(avkGpStore[s]) : avkGpStore[s] = 0 : avkGpAt[s] = 0
EndProcedure
Procedure.i avkGpName(s.i)               ; its handle, new for this place
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  avkGpGen[s] = avkNextGen(avkGpGen[s]) : *gp_s\generation = avkGpGen[s]
  ProcedureReturn avkToken(#ANVIL_VK_TYPE_PIPELINE, #ANVIL_VK_MAX_PIPELINES + s, avkGpGen[s])
EndProcedure
#ANVIL_VK_BINNING = 0 : #ANVIL_VK_VERTEX = 1 : #ANVIL_VK_FRAGMENT = 2

Procedure.i avkGpOf(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_PIPELINE, #ANVIL_VK_MAX_PIPELINES + #ANVIL_VK_GRAPHICS_PIPELINES) - #ANVIL_VK_MAX_PIPELINES
  If s < 1 : ProcedureReturn 0 : EndIf
  If avkGpAt[s] = 0 Or avkGpGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkGpCodeBase(h.i)
  Define s.i = avkGpOf(h) : If s = 0 : ProcedureReturn 0 : EndIf
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  ProcedureReturn *gp_s\g\codeBase
EndProcedure
; The states of Vulkan 1.3 have large numbers; they stand from bit 10 on.
#ANVIL_VK_DYNAMIC_CULL = 10 : #ANVIL_VK_DYNAMIC_FRONT = 11 : #ANVIL_VK_DYNAMIC_TOPOLOGY = 12 : #ANVIL_VK_DYNAMIC_VIEWPORTS = 13 : #ANVIL_VK_DYNAMIC_SCISSORS = 14 : #ANVIL_VK_DYNAMIC_STRIDE = 15
#ANVIL_VK_DYNAMIC_DEPTH_TEST = 16 : #ANVIL_VK_DYNAMIC_DEPTH_WRITE = 17 : #ANVIL_VK_DYNAMIC_DEPTH_COMPARE = 18 : #ANVIL_VK_DYNAMIC_STENCIL_TEST = 20 : #ANVIL_VK_DYNAMIC_STENCIL_OP = 21
#ANVIL_VK_DYNAMIC_DISCARD = 23 : #ANVIL_VK_DYNAMIC_BIAS_ON = 24 : #ANVIL_VK_DYNAMIC_RESTART = 26
Procedure.i avkDynamicBit(state.i)
  If state >= #VK_DYNAMIC_STATE_CULL_MODE And state <= #VK_DYNAMIC_STATE_STENCIL_OP : ProcedureReturn #ANVIL_VK_DYNAMIC_CULL + state - #VK_DYNAMIC_STATE_CULL_MODE : EndIf
  If state >= #VK_DYNAMIC_STATE_RASTERIZER_DISCARD_ENABLE And state <= #VK_DYNAMIC_STATE_PRIMITIVE_RESTART_ENABLE : ProcedureReturn #ANVIL_VK_DYNAMIC_DISCARD + state - #VK_DYNAMIC_STATE_RASTERIZER_DISCARD_ENABLE : EndIf
  If state < 10 : ProcedureReturn state : EndIf
  ProcedureReturn 31                      ; of an extension this device does not have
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
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  Define rc.i, bit.i = #VK_SHADER_STAGE_VERTEX_BIT, kept.i
  *job\stage = #SpvExecutionModelVertex : If which = #ANVIL_VK_FRAGMENT : *job\stage = #SpvExecutionModelFragment : bit = #VK_SHADER_STAGE_FRAGMENT_BIT : EndIf
  If *gp_s\source And lay < 0 : kept = avkKeptSource(*gp_s\source, Bool(which = #ANVIL_VK_FRAGMENT), *job) : EndIf
  If *st
    rc = avkStageSource(*gp_s\device, *st, *job) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ElseIf kept = 0
    *job\entry = "main"
    If which < #ANVIL_VK_FRAGMENT : *job\code = ?avkShader_clear : *job\codeBytes = #ANVIL_VK_CLEAR_BYTES
    ElseIf own & #ANVIL_VK_OWN_PICTURE
      *job\code = ?avkShader_picture_float : *job\codeBytes = #ANVIL_VK_PICTURE_FLOAT_BYTES : If own & #ANVIL_VK_OWN_WORDS : *job\code = ?avkShader_picture_word : *job\codeBytes = #ANVIL_VK_PICTURE_WORD_BYTES : EndIf
      avkOwnMap[2] = 4 : avkOwnMap[4] = 1 : avkOwnMap[5] = 4 : avkOwnMap[6] = 4 : avkOwnData[0] = own >> #ANVIL_VK_OWN_KIND : avkOwnData[1] = Bool(own & #ANVIL_VK_OWN_SMOOTH)
      *job\specMap = @avkOwnMap[0] : *job\specCount = 2 : *job\specData = @avkOwnData[0] : *job\specBytes = 8
    ElseIf own = 1 And *gp_s\g\colors : *job\code = ?avkShader_clear_float : *job\codeBytes = #ANVIL_VK_CLEAR_FLOAT_BYTES
    ElseIf own = 2 And *gp_s\g\colors : *job\code = ?avkShader_clear_word : *job\codeBytes = #ANVIL_VK_CLEAR_WORD_BYTES
    Else : *job\code = ?avkShader_nothing : *job\codeBytes = #ANVIL_VK_NOTHING_BYTES : EndIf      ; a pipeline without a fragment shader still runs one
  EndIf
  rc = avkBackendProgramCompile(*job) : If rc <> #VK_SUCCESS : ProcedureReturn avkFault(rc, *job\error) : EndIf
  ProcedureReturn avkProgramKeep(@*gp_s\program[which], lay, *job, bit)
EndProcedure

Procedure avkGpFree(s.i)
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  Define k.i
  For k = 0 To 2 : If *gp_s\program[k]\store : avkHostFree(*gp_s\program[k]\store) : *gp_s\program[k]\store = 0 : EndIf : Next
  If *gp_s\code : avkInternalFree(*gp_s\code) : *gp_s\code = 0 : EndIf
  If *gp_s\source : avkHostFree(*gp_s\source) : *gp_s\source = 0 : EndIf
  avkGpGone(s)
EndProcedure
Procedure avkGpDrop(s.i)
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  Define t.i = *gp_s\twin
  Define *gp_t.AvkGraphicsPipeline = avkGpAt[t]
  If t : *gp_t\source = 0 : *gp_s\twin = 0 : avkGpFree(t) : EndIf
  avkGpFree(s)
EndProcedure

; The three programs of a pipeline whose fixed part is filled in, and the attributes'
; default values behind them. The pipeline is gone when it fails.
Procedure.i avkGpBuild(s.i, *vs.VkPipelineShaderStageCreateInfo, *fs.VkPipelineShaderStageCreateInfo, lay.i, own.i, first.i)
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  Define k.i, n.i, rc.i, bytes.i, base.i, *g.AnvilVkGraphics = @*gp_s\g, *st, Dim job.AnvilVkBackendProgram[3], Dim list.l[#ANVIL_VK_MAX_VARYINGS], Dim at.i[3]
  ; --- the programs: the fragment shader says what the vertex shader hands on
  For n = 2 To 0 Step -1
    job[n]\key\points = Bool(*g\fixed\topology = #VK_PRIMITIVE_TOPOLOGY_POINT_LIST) : job[n]\key\samples = *g\samples : job[n]\key\alphaCover = *g\alphaCover : job[n]\key\alphaOne = *g\alphaOne : job[n]\key\clip = *g\clip : job[n]\key\blueFirst = *g\blueFirst : job[n]\key\first = first : job[n]\key\flatDepth = *g\flatDepth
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
  rc = avkHeapBind() : If rc = #VK_SUCCESS : *gp_s\code = avkInternalAlloc(bytes) : If *gp_s\code = 0 : rc = #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf : EndIf
  If rc = #VK_SUCCESS
    base = avkInternalBase(*gp_s\code)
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
  Define *gp_t.AvkGraphicsPipeline
  Define *gp_g.AvkGraphicsPipeline = avkGpAt[g]
  Define t.i, k.i, rc.i
  If *gp_g\source = 0 Or *gp_g\g\flatDepth : ProcedureReturn g : EndIf
  If avkNearlyFlat(@*s\viewport[0]) = 0 : ProcedureReturn g : EndIf
  If *gp_g\twin : ProcedureReturn *gp_g\twin : EndIf
  t = avkGpNew(*gp_g\device, @rc) : *gp_t = avkGpAt[t]
  If t = 0 : avkFault(rc, "A viewport with equal depths needs a pipeline of its own, and there is no room for it.") : ProcedureReturn 0 : EndIf
  *gp_t\source = *gp_g\source
  avkCopyRecordedData(@*gp_t\g, @*gp_g\g, SizeOf(AnvilVkGraphics)) : *gp_t\g\flatDepth = 1
  k = *gp_g\source : If avkGpBuild(t, 0, 0, -1, 0, 0) <> #VK_SUCCESS : *gp_g\source = 0 : ProcedureReturn 0 : EndIf
  *gp_g\twin = t
  ProcedureReturn t
EndProcedure

Procedure.i avkGpInput(*g.AnvilVkGraphics, *vi.VkPipelineVertexInputStateCreateInfo)
  Define k.i, n.i, loc.i, how.i, described.i, *a.VkVertexInputAttributeDescription, *b.VkVertexInputBindingDescription
  If *vi = 0 : ProcedureReturn 1 : EndIf
  For k = 0 To avkU32(@*vi\vertexBindingDescriptionCount) - 1
    *b = *vi\pVertexBindingDescriptions + k * SizeOf(VkVertexInputBindingDescription) : n = avkU32(@*b\binding) : If n >= #ANVIL_VK_MAX_VERTEX_BINDINGS : ProcedureReturn 0 : EndIf
    *g\fixed\stride[n] = *b\stride : *g\rate[n] = *b\inputRate : described = described | (1 << n)
  Next
  For k = 0 To avkU32(@*vi\vertexAttributeDescriptionCount) - 1
    *a = *vi\pVertexAttributeDescriptions + k * SizeOf(VkVertexInputAttributeDescription) : loc = avkU32(@*a\location)
    n = avkU32(@*a\binding) : If n >= #ANVIL_VK_MAX_VERTEX_BINDINGS : ProcedureReturn 0 : EndIf
    If loc >= #ANVIL_VK_MAX_VERTEX_ATTRIBUTES Or (described & (1 << n)) = 0 Or avkBackendVertexFormat(avkU32(@*a\format), @how) = 0 : ProcedureReturn 0 : EndIf
    *g\attribute[loc]\format = *a\format : *g\attribute[loc]\binding = *a\binding : *g\attribute[loc]\offset = *a\offset
    If how & $100 : *g\blueFirst = *g\blueFirst | (1 << loc) : EndIf
  Next
  ProcedureReturn 1
EndProcedure

; Where a SPIR-V module makes id: the type, constant or variable. 0 if it does not.
Procedure.i avkSpirvDefines(*code, words.i, id.i)
  Define at.i = 5, op.i, n.i
  While at < words
    op = PeekL(*code + at * 4) & $FFFF : n = (PeekL(*code + at * 4) >> 16) & $FFFF : If n = 0 Or op = 54 : Break : EndIf
    If (op >= 19 And op <= 33 And PeekL(*code + at * 4 + 4) = id) Or ((op = 43 Or op = 50 Or op = 59) And PeekL(*code + at * 4 + 8) = id) : ProcedureReturn at : EndIf
    at = at + n
  Wend
  ProcedureReturn 0
EndProcedure
; How many clip distances a vertex shader writes: as many as its array has. A module
; that writes none may declare them all the same, but has no capability for them.
Procedure.i avkClipDistances(*code, words.i)
  Define at.i = 5, op.i, n.i, used.i, block.i, member.i, one.i, typ.i
  While at < words
    op = PeekL(*code + at * 4) & $FFFF : n = (PeekL(*code + at * 4) >> 16) & $FFFF : If n = 0 Or op = 54 : Break : EndIf
    If op = 17 And PeekL(*code + at * 4 + 4) = 32 : used = 1 : EndIf
    If op = 72 And n = 5 : If PeekL(*code + at * 4 + 12) = 11 And PeekL(*code + at * 4 + 16) = 3 : block = PeekL(*code + at * 4 + 4) : member = PeekL(*code + at * 4 + 8) : EndIf : EndIf
    If op = 71 And n = 4 : If PeekL(*code + at * 4 + 8) = 11 And PeekL(*code + at * 4 + 12) = 3 : one = PeekL(*code + at * 4 + 4) : EndIf : EndIf
    at = at + n
  Wend
  If used = 0 : ProcedureReturn 0 : EndIf
  If one                                                                  ; a variable: its pointer's type
    at = avkSpirvDefines(*code, words, one) : If at : at = avkSpirvDefines(*code, words, PeekL(*code + at * 4 + 4)) : EndIf : If at : typ = PeekL(*code + at * 4 + 12) : EndIf
  ElseIf block : at = avkSpirvDefines(*code, words, block) : If at : typ = PeekL(*code + at * 4 + 8 + member * 4) : EndIf : EndIf
  at = 0 : If typ : at = avkSpirvDefines(*code, words, typ) : EndIf
  If at : at = avkSpirvDefines(*code, words, PeekL(*code + at * 4 + 12)) : EndIf
  If at = 0 : ProcedureReturn 0 : EndIf
  n = PeekL(*code + at * 4 + 12) : If n < 0 Or n > 8 : n = 8 : EndIf
  ProcedureReturn n
EndProcedure

Procedure.i avkGeneralPipelineCreate(device.i, *ci.VkGraphicsPipelineCreateInfo, *out)
  Define *gp_s.AvkGraphicsPipeline
  Define d.i = avkDevSlot(device), s.i, k.i, rc.i, lay.i = avkLaySlot(*ci\layout), pass.i = avkPassOf(*ci\renderPass), *g.AnvilVkGraphics, *sub.AvkPassSub, *a.AvkPassAttachment
  Define *st.VkPipelineShaderStageCreateInfo, *vs.VkPipelineShaderStageCreateInfo, *fs.VkPipelineShaderStageCreateInfo, *ia.VkPipelineInputAssemblyStateCreateInfo = *ci\pInputAssemblyState
  Define *rs.VkPipelineRasterizationStateCreateInfo = *ci\pRasterizationState, *vp.VkPipelineViewportStateCreateInfo = *ci\pViewportState, *ms.VkPipelineMultisampleStateCreateInfo = *ci\pMultisampleState
  Define *ds.VkPipelineDepthStencilStateCreateInfo = *ci\pDepthStencilState, *cb.VkPipelineColorBlendStateCreateInfo = *ci\pColorBlendState, *dy.VkPipelineDynamicStateCreateInfo = *ci\pDynamicState
  Define *dr.VkPipelineRenderingCreateInfo = avkNext(*ci, #VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO)
  PokeI(*out, #VK_NULL_HANDLE)
  If d = 0 Or lay = 0 Or (pass = 0 And *ci\renderPass) : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkLayDev[lay] <> d Or (pass And avkPasses[pass]\device <> d) : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If (pass And avkU32(@*ci\subpass) >= avkPasses[pass]\subs) Or *ci\pStages = 0 Or *ia = 0 Or *rs = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines needs stages, input assembly, rasterization and a subpass of its render pass.") : EndIf
  For k = 0 To avkU32(@*ci\stageCount) - 1
    *st = *ci\pStages + k * SizeOf(VkPipelineShaderStageCreateInfo)
    If *st\pName = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A shader stage needs the name of its entry point.") : EndIf
    Select avkU32(@*st\stage)
      Case #VK_SHADER_STAGE_VERTEX_BIT : *vs = *st
      Case #VK_SHADER_STAGE_FRAGMENT_BIT : *fs = *st
      Default : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Geometry and tessellation shaders need features this device does not have.")
    EndSelect
  Next
  If *vs = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A graphics pipeline needs a vertex shader.") : EndIf
  s = avkGpNew(d, @rc) : *gp_s = avkGpAt[s] : If s = 0 : ProcedureReturn rc : EndIf
  *g = @*gp_s\g
  ; --- fixed functions
  *g\fixed\topology = *ia\topology : *g\fixed\restart = *ia\primitiveRestartEnable : *g\fixed\discard = *rs\rasterizerDiscardEnable
  *g\fixed\cull = *rs\cullMode : *g\fixed\front = *rs\frontFace : *g\fixed\biasOn = *rs\depthBiasEnable : *g\bias[0] = PeekL(@*rs\depthBiasConstantFactor) : *g\bias[1] = PeekL(@*rs\depthBiasClamp) : *g\bias[2] = PeekL(@*rs\depthBiasSlopeFactor) : *g\lineWidth = PeekL(@*rs\lineWidth)
  If *g\fixed\topology > #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Primitives with neighbours and patches need features this device does not have.") : EndIf
  *g\fill = *rs\polygonMode : If *g\fill > #VK_POLYGON_MODE_POINT Or *rs\depthClampEnable : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Depth clamping needs a feature this device does not have.") : EndIf
  If *dy : For k = 0 To avkU32(@*dy\dynamicStateCount) - 1 : *g\dynamic = *g\dynamic | (1 << avkDynamicBit(avkU32(*dy\pDynamicStates + k * 4))) : Next : EndIf
  If avkIsDynamic(*g, #ANVIL_VK_DYNAMIC_VIEWPORTS) : *g\dynamic = *g\dynamic | (1 << #VK_DYNAMIC_STATE_VIEWPORT) : EndIf
  If avkIsDynamic(*g, #ANVIL_VK_DYNAMIC_SCISSORS) : *g\dynamic = *g\dynamic | (1 << #VK_DYNAMIC_STATE_SCISSOR) : EndIf
  If avkIsDynamic(*g, #ANVIL_VK_DYNAMIC_DISCARD) : *g\fixed\discard = 0 : EndIf
  *g\samples = 1 : *g\sampleMask = -1
  If pass
    *sub = avkPassSubAt(pass, avkU32(@*ci\subpass)) : *g\colors = *sub\colors
    For k = 0 To *g\colors - 1 : If *sub\color[k] >= 0 : *a = avkPassAttachmentAt(pass, *sub\color[k]) : *g\format[k] = *a\format : EndIf : Next
    If *sub\depth >= 0 : *a = avkPassAttachmentAt(pass, *sub\depth) : *g\depthFormat = *a\format : *g\parts = avkImageAspect(*a\format) >> 1 : EndIf
  ElseIf *dr
    *g\colors = *dr\colorAttachmentCount : If *g\colors > #ANVIL_VK_MAX_COLOR_TARGETS : avkGpDrop(s) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    For k = 0 To *g\colors - 1 : *g\format[k] = PeekL(*dr\pColorAttachmentFormats + k * 4) : Next
    *g\depthFormat = *dr\depthAttachmentFormat : If *g\depthFormat = 0 : *g\depthFormat = *dr\stencilAttachmentFormat : EndIf
    *g\parts = Bool(*dr\depthAttachmentFormat) | (Bool(*dr\stencilAttachmentFormat) << 1)
  EndIf
  If *g\fixed\discard = 0
    If *ms
      *g\samples = *ms\rasterizationSamples : *g\alphaCover = *ms\alphaToCoverageEnable : *g\alphaOne = *ms\alphaToOneEnable : If *ms\pSampleMask : *g\sampleMask = PeekL(*ms\pSampleMask) : EndIf
      If (*g\samples <> 1 And *g\samples <> 4) : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "This device renders one or four samples.") : EndIf
      ; More than a quarter of the samples: then all of them.
      *g\bySample = Bool(*ms\sampleShadingEnable And (PeekL(@*ms\minSampleShading) & $FFFFFFFF) > $3E800000 And PeekL(@*ms\minSampleShading) > 0)
    EndIf
    If *vp
      If avkIsDynamic(*g, #VK_DYNAMIC_STATE_VIEWPORT) = 0 And *vp\pViewports : avkCopyRecordedData(@*g\viewport[0], *vp\pViewports, 24) : EndIf
      If avkIsDynamic(*g, #VK_DYNAMIC_STATE_SCISSOR) = 0 And *vp\pScissors : avkCopyRecordedData(@*g\scissor[0], *vp\pScissors, 16) : EndIf
    EndIf
    If *ds And *g\depthFormat
      *g\fixed\depthTest = *ds\depthTestEnable : *g\fixed\depthWrite = *ds\depthWriteEnable : *g\fixed\depthCompare = *ds\depthCompareOp : *g\fixed\stencilTest = *ds\stencilTestEnable
      avkCopyRecordedData(@*g\stencil[0], @*ds\front, SizeOf(VkStencilOpState)) : avkCopyRecordedData(@*g\stencil[1], @*ds\back, SizeOf(VkStencilOpState))
      For k = 0 To 1 : *g\fixed\ops[k * 4] = *g\stencil[k]\failOp : *g\fixed\ops[k * 4 + 1] = *g\stencil[k]\passOp : *g\fixed\ops[k * 4 + 2] = *g\stencil[k]\depthFailOp : *g\fixed\ops[k * 4 + 3] = *g\stencil[k]\compareOp : Next
    EndIf
    If *cb
      For k = 0 To avkU32(@*cb\attachmentCount) - 1
        If k < 4 : avkCopyRecordedData(@*g\blend[k], *cb\pAttachments + k * SizeOf(VkPipelineColorBlendAttachmentState), SizeOf(VkPipelineColorBlendAttachmentState)) : EndIf
      Next
      For k = 0 To 3 : *g\constants[k] = PeekL(@*cb\blendConstants + k * 4) : Next
      If *cb\logicOpEnable : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Logic operations need a feature this device does not have.") : EndIf
    EndIf
  EndIf
  If avkGpInput(*g, *ci\pVertexInputState) = 0 : avkGpDrop(s) : ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "A vertex attribute has a format or a location this device has not, or a binding the pipeline does not describe.") : EndIf
  *g\outputs = (1 << *g\colors) - 1 : If *g\fixed\discard : *fs = 0 : EndIf
  ; A viewport whose depths are (nearly) one has no scale the chip can clip with: then
  ; the fragment shader maps the depth. With a viewport that comes later the shaders
  ; are kept, in case that needs such a twin.
  If *g\depthFormat And *g\fixed\discard = 0
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_VIEWPORT) = 0 : *g\flatDepth = avkNearlyFlat(@*g\viewport[0])
    Else : *gp_s\source = avkKeepStages(d, *vs, *fs) : If *gp_s\source = 0 : avkGpDrop(s) : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf : EndIf
  EndIf
  k = avkShSlot(*vs\module) : If k : *g\clip = avkClipDistances(avkHostAddress(avkShCode[k]), avkShWords[k]) : EndIf
  rc = avkGpBuild(s, *vs, *fs, lay, 0, 0) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  avkPipeTakeLayout(#ANVIL_VK_MAX_PIPELINES + s, lay)
  PokeI(*out, avkGpName(s))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure avkGeneralPipelineDestroy(device.i, h.i)
  Define s.i = avkGpOf(h)
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  If s = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyPipeline was given a pipeline that is not live.") : ProcedureReturn : EndIf
  If *gp_s\device <> avkDevSlot(device) Or *gp_s\inFlight : avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyPipeline was given a pipeline of another device, or one a submission still uses.") : ProcedureReturn : EndIf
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
; AN EQUAL STATE IS THE SNAPSHOT IT ALREADY HAS. A program that draws with a few pipelines in turn - one
; shape with this one, the next with that - changes its state for every draw and comes back to states it
; had a moment before. Each used to be a snapshot of its own, and each snapshot is made ready for the
; graphics unit by itself when the pass runs: 9.5 microseconds a draw on the Raspberry Pi 4, more than the
; draw (2026-12-25). So the last four snapshots of a pipeline are kept at hand, and a new one that is the
; same to the byte as one of them is that one. They are kept by pipeline, so that a pipeline whose every
; draw has numbers of its own - a line of text and its color - does not push the others out. A snapshot is
; what it holds and nothing else: whoever recorded it, an equal one may be shared while it is in use.
#ANVIL_VK_RECENT_ROWS = 64
#ANVIL_VK_RECENT_STATES = 4
Global Dim avkSnapRecent.i[#ANVIL_VK_RECENT_ROWS * #ANVIL_VK_RECENT_STATES]
Global Dim avkSnapRecentAt.i[#ANVIL_VK_RECENT_ROWS]
Procedure.i avkSameState(*a, *b)
  Define k.i
  For k = 0 To SizeOf(AnvilVkDrawState) - 8 Step 8
    If PeekQ(*a + k) <> PeekQ(*b + k) : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure
Global Dim avkDraw.AnvilVkGraphicsOp[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkCbSubNow.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

Procedure avkGraphicsReset(c.i)
  Define k.i
  For k = 0 To SizeOf(AnvilVkDrawState) - 8 Step 8 : PokeI(@avkGs[c] + k, 0) : Next
  avkGsSaved[c] = 0
EndProcedure
; Draws one after another in the same state share an operation: from the second on their numbers stand in a host
; block, five words each. In front of them: how many operations use the block, and how many draws it has room for.
#ANVIL_VK_DRAW_WORDS = 20
Procedure.i avkDrawListAt(block.i, n.i) : ProcedureReturn avkHostAddress(block) + 16 + n * #ANVIL_VK_DRAW_WORDS : EndProcedure
Procedure avkDrawListPut(at.i, count.i, instances.i, first.i, vertexOffset.i, firstInstance.i)
  PokeL(at, count) : PokeL(at + 4, instances) : PokeL(at + 8, first) : PokeL(at + 12, vertexOffset) : PokeL(at + 16, firstInstance)
EndProcedure
Procedure avkDrawListDrop(block.i)
  Define at.i
  If block = 0 : ProcedureReturn : EndIf
  at = avkHostAddress(block) : PokeL(at, PeekL(at) - 1) : If PeekL(at) = 0 : avkHostFree(block) : EndIf
EndProcedure
; Into the last operation, if that is a draw in this state. 0 when the draw needs an operation of its own.
Procedure.i avkDrawJoin(c.i, state.i, indexed.i, count.i, instances.i, first.i, vertexOffset.i, firstInstance.i)
  Define op.i = avkCbOpTail[c], n.i, room.i, block.i
  If op = 0 : ProcedureReturn 0 : EndIf
  If avkOpKind[op] <> #ANVIL_VK_OP_DRAW Or avkDraw[op]\state <> state Or avkDraw[op]\indexed <> indexed Or avkDraw[op]\buffer : ProcedureReturn 0 : EndIf
  n = avkDraw[op]\draws
  If avkDraw[op]\list : If PeekL(avkHostAddress(avkDraw[op]\list)) > 1 : ProcedureReturn 0 : EndIf : room = PeekL(avkHostAddress(avkDraw[op]\list) + 4) : EndIf
  If n >= room
    room = room * 2 : If room < 16 : room = 16 : EndIf
    block = avkHostAlloc(16 + room * #ANVIL_VK_DRAW_WORDS) : If block = 0 : ProcedureReturn 0 : EndIf
    PokeL(avkHostAddress(block), 1) : PokeL(avkHostAddress(block) + 4, room)
    If avkDraw[op]\list : avkCopyRecordedData(avkDrawListAt(block, 0), avkDrawListAt(avkDraw[op]\list, 0), n * #ANVIL_VK_DRAW_WORDS) : avkHostFree(avkDraw[op]\list)
    Else : avkDrawListPut(avkDrawListAt(block, 0), avkDraw[op]\count, avkDraw[op]\instances, avkDraw[op]\first, avkDraw[op]\vertexOffset, avkDraw[op]\firstInstance) : EndIf
    avkDraw[op]\list = block
  EndIf
  avkDrawListPut(avkDrawListAt(avkDraw[op]\list, n), count, instances, first, vertexOffset, firstInstance) : avkDraw[op]\draws = n + 1
  ProcedureReturn 1
EndProcedure
Procedure avkSnapDrop(n.i)
  If n : avkSnapUses[n] = avkSnapUses[n] - 1 : EndIf
EndProcedure
Procedure avkGraphicsOpFree(op.i)
  Define n.i
  Select avkOpKind[op]
    Case #ANVIL_VK_OP_DRAW : avkSnapDrop(avkDraw[op]\state) : avkDrawListDrop(avkDraw[op]\list) : avkDraw[op]\list = 0
    Case #ANVIL_VK_OP_PASS
      If avkDraw[op]\clears : avkHostFree(avkDraw[op]\clears) : EndIf
      If avkDraw[op]\own
        n = avkPassOf(avkDraw[op]\pass) : If n : avkHostFree(avkPasses[n]\block) : avkPasses[n]\device = 0 : EndIf
        n = avkFrameOf(avkDraw[op]\framebuffer) : If n : avkHostFree(avkFrames[n]\block) : avkFrames[n]\device = 0 : EndIf
      EndIf
  EndSelect
EndProcedure
; Behind a pass's clear values stand the views it has, wherever they came from.
Procedure.i avkOpView(op.i, k.i)
  Define p.i = avkPassOf(avkDraw[op]\pass)
  If p = 0 Or avkDraw[op]\clears = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn PeekI(avkHostAddress(avkDraw[op]\clears) + avkPasses[p]\attachments * 16 + k * 8)
EndProcedure
; Copy an operation of a secondary command buffer into a primary one.
Procedure avkGraphicsOpCopy(into.i, from.i)
  Define block.i, bytes.i
  avkCopyRecordedData(@avkDraw[into], @avkDraw[from], SizeOf(AnvilVkGraphicsOp))
  If avkOpKind[from] = #ANVIL_VK_OP_PASS
    ; What the pass made for itself stays with the secondary one, which outlives the copy.
    avkDraw[into]\own = 0
    If avkDraw[from]\clears
      bytes = avkPasses[avkPassOf(avkDraw[from]\pass)]\attachments * 24 : block = avkHostAlloc(bytes + 8) : avkDraw[into]\clears = block
      If block : avkCopyRecordedData(avkHostAddress(block), avkHostAddress(avkDraw[from]\clears), bytes) : Else : avkDraw[into]\pass = 0 : EndIf
    EndIf
  EndIf
  If avkOpKind[from] = #ANVIL_VK_OP_DRAW
    avkSnapUses[avkDraw[from]\state] = avkSnapUses[avkDraw[from]\state] + 1
    If avkDraw[from]\list : block = avkHostAddress(avkDraw[from]\list) : PokeL(block, PeekL(block) + 1) : EndIf          ; both read the same list
  EndIf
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

; A dependency. Every job is over, and what it wrote is in memory, before the next
; begins, so one between jobs has nothing to do. Inside a subpass it ends the job:
; what was drawn so far is stored, and can be read by what is drawn from here on.
Procedure avkGeneralBarrier(commandBuffer.i, buffers.i, *b.VkBufferMemoryBarrier, images.i, *i.VkImageMemoryBarrier)
  Define c.i = avkRecording(commandBuffer, -1), k.i, op.i
  If c = 0 : ProcedureReturn : EndIf
  For k = 0 To buffers - 1
    If avkBufSlot(*b\buffer) = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "A barrier names a buffer that is not live.") : ProcedureReturn : EndIf
    *b = *b + SizeOf(VkBufferMemoryBarrier)
  Next
  For k = 0 To images - 1
    If avkImgSlot(*i\image) = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "A barrier names an image that is not live.") : ProcedureReturn : EndIf
    *i = *i + SizeOf(VkImageMemoryBarrier)
  Next
  If avkCbRpActive[c] : op = avkGraphicsOp(c, #ANVIL_VK_OP_NEXT) : If op : avkDraw[op]\own = 1 : EndIf
  ElseIf avkOpAppend(c, #ANVIL_VK_OP_MEMORY_BARRIER) = 0 : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The command operation pool is full.") : EndIf
EndProcedure

Procedure avkGeneralBegin(commandBuffer.i, *bi.VkRenderPassBeginInfo)
  Define c.i = avkRecording(commandBuffer, 0), op.i, p.i = avkPassOf(*bi\renderPass), f.i = avkFrameOf(*bi\framebuffer), n.i = avkU32(@*bi\clearValueCount), k.i, m.i, *views.VkRenderPassAttachmentBeginInfo
  If c = 0 : ProcedureReturn : EndIf
  If p = 0 Or f = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBeginRenderPass was given a render pass or framebuffer that is not live.") : ProcedureReturn : EndIf
  If avkFrames[f]\views <> avkPasses[p]\attachments Or avkCmdLevel[c] <> #VK_COMMAND_BUFFER_LEVEL_PRIMARY : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass needs a primary command buffer and a framebuffer made for a compatible render pass.") : ProcedureReturn : EndIf
  If n > avkPasses[p]\attachments : n = avkPasses[p]\attachments : EndIf
  op = avkGraphicsOp(c, #ANVIL_VK_OP_PASS) : If op = 0 : ProcedureReturn : EndIf
  avkDraw[op]\pass = *bi\renderPass : avkDraw[op]\framebuffer = *bi\framebuffer
  avkDraw[op]\x = *bi\renderArea\offset\x : avkDraw[op]\y = *bi\renderArea\offset\y : avkDraw[op]\w = avkU32(@*bi\renderArea\extent\width) : avkDraw[op]\h = avkU32(@*bi\renderArea\extent\height)
  If avkDraw[op]\x < 0 Or avkDraw[op]\y < 0 Or avkDraw[op]\w > avkFrames[f]\width - avkDraw[op]\x Or avkDraw[op]\h > avkFrames[f]\height - avkDraw[op]\y : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The render area reaches outside the framebuffer.") : ProcedureReturn : EndIf
  If avkPasses[p]\attachments
    m = avkPasses[p]\attachments : *views = avkNext(*bi, #VK_STRUCTURE_TYPE_RENDER_PASS_ATTACHMENT_BEGIN_INFO)
    If avkFrames[f]\later : If *views = 0 : m = -1 : ElseIf avkU32(@*views\attachmentCount) <> m : m = -1 : EndIf : EndIf
    If m < 0 : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A framebuffer without images needs its views in VkRenderPassAttachmentBeginInfo.") : ProcedureReturn : EndIf
    k = avkHostAlloc(m * 24) : If k = 0 : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "No memory for the clear values.") : ProcedureReturn : EndIf
    avkDraw[op]\clears = k : k = avkHostAddress(k)
    If *bi\pClearValues : avkCopyRecordedData(k, *bi\pClearValues, n * 16) : Else : n = 0 : EndIf
    While n < m : PokeI(k + n * 16, 0) : PokeI(k + n * 16 + 8, 0) : n = n + 1 : Wend
    If avkFrames[f]\later : avkCopyRecordedData(k + m * 16, *views\pAttachments, m * 8) : Else : avkCopyRecordedData(k + m * 16, avkHostAddress(avkFrames[f]\block), m * 8) : EndIf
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
  If avkCbQueryInPass[c] Or (avkCmdLevel[c] <> #VK_COMMAND_BUFFER_LEVEL_PRIMARY And (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT)) Or avkCbSubNow[c] + 1 <> avkPasses[avkPassOf(avkCbRpHandle[c])]\subs : avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdEndRenderPass needs the last subpass, the command buffer the pass began in and no open query.") : ProcedureReturn : EndIf
  If avkGraphicsOp(c, #ANVIL_VK_OP_PASS_END) : avkCbRpActive[c] = 0 : avkCbRpDone[c] = avkCbRpDone[c] + 1 : EndIf
EndProcedure

Procedure avkGeneralBind(c.i, h.i)
  Define s.i = avkGpOf(h)
  Define *gp_s.AvkGraphicsPipeline = avkGpAt[s]
  If s = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindPipeline was given a graphics pipeline that is not live.") : ProcedureReturn : EndIf
  If *gp_s\device <> avkPoolDev[avkCmdPool[c]] : avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdBindPipeline was given a pipeline of another device.") : ProcedureReturn : EndIf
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
    avkGs[c]\vertexBuffer[first + k] = PeekI(*buffers + k * 8) : avkGs[c]\vertexOffset[first + k] = PeekI(*offsets + k * 8) : avkGs[c]\vertexSize[first + k] = 0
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

; Into *s what the pipeline fixes, but for the states commands set.
Procedure avkFixedState(*s.AnvilVkFixed, *g.AnvilVkFixed, dynamic.i)
  Define k.i
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_TOPOLOGY)) = 0 : *s\topology = *g\topology : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_RESTART)) = 0 : *s\restart = *g\restart : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_DISCARD)) = 0 : *s\discard = *g\discard : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_CULL)) = 0 : *s\cull = *g\cull : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_FRONT)) = 0 : *s\front = *g\front : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_BIAS_ON)) = 0 : *s\biasOn = *g\biasOn : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_DEPTH_TEST)) = 0 : *s\depthTest = *g\depthTest : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_DEPTH_WRITE)) = 0 : *s\depthWrite = *g\depthWrite : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_DEPTH_COMPARE)) = 0 : *s\depthCompare = *g\depthCompare : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_STENCIL_TEST)) = 0 : *s\stencilTest = *g\stencilTest : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_STENCIL_OP)) = 0 : For k = 0 To 7 : *s\ops[k] = *g\ops[k] : Next : EndIf
  If (dynamic & (1 << #ANVIL_VK_DYNAMIC_STRIDE)) = 0 : For k = 0 To 15 : *s\stride[k] = *g\stride[k] : Next : EndIf
EndProcedure
; The state as it is now, as a snapshot. 0 when something the pipeline needs is missing.
Procedure.i avkSnapshot(c.i)
  Define gp.i = avkGpOf(avkGs[c]\bind\pipeline), n.i, k.i, bound.i, sets.i, *s.AnvilVkDrawState, *g.AnvilVkGraphics, i.i
  Define *gp_gp.AvkGraphicsPipeline = avkGpAt[gp]
  If avkGsSaved[c] : ProcedureReturn avkGsSaved[c] : EndIf
  If gp = 0 : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A draw needs a bound, live graphics pipeline.") : ProcedureReturn 0 : EndIf
  i = 1 : While i <= #ANVIL_VK_MAX_DRAW_STATES : avkSnapNext = avkSnapNext % #ANVIL_VK_MAX_DRAW_STATES + 1 : If avkSnapUses[avkSnapNext] = 0 : Break : EndIf : i = i + 1 : Wend
  If i > #ANVIL_VK_MAX_DRAW_STATES : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The recorded draws have more different states than the device keeps.") : ProcedureReturn 0 : EndIf
  *s = @avkSnap[avkSnapNext] : *g = @*gp_gp\g : avkCopyRecordedData(*s, @avkGs[c], SizeOf(AnvilVkDrawState))
  ; What is not dynamic comes from the pipeline.
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_VIEWPORT) = 0 : avkCopyRecordedData(@*s\viewport[0], @*g\viewport[0], 24) : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_SCISSOR) = 0 : avkCopyRecordedData(@*s\scissor[0], @*g\scissor[0], 16) : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_LINE_WIDTH) = 0 : *s\lineWidth = *g\lineWidth : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_DEPTH_BIAS) = 0 : avkCopyRecordedData(@*s\bias[0], @*g\bias[0], 12) : EndIf
  If avkIsDynamic(*g, #VK_DYNAMIC_STATE_BLEND_CONSTANTS) = 0 : avkCopyRecordedData(@*s\constants[0], @*g\constants[0], 16) : EndIf
  avkFixedState(@*s\fixed, @*g\fixed, *g\dynamic)
  ; A test of a part the pass does not have always passes, and changes nothing.
  If (*g\parts & 1) = 0 : *s\fixed\depthTest = 0 : *s\fixed\depthWrite = 0 : *s\fixed\biasOn = 0 : EndIf
  If (*g\parts & 2) = 0 : *s\fixed\stencilTest = 0 : EndIf
  For k = 0 To 1
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK) = 0 : *s\stencil[k * 3] = *g\stencil[k]\compareMask : EndIf
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_STENCIL_WRITE_MASK) = 0 : *s\stencil[k * 3 + 1] = *g\stencil[k]\writeMask : EndIf
    If avkIsDynamic(*g, #VK_DYNAMIC_STATE_STENCIL_REFERENCE) = 0 : *s\stencil[k * 3 + 2] = *g\stencil[k]\reference : EndIf
  Next
  sets = *gp_gp\program[0]\sets | *gp_gp\program[1]\sets | *gp_gp\program[2]\sets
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
  i = (gp + (gp >> 6)) & (#ANVIL_VK_RECENT_ROWS - 1)
  For k = 0 To #ANVIL_VK_RECENT_STATES - 1
    n = avkSnapRecent[i * #ANVIL_VK_RECENT_STATES + k]
    If n And n <> avkSnapNext
      If avkSnapUses[n] > 0 And avkSnap[n]\bind\pipeline = *s\bind\pipeline
        If avkSameState(@avkSnap[n], *s) : avkGsSaved[c] = n : ProcedureReturn n : EndIf
      EndIf
    EndIf
  Next
  avkSnapRecent[i * #ANVIL_VK_RECENT_STATES + avkSnapRecentAt[i]] = avkSnapNext : avkSnapRecentAt[i] = (avkSnapRecentAt[i] + 1) % #ANVIL_VK_RECENT_STATES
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
  If buffer = 0 : If avkDrawJoin(c, n, indexed, count, instances, first, vertexOffset, firstInstance) : ProcedureReturn : EndIf : EndIf
  op = avkGraphicsOp(c, #ANVIL_VK_OP_DRAW) : If op = 0 : ProcedureReturn : EndIf
  avkSnapUses[n] = avkSnapUses[n] + 1 : avkDraw[op]\state = n
  avkDraw[op]\indexed = indexed : avkDraw[op]\count = count : avkDraw[op]\instances = instances : avkDraw[op]\first = first : avkDraw[op]\vertexOffset = vertexOffset : avkDraw[op]\firstInstance = firstInstance
  avkDraw[op]\buffer = buffer : avkDraw[op]\offset = offset : avkDraw[op]\draws = draws : avkDraw[op]\stride = stride
EndProcedure

Procedure avkGeneralClearAttachments(commandBuffer.i, count.i, *what.VkClearAttachment, many.i, *rects)
  Define c.i = avkRecording(commandBuffer, 1), k.i, j.i, op.i, *a.VkClearAttachment, *r.VkClearRect
  If c = 0 : ProcedureReturn : EndIf
  For k = 0 To count - 1
    *a = *what + k * SizeOf(VkClearAttachment)
    For j = 0 To many - 1
      *r = *rects + j * SizeOf(VkClearRect)
      op = avkGraphicsOp(c, #ANVIL_VK_OP_CLEAR_RECT) : If op = 0 : ProcedureReturn : EndIf
      avkDraw[op]\count = *a\aspectMask : avkDraw[op]\first = avkU32(@*a\colorAttachment) : avkDraw[op]\indexed = avkU32(@*r\baseArrayLayer) : avkDraw[op]\instances = avkU32(@*r\layerCount)
      avkDraw[op]\x = *r\rect\offset\x : avkDraw[op]\y = *r\rect\offset\y : avkDraw[op]\w = avkU32(@*r\rect\extent\width) : avkDraw[op]\h = avkU32(@*r\rect\extent\height)
      avkCopyRecordedData(@avkDraw[op]\value[0], @*a\clearValue, 16)
    Next
  Next
EndProcedure

; ----------------------------------------------------------------------
;  VULKAN 1.2 AND 1.3: other ways to say what a pass is
; ----------------------------------------------------------------------
; vkCreateRenderPass2 is the older call with more to say: the older structures are
; made of it, and what they have no room for is filled in behind.
Procedure.i avkPlainReferences(at.i, *from, count.i)
  Define k.i, *r.VkAttachmentReference2
  For k = 0 To count - 1
    If *from : *r = *from + k * SizeOf(VkAttachmentReference2) : PokeL(at + k * 8, *r\attachment) : PokeL(at + k * 8 + 4, *r\layout) : Else : PokeL(at + k * 8, #VK_ATTACHMENT_UNUSED) : PokeL(at + k * 8 + 4, 0) : EndIf
  Next
  ProcedureReturn at + count * 8
EndProcedure
Procedure.i avkGeneralPassCreate2(device.i, *ci.VkRenderPassCreateInfo2, *out)
  Define n.i = avkU32(@*ci\attachmentCount), m.i = avkU32(@*ci\subpassCount), k.i, j.i, block.i, bytes.i, at.i, base.i, rc.i, s.i, one.VkRenderPassCreateInfo, *a2.VkAttachmentDescription2, *a.VkAttachmentDescription, *s2.VkSubpassDescription2, *old.VkSubpassDescription, *sub.AvkPassSub, *dr.VkSubpassDescriptionDepthStencilResolve, *r.VkAttachmentReference2, modes.i, front.i = (n * SizeOf(VkAttachmentDescription) + 7) & ~7       ; pointers stand behind them
  For k = 0 To m - 1 : *s2 = *ci\pSubpasses + k * SizeOf(VkSubpassDescription2) : bytes = bytes + (avkU32(@*s2\inputAttachmentCount) + 2 * avkU32(@*s2\colorAttachmentCount) + 1) * 8 : Next
  block = avkHostAlloc(front + m * SizeOf(VkSubpassDescription) + bytes + 8) : If block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  base = avkHostAddress(block) : at = base + front + m * SizeOf(VkSubpassDescription)
  For k = 0 To n - 1
    *a2 = *ci\pAttachments + k * SizeOf(VkAttachmentDescription2) : *a = base + k * SizeOf(VkAttachmentDescription) : avkCopyRecordedData(*a, @*a2\flags, SizeOf(VkAttachmentDescription))
  Next
  For k = 0 To m - 1
    *s2 = *ci\pSubpasses + k * SizeOf(VkSubpassDescription2) : *old = base + front + k * SizeOf(VkSubpassDescription)
    *old\flags = 0 : *old\pipelineBindPoint = *s2\pipelineBindPoint : *old\inputAttachmentCount = *s2\inputAttachmentCount : *old\colorAttachmentCount = *s2\colorAttachmentCount
    *old\pInputAttachments = at : at = avkPlainReferences(at, *s2\pInputAttachments, avkU32(@*s2\inputAttachmentCount)) : *old\pColorAttachments = at : at = avkPlainReferences(at, *s2\pColorAttachments, avkU32(@*s2\colorAttachmentCount))
    *old\pResolveAttachments = 0 : If *s2\pResolveAttachments : *old\pResolveAttachments = at : at = avkPlainReferences(at, *s2\pResolveAttachments, avkU32(@*s2\colorAttachmentCount)) : EndIf
    *old\pDepthStencilAttachment = 0 : If *s2\pDepthStencilAttachment : *old\pDepthStencilAttachment = at : at = avkPlainReferences(at, *s2\pDepthStencilAttachment, 1) : EndIf
    *old\preserveAttachmentCount = *s2\preserveAttachmentCount : *old\pPreserveAttachments = *s2\pPreserveAttachments
  Next
  one\sType = #VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : one\attachmentCount = n : one\pAttachments = base : one\subpassCount = m : one\pSubpasses = base + front
  rc = avkGeneralPassCreate(device, @one, *out) : avkHostFree(block) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  s = avkPassOf(PeekI(*out))
  For k = 0 To m - 1
    *s2 = *ci\pSubpasses + k * SizeOf(VkSubpassDescription2) : *sub = avkPassSubAt(s, k) : *sub\views = *s2\viewMask
    *dr = avkNext(*s2, #VK_STRUCTURE_TYPE_SUBPASS_DESCRIPTION_DEPTH_STENCIL_RESOLVE)
    If *dr And *dr\pDepthStencilResolveAttachment And *sub\depth >= 0
      *r = *dr\pDepthStencilResolveAttachment : modes = Bool(*dr\depthResolveMode) | (Bool(*dr\stencilResolveMode) << 1)
      *sub\depthResolve = avkPassUse(s, *r + 16, k) : If *sub\depthResolve = -2 : *sub\depthResolve = -1 : EndIf
      *sub\resolved = modes : If *sub\depthResolve >= 0 : *a = 0 : modes = modes & (avkImageAspect(PeekL(avkPassAttachmentAt(s, *sub\depthResolve))) >> 1) : *sub\resolved = modes : EndIf
    EndIf
    If *sub\views And n > 64 : avkGeneralPassDestroy(device, PeekI(*out)) : PokeI(*out, 0) : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; vkCmdBeginRendering: a pass of one subpass and its framebuffer, made on the spot
; and gone with the recorded command.
Procedure.i avkRenderingAttachment(s.i, *at.VkRenderingAttachmentInfo, n.i, flags.i, values.i, views.i)
  Define *a.AvkPassAttachment = avkPassAttachmentAt(s, n), iv.i = avkIvSlot(*at\imageView)
  If iv = 0 : ProcedureReturn 0 : EndIf
  *a\format = avkIvFormat[iv] : *a\samples = avkImgSamples[avkIvImgSlot[iv]] : *a\load = *at\loadOp : *a\store = *at\storeOp
  If flags & #VK_RENDERING_RESUMING_BIT : *a\load = #VK_ATTACHMENT_LOAD_OP_LOAD : EndIf
  If flags & #VK_RENDERING_SUSPENDING_BIT : *a\store = #VK_ATTACHMENT_STORE_OP_STORE : EndIf
  avkCopyRecordedData(values + n * 16, @*at\clearValue, 16) : PokeI(views + n * 8, *at\imageView)
  ProcedureReturn 1
EndProcedure
Procedure avkGeneralBeginRendering(commandBuffer.i, *ri.VkRenderingInfo)
  Define c.i = avkRecording(commandBuffer, 0), d.i, colors.i = avkU32(@*ri\colorAttachmentCount), n.i, k.i, s.i, f.i, op.i, block.i, values.i, views.i, bad.i, flags.i = avkU32(@*ri\flags), iv.i, w.i, h.i
  Define *at.VkRenderingAttachmentInfo, *depth.VkRenderingAttachmentInfo = *ri\pDepthAttachment, *stencil.VkRenderingAttachmentInfo = *ri\pStencilAttachment, *zs.VkRenderingAttachmentInfo, *a.AvkPassAttachment, *b.AvkPassAttachment, *sub.AvkPassSub
  If c = 0 : ProcedureReturn : EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If *depth : If *depth\imageView = 0 : *depth = 0 : EndIf : EndIf
  If *stencil : If *stencil\imageView = 0 : *stencil = 0 : EndIf : EndIf
  If colors > #ANVIL_VK_MAX_COLOR_TARGETS : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBeginRendering has more colors than the device.") : ProcedureReturn : EndIf
  s = avkPassMake(d, 10, 1) : If s < 1 : avkCbFail(c, s, "No memory for one more render pass.") : ProcedureReturn : EndIf
  f = avkPlace(1, @avkFrames[0]\device, SizeOf(AvkFrameObject), #ANVIL_VK_FRAME_SLOTS)
  block = avkHostAlloc(240) : If f > #ANVIL_VK_FRAME_SLOTS Or block = 0 : avkHostFree(avkPasses[s]\block) : avkHostFree(block) : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "No memory for one more render pass.") : ProcedureReturn : EndIf
  avkFrames[f]\block = avkHostAlloc(8) : avkFrames[f]\later = 1
  values = avkHostAddress(block) : views = values + 160 : For k = 0 To 232 Step 8 : PokeI(values + k, 0) : Next
  For k = 0 To 9 : *a = avkPassAttachmentAt(s, k) : *a\first = -1 : *a\last = -1 : *a\samples = 1 : *a\load = #VK_ATTACHMENT_LOAD_OP_DONT_CARE : *a\stencilLoad = #VK_ATTACHMENT_LOAD_OP_DONT_CARE : *a\store = #VK_ATTACHMENT_STORE_OP_DONT_CARE : *a\stencilStore = #VK_ATTACHMENT_STORE_OP_DONT_CARE : Next
  *sub = avkPassSubAt(s, 0) : *sub\colors = colors : *sub\depth = -1 : *sub\depthResolve = -1 : *sub\views = *ri\viewMask
  For k = 0 To 3
    *sub\color[k] = -1 : *sub\resolve[k] = -1 : If k >= colors : Continue : EndIf
    *at = *ri\pColorAttachments + k * SizeOf(VkRenderingAttachmentInfo) : If *at\imageView = 0 : Continue : EndIf
    If avkRenderingAttachment(s, *at, n, flags, values, views) = 0 : bad = 1 : Break : EndIf
    *sub\color[k] = n : n = n + 1
    If *at\resolveMode And (flags & #VK_RENDERING_SUSPENDING_BIT) = 0
      If avkRenderingAttachment(s, *at, n, 0, values, views) = 0 : bad = 1 : Break : EndIf
      PokeI(views + n * 8, *at\resolveImageView) : *a = avkPassAttachmentAt(s, n) : *a\samples = 1 : *a\load = #VK_ATTACHMENT_LOAD_OP_DONT_CARE : *a\store = #VK_ATTACHMENT_STORE_OP_STORE : *sub\resolve[k] = n : n = n + 1
    EndIf
  Next
  *zs = *depth : If *zs = 0 : *zs = *stencil : EndIf
  If *zs And bad = 0
    ; One image for both parts. A part nobody named is left alone.
    If avkRenderingAttachment(s, *zs, n, flags, values, views) = 0 : bad = 1 : EndIf
    *a = avkPassAttachmentAt(s, n) : *sub\depth = n
    If *stencil
      *a\stencilLoad = *stencil\loadOp : *a\stencilStore = *stencil\storeOp : PokeL(values + n * 16 + 4, PeekL(@*stencil\clearValue + 4))
      If flags & #VK_RENDERING_RESUMING_BIT : *a\stencilLoad = #VK_ATTACHMENT_LOAD_OP_LOAD : EndIf
      If flags & #VK_RENDERING_SUSPENDING_BIT : *a\stencilStore = #VK_ATTACHMENT_STORE_OP_STORE : EndIf
    ElseIf avkImageAspect(avkU32(@*a\format)) & #VK_IMAGE_ASPECT_STENCIL_BIT : *a\stencilLoad = #VK_ATTACHMENT_LOAD_OP_LOAD : *a\stencilStore = #VK_ATTACHMENT_STORE_OP_STORE : EndIf
    If *depth = 0 : *a\load = #VK_ATTACHMENT_LOAD_OP_LOAD : *a\store = #VK_ATTACHMENT_STORE_OP_STORE : EndIf
    n = n + 1
    If (flags & #VK_RENDERING_SUSPENDING_BIT) = 0
      If *depth : If *depth\resolveMode : *sub\resolved = 1 : PokeI(views + n * 8, *depth\resolveImageView) : EndIf : EndIf
      If *stencil : If *stencil\resolveMode : *sub\resolved = *sub\resolved | 2 : PokeI(views + n * 8, *stencil\resolveImageView) : EndIf : EndIf
      If *sub\resolved
        *b = avkPassAttachmentAt(s, n) : *b\format = *a\format : *b\store = #VK_ATTACHMENT_STORE_OP_STORE : *sub\depthResolve = n : *sub\resolved = *sub\resolved & (avkImageAspect(avkU32(@*a\format)) >> 1) : n = n + 1
      EndIf
    EndIf
  EndIf
  For k = 0 To n - 1
    *a = avkPassAttachmentAt(s, k) : *a\first = 0 : *a\last = 0 : *sub\uses = *sub\uses | (1 << k) : iv = avkIvSlot(PeekI(views + k * 8))
    If iv = 0 : bad = 1 : Break : EndIf
    ; The framebuffer is as large as the smallest view.
    h = avkViewExtent(iv, 1) : If k = 0 Or avkViewExtent(iv, 0) < w : w = avkViewExtent(iv, 0) : EndIf
    If k = 0 Or h < avkFrames[f]\height : avkFrames[f]\height = h : EndIf
  Next
  If n = 0 : w = *ri\renderArea\offset\x + avkU32(@*ri\renderArea\extent\width) : avkFrames[f]\height = *ri\renderArea\offset\y + avkU32(@*ri\renderArea\extent\height) : EndIf
  If bad = 0 : op = avkGraphicsOp(c, #ANVIL_VK_OP_PASS) : EndIf
  If op = 0
    avkHostFree(avkPasses[s]\block) : avkHostFree(avkFrames[f]\block) : avkHostFree(block) : If bad : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBeginRendering names a view that is not live.") : EndIf
    ProcedureReturn
  EndIf
  ; What the views are kept behind is the pass's own number of attachments.
  If n < 10 : avkCopyRecordedData(values + n * 16, views, n * 8) : avkCompactPass(s, n) : EndIf
  avkFrames[f]\views = n : avkFrames[f]\width = w : avkFrames[f]\layers = 1 : If *ri\viewMask = 0 : avkFrames[f]\layers = avkU32(@*ri\layerCount) : EndIf
  avkFrames[f]\generation = avkNextGen(avkFrames[f]\generation) : avkFrames[f]\device = d : avkFrames[f]\inFlight = 0
  avkDraw[op]\pass = avkPassToken(s, d) : avkDraw[op]\framebuffer = avkToken(#ANVIL_VK_TYPE_FRAMEBUFFER, #ANVIL_VK_MAX_FRAMEBUFFERS + f, avkFrames[f]\generation) : avkDraw[op]\own = 1 : avkDraw[op]\clears = block
  avkDraw[op]\x = *ri\renderArea\offset\x : avkDraw[op]\y = *ri\renderArea\offset\y : avkDraw[op]\w = avkU32(@*ri\renderArea\extent\width) : avkDraw[op]\h = avkU32(@*ri\renderArea\extent\height)
  avkCbRpActive[c] = 1 : avkCbRpHandle[c] = avkDraw[op]\pass : avkCbSubNow[c] = 0 : avkCbSecondaryContents[c] = Bool(flags & #VK_RENDERING_CONTENTS_SECONDARY_COMMAND_BUFFERS_BIT)
EndProcedure

; One word of dynamic state of Vulkan 1.3.
Procedure avkGeneralFixed(commandBuffer.i, *into, value.i)
  Define c.i = avkRecording(commandBuffer, -1)
  If c : PokeL(@avkGs[c]\fixed + *into, value) : avkGsSaved[c] = 0 : EndIf
EndProcedure
Procedure avkGeneralStencilOp(commandBuffer.i, faces.i, fail.i, pass.i, depthFail.i, compare.i)
  Define c.i = avkRecording(commandBuffer, -1), k.i
  If c = 0 : ProcedureReturn : EndIf
  For k = 0 To 1 : If faces & (1 << k) : avkGs[c]\fixed\ops[k * 4] = fail : avkGs[c]\fixed\ops[k * 4 + 1] = pass : avkGs[c]\fixed\ops[k * 4 + 2] = depthFail : avkGs[c]\fixed\ops[k * 4 + 3] = compare : EndIf : Next
  avkGsSaved[c] = 0
EndProcedure
Procedure avkGeneralVertexBuffers2(commandBuffer.i, first.i, count.i, *buffers, *offsets, *sizes, *strides)
  Define c.i = avkRecording(commandBuffer, -1), k.i
  If c = 0 : ProcedureReturn : EndIf
  avkGeneralVertexBuffers(commandBuffer, first, count, *buffers, *offsets)
  For k = 0 To count - 1
    If first + k >= #ANVIL_VK_MAX_VERTEX_BINDINGS : Break : EndIf
    If *sizes : If PeekI(*sizes + k * 8) <> #VK_WHOLE_SIZE : avkGs[c]\vertexSize[first + k] = PeekI(*sizes + k * 8) : EndIf : EndIf
    If *strides : avkGs[c]\fixed\stride[first + k] = PeekI(*strides + k * 8) : EndIf
  Next
  avkGsSaved[c] = 0
EndProcedure

; ----------------------------------------------------------------------
;  WHAT SUCH A DEVICE CAN DO
; ----------------------------------------------------------------------
; The features of VkPhysicalDeviceFeatures beyond the older path's, by their place.
Procedure.i avkGeneralFeature(at.i)
  If #ANVIL_VK_GENERAL = 0 : ProcedureReturn 0 : EndIf
  Select at
    Case OffsetOf(VkPhysicalDeviceFeatures\imageCubeArray), OffsetOf(VkPhysicalDeviceFeatures\independentBlend), OffsetOf(VkPhysicalDeviceFeatures\multiDrawIndirect) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\drawIndirectFirstInstance), OffsetOf(VkPhysicalDeviceFeatures\depthBiasClamp), OffsetOf(VkPhysicalDeviceFeatures\wideLines) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\largePoints), OffsetOf(VkPhysicalDeviceFeatures\samplerAnisotropy), OffsetOf(VkPhysicalDeviceFeatures\occlusionQueryPrecise) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\inheritedQueries), OffsetOf(VkPhysicalDeviceFeatures\shaderStorageImageExtendedFormats), OffsetOf(VkPhysicalDeviceFeatures\shaderImageGatherExtended) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\fragmentStoresAndAtomics), OffsetOf(VkPhysicalDeviceFeatures\vertexPipelineStoresAndAtomics) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\sampleRateShading), OffsetOf(VkPhysicalDeviceFeatures\shaderClipDistance), OffsetOf(VkPhysicalDeviceFeatures\alphaToOne), OffsetOf(VkPhysicalDeviceFeatures\fillModeNonSolid) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\shaderUniformBufferArrayDynamicIndexing), OffsetOf(VkPhysicalDeviceFeatures\shaderStorageBufferArrayDynamicIndexing) : ProcedureReturn 1
    Case OffsetOf(VkPhysicalDeviceFeatures\shaderSampledImageArrayDynamicIndexing), OffsetOf(VkPhysicalDeviceFeatures\shaderStorageImageArrayDynamicIndexing) : ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure

#ANVIL_VK_STAGE_DESCRIPTORS = 128 : #ANVIL_VK_SET_DESCRIPTORS = 512
Procedure avkSetFloat(*at, whole.i)
  Define v.f = whole : PokeL(*at, PeekL(@v))
EndProcedure
; Everything but what the older path answers already.
Procedure avkGeneralLimits(*l.VkPhysicalDeviceLimits)
  PokeL(@*l\maxInterpolationOffset, $3EE00000) : PokeL(@*l\minInterpolationOffset, $BF000000) : *l\subPixelInterpolationOffsetBits = 4
  *l\maxClipDistances = 8 : *l\maxCombinedClipAndCullDistances = 8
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
