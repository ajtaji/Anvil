; SPDX-License-Identifier: MIT
; ======================================================================
;  GLASS THAT BLURS WHAT IS BEHIND IT, AND ROUND PICTURES
; ======================================================================
;  Under NeonF_GlassCard and NeonF_Avatar of the Neon Arcade Display Engine's
;  Flutter-style kit. Included after neon_vk_shapes.pbi, whose records, buffer
;  and vertex shader it uses; Shaders/neon_glass.frag has its programs.
;
;  THE BLUR IS PART OF THE FRAME. A picture that is drawn into a target and then
;  used (neon_vk_service_targets.pbi, the kit's mirror) is a frame of its own:
;  the graphics unit has to be done with the frame before, the picture is
;  waited for, copied, waited for again, and only then the window's frame is
;  recorded. On the Raspberry Pi 4 that puts one behind the other what
;  otherwise runs side by side, and the page with the glass on it has no room
;  for that in a refresh. So the glass records its passes into the frame's own
;  command buffer, in front of the frame's pass (NeonVkChromeOpen): one
;  submission, no wait of the processor's between recording two frames.
;
;    1  THE CAPTURE. What lies behind is drawn again, cut to the glass, by the
;       same calls that draw a frame, into a picture of half the size or less.
;       The shapes find their edges by arithmetic and are smooth at any size.
;    2  HALVING, when the blur is so wide that a smaller picture holds it.
;    3  ACROSS, 4 DOWN: a bell curve of 17 texels in 9 reads each.
;    5  In the frame, the glass: the picture, enlarged by the texture unit, the
;       tint over it, the round edge from the shape's distance. Its inside needs
;       neither the edge nor blending, so it is cut like a big shape
;       (neon_vk_shapes.pbi) and goes through the shortest program.
;
;  The picture is read only inside the glass, as the engine's OpenGL does: near
;  its edge the glass shows the pixels at the edge again, not what is outside.
;
;  WHOSE SIZE. Pictures only grow, in steps of 64 texels, and a pass covers the
;  part of one it needs. One that is too small is put away and freed when no
;  frame can use it any more: two frames can be on their way.
; ----------------------------------------------------------------------
#NEON_VK_GLASS = 1                     ; the resident service offers it
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_glass_spirv.pbi"
#NVG_BLUR = 0 : #NVG_HALVE = 1 : #NVG_GLASS = 2 : #NVG_INSIDE = 3 : #NVG_ROUND = 4
#NVG_CLIPPED = 3                       ; from 2 to 4 on: the same with a round clip
#NVG_SCRATCH = 3                       ; the capture, and two for what is made of it on the way
#NVG_IMAGES = #NVG_SCRATCH + #NEON_SERVICE_MAX_GLASS + #NEON_SERVICE_MAX_PICTURES
#NVG_PICTURE = #NVG_SCRATCH + #NEON_SERVICE_MAX_GLASS          ; the first of the program's pictures
#NVG_OLD = 48
#NVG_STEP = 64

Structure nvgPicture Align #PB_Structure_AlignC
  image.i : memory.i : view.i : framebuffer.i : descriptors.i
  w.i : h.i                            ; its texels
  rw.i : rh.i                          ; the part of it that has been drawn, 0: nothing
  frame.i                              ; put away: the last frame that may use it
EndStructure
Global Dim nvgImage.nvgPicture[#NVG_IMAGES], Dim nvgOld.nvgPicture[#NVG_OLD]
Global nvgDevice.i, nvgPass.i, nvgSampler.i, nvgSetLayout.i, nvgPool.i, nvgLayout.i
Global Dim nvgPipelines.i[#NVG_PROGRAMS]
; What a capture lends the chrome its picture's geometry over.
Global nvgKeptFramebuffer.i, nvgKeptLogicalW.i, nvgKeptLogicalH.i, nvgKeptPhysicalW.i, nvgKeptPhysicalH.i, nvgKeptPitch.i, nvgKeptRotation.i
Global nvgKeptCanvasW.i, nvgKeptCanvasH.i, nvgKeptTargetW.i, nvgKeptTargetH.i, nvgKeptCameraX.f, nvgKeptCameraY.f, nvgKeptZoom.f
Global nvgCapturedFrame.i, nvgCapturedW.i, nvgCapturedH.i, nvgCaptureScale.i      ; what lies in the first picture
Global nvgCurveOf.f, Dim nvgFar.f[4], Dim nvgWeight.f[5]       ; the curve that was worked out last
; Panels drawn, captures, passes behind them: of the frame in hand, of the last whole one, since the screen was opened.
Global Dim nvgNow.i[3], Dim nvgLast.i[3], Dim nvgAll.i[3], nvgPictures.i

Procedure nvgDrop(*p.nvgPicture)
  Define handle.i, k.i
  If *p\descriptors : handle = *p\descriptors : vkFreeDescriptorSets(nvgDevice, nvgPool, 1, @handle) : EndIf
  If *p\framebuffer : vkDestroyFramebuffer(nvgDevice, *p\framebuffer, 0) : EndIf
  If *p\view : vkDestroyImageView(nvgDevice, *p\view, 0) : EndIf
  If *p\image : vkDestroyImage(nvgDevice, *p\image, 0) : EndIf
  If *p\memory : vkFreeMemory(nvgDevice, *p\memory, 0) : EndIf
  For k = 0 To SizeOf(nvgPicture) - 8 Step 8 : PokeI(*p + k, 0) : Next
EndProcedure

; A picture frames may still use goes to where it waits for its end. 0 when there is no room for it.
Procedure.i nvgPutAway(*p.nvgPicture)
  Define k.i, j.i
  If *p\image = 0 : ProcedureReturn 1 : EndIf
  While k < #NVG_OLD And nvgOld[k]\image <> 0 : k = k + 1 : Wend
  If k = #NVG_OLD : ProcedureReturn 0 : EndIf
  For j = 0 To SizeOf(nvgPicture) - 8 Step 8 : PokeI(@nvgOld[k] + j, PeekI(*p + j)) : PokeI(*p + j, 0) : Next
  nvgOld[k]\frame = nvcFrameNumber
  ProcedureReturn 1
EndProcedure
; With a frame's recording just opened: the graphics unit has the one before at most.
Procedure nvgSweep()
  Define k.i
  For k = 0 To #NVG_OLD - 1
    If nvgOld[k]\image <> 0 And nvgOld[k]\frame <= nvcFrameNumber - 2 : nvgDrop(@nvgOld[k]) : EndIf
  Next
EndProcedure

Procedure NeonVkGlassRelease()
  Define k.i
  If nvgDevice <> 0 And nvgDevice = nvcDevice
    For k = 0 To #NVG_IMAGES - 1 : nvgDrop(@nvgImage[k]) : Next
    For k = 0 To #NVG_OLD - 1 : nvgDrop(@nvgOld[k]) : Next
    For k = 0 To #NVG_PROGRAMS - 1 : If nvgPipelines[k] : vkDestroyPipeline(nvgDevice, nvgPipelines[k], 0) : EndIf : Next
    If nvgLayout : vkDestroyPipelineLayout(nvgDevice, nvgLayout, 0) : EndIf
    If nvgPool : vkDestroyDescriptorPool(nvgDevice, nvgPool, 0) : EndIf
    If nvgSetLayout : vkDestroyDescriptorSetLayout(nvgDevice, nvgSetLayout, 0) : EndIf
    If nvgSampler : vkDestroySampler(nvgDevice, nvgSampler, 0) : EndIf
    If nvgPass : vkDestroyRenderPass(nvgDevice, nvgPass, 0) : EndIf
  EndIf
  For k = 0 To #NVG_PROGRAMS - 1 : nvgPipelines[k] = 0 : Next
  nvgLayout = 0 : nvgPool = 0 : nvgSetLayout = 0 : nvgSampler = 0 : nvgPass = 0 : nvgDevice = 0
  nvgCapturedFrame = 0 : nvgPictures = 0
EndProcedure

; The chrome's geometry, and the port's, back to the target's.
Procedure NeonVkGlassGiveBack()
  If nvcLent = 0 : ProcedureReturn : EndIf
  nvcLent = 0 : nvsWideX = 1.0 : nvsWideY = 1.0
  nvcFramebuffer = nvgKeptFramebuffer : nvcLogicalW = nvgKeptLogicalW : nvcLogicalH = nvgKeptLogicalH
  nvcPhysicalW = nvgKeptPhysicalW : nvcPhysicalH = nvgKeptPhysicalH : nvcPitch = nvgKeptPitch : nvcRotation = nvgKeptRotation
  nvcWidth = nvcLogicalW : nvcHeight = nvcLogicalH
  NeonVkPortCanvas(nvgKeptCanvasW, nvgKeptCanvasH, nvgKeptTargetW, nvgKeptTargetH)
  NeonVkPortCamera(nvgKeptCameraX, nvgKeptCameraY, nvgKeptZoom)
EndProcedure

; Made at the first glass or picture, for the device of that moment.
Procedure.i nvgReady()
  Define rc.i, at.VkAttachmentDescription, ref.VkAttachmentReference, sub.VkSubpassDescription, pass.VkRenderPassCreateInfo
  Define sci.VkSamplerCreateInfo, bind.VkDescriptorSetLayoutBinding, dslci.VkDescriptorSetLayoutCreateInfo
  Define size.VkDescriptorPoolSize, dpci.VkDescriptorPoolCreateInfo, pcr.VkPushConstantRange, plci.VkPipelineLayoutCreateInfo, layout.i
  If nvgDevice <> 0 And nvgDevice = nvcDevice : ProcedureReturn 0 : EndIf
  NeonVkGlassRelease() : nvgDevice = nvcDevice
  nvcGlassGone = @NeonVkGlassRelease : nvcGlassLeft = @NeonVkGlassGiveBack
  ; Every pass covers what it is for, so there is nothing to clear or to keep. It fits the chrome's pipelines: one color
  ; target of the same format.
  at\format = #VK_FORMAT_B8G8R8A8_UNORM : at\samples = #VK_SAMPLE_COUNT_1_BIT
  at\loadOp = #VK_ATTACHMENT_LOAD_OP_DONT_CARE : at\storeOp = #VK_ATTACHMENT_STORE_OP_STORE
  at\stencilLoadOp = #VK_ATTACHMENT_LOAD_OP_DONT_CARE : at\stencilStoreOp = #VK_ATTACHMENT_STORE_OP_DONT_CARE
  at\initialLayout = #VK_IMAGE_LAYOUT_UNDEFINED : at\finalLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
  ref\layout = #VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
  sub\pipelineBindPoint = #VK_PIPELINE_BIND_POINT_GRAPHICS : sub\colorAttachmentCount = 1 : sub\pColorAttachments = @ref
  pass\sType = #VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : pass\attachmentCount = 1 : pass\pAttachments = @at : pass\subpassCount = 1 : pass\pSubpasses = @sub
  rc = vkCreateRenderPass(nvgDevice, @pass, 0, @nvgPass)
  If rc = 0
    sci\sType = #VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO : sci\magFilter = #VK_FILTER_LINEAR : sci\minFilter = #VK_FILTER_LINEAR : sci\mipmapMode = #VK_SAMPLER_MIPMAP_MODE_LINEAR
    sci\addressModeU = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : sci\addressModeV = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : sci\addressModeW = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
    PokeL(@sci\maxLod, $41200000)                                ; 10.0: all levels a picture can have
    rc = vkCreateSampler(nvgDevice, @sci, 0, @nvgSampler)
  EndIf
  If rc = 0
    bind\descriptorType = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : bind\descriptorCount = 1 : bind\stageFlags = #VK_SHADER_STAGE_FRAGMENT_BIT
    dslci\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO : dslci\bindingCount = 1 : dslci\pBindings = @bind
    rc = vkCreateDescriptorSetLayout(nvgDevice, @dslci, 0, @nvgSetLayout)
  EndIf
  If rc = 0
    size\type = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : size\descriptorCount = #NVG_IMAGES + #NVG_OLD
    dpci\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : dpci\flags = #VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT
    dpci\maxSets = #NVG_IMAGES + #NVG_OLD : dpci\poolSizeCount = 1 : dpci\pPoolSizes = @size
    rc = vkCreateDescriptorPool(nvgDevice, @dpci, 0, @nvgPool)
  EndIf
  If rc = 0
    layout = nvgSetLayout : pcr\stageFlags = #VK_SHADER_STAGE_VERTEX_BIT : pcr\size = 32
    plci\sType = #VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : plci\setLayoutCount = 1 : plci\pSetLayouts = @layout
    plci\pushConstantRangeCount = 1 : plci\pPushConstantRanges = @pcr
    rc = vkCreatePipelineLayout(nvgDevice, @plci, 0, @nvgLayout)
  EndIf
  If rc <> 0 : NeonVkGlassRelease() : EndIf
  ProcedureReturn rc
EndProcedure

; A picture of w by h texels with its levels: one that passes draw into, or one that is filled by a copy.
Procedure.i nvgMake(*p.nvgPicture, w.i, h.i, levels.i, drawn.i)
  Define rc.i, ici.VkImageCreateInfo, req.VkMemoryRequirements, mai.VkMemoryAllocateInfo, vi.VkImageViewCreateInfo, fi.VkFramebufferCreateInfo
  Define ai.VkDescriptorSetAllocateInfo, dii.VkDescriptorImageInfo, write.VkWriteDescriptorSet, layout.i = nvgSetLayout, faults.i
  ici\sType = #VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ici\imageType = #VK_IMAGE_TYPE_2D : ici\format = #VK_FORMAT_B8G8R8A8_UNORM
  ici\extent\width = w : ici\extent\height = h : ici\extent\depth = 1 : ici\mipLevels = levels : ici\arrayLayers = 1 : ici\samples = #VK_SAMPLE_COUNT_1_BIT
  ici\tiling = #VK_IMAGE_TILING_OPTIMAL : ici\sharingMode = #VK_SHARING_MODE_EXCLUSIVE : ici\initialLayout = #VK_IMAGE_LAYOUT_UNDEFINED
  ici\usage = #VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT : If drawn : ici\usage = #VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : EndIf
  rc = vkCreateImage(nvgDevice, @ici, 0, @*p\image)
  If rc = 0
    vkGetImageMemoryRequirements(nvgDevice, *p\image, @req)
    mai\sType = #VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : mai\allocationSize = req\size : mai\memoryTypeIndex = nvcHostMemoryType(req\memoryTypeBits)
    If mai\memoryTypeIndex < 0 : rc = #NEON_VK_CHROME_ERR_VULKAN : Else : rc = vkAllocateMemory(nvgDevice, @mai, 0, @*p\memory) : EndIf
  EndIf
  If rc = 0 : rc = vkBindImageMemory(nvgDevice, *p\image, *p\memory, 0) : EndIf
  If rc = 0
    vi\sType = #VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : vi\image = *p\image : vi\viewType = #VK_IMAGE_VIEW_TYPE_2D : vi\format = #VK_FORMAT_B8G8R8A8_UNORM
    vi\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT : vi\subresourceRange\levelCount = levels : vi\subresourceRange\layerCount = 1
    rc = vkCreateImageView(nvgDevice, @vi, 0, @*p\view)
  EndIf
  If rc = 0 And drawn
    fi\sType = #VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO : fi\renderPass = nvgPass : fi\attachmentCount = 1 : fi\pAttachments = @*p\view
    fi\width = w : fi\height = h : fi\layers = 1
    rc = vkCreateFramebuffer(nvgDevice, @fi, 0, @*p\framebuffer)
  EndIf
  If rc = 0
    ai\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO : ai\descriptorPool = nvgPool : ai\descriptorSetCount = 1 : ai\pSetLayouts = @layout
    rc = vkAllocateDescriptorSets(nvgDevice, @ai, @*p\descriptors)
  EndIf
  If rc = 0
    dii\sampler = nvgSampler : dii\imageView = *p\view : dii\imageLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    write\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET : write\dstSet = *p\descriptors : write\descriptorCount = 1
    write\descriptorType = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : write\pImageInfo = @dii
    faults = AnvilVkFaultCount() : vkUpdateDescriptorSets(nvgDevice, 1, @write, 0, 0)
    If AnvilVkFaultCount() <> faults : rc = #NEON_VK_CHROME_ERR_VULKAN : EndIf
  EndIf
  If rc <> 0 : nvgDrop(*p) : ProcedureReturn rc : EndIf
  *p\w = w : *p\h = h : *p\rw = 0 : *p\rh = 0
  ProcedureReturn 0
EndProcedure

; *p with room for w by h texels to draw into.
Procedure.i nvgRoom(*p.nvgPicture, w.i, h.i)
  Define nw.i = (w + #NVG_STEP - 1) / #NVG_STEP * #NVG_STEP, nh.i = (h + #NVG_STEP - 1) / #NVG_STEP * #NVG_STEP
  If *p\image <> 0 And *p\w >= w And *p\h >= h : ProcedureReturn 0 : EndIf
  If nw < *p\w : nw = *p\w : EndIf
  If nh < *p\h : nh = *p\h : EndIf
  If nvgPutAway(*p) = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  ProcedureReturn nvgMake(*p, nw, nh, 1, 1)
EndProcedure

Procedure.i nvgPipeline(what.i)
  If nvgPipelines[what] <> 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn nvsPipelineOf(?nvgFragments + PeekL(?nvgTable + what * 8), PeekL(?nvgTable + what * 8 + 4), nvgLayout, Bool(what >= #NVG_GLASS And what <> #NVG_INSIDE), @nvgPipelines[what])
EndProcedure

; A place for one more record in the frame's buffer, its number in *n. 0: the buffer is full.
Procedure.i nvgRecord(*n)
  If nvsUsed >= #NVS_MAX : ProcedureReturn 0 : EndIf
  PokeI(*n, nvsUsed) : nvsUsed = nvsUsed + 1
  ProcedureReturn nvsMapped + (nvsUsed - 1) * #NEON_SERVICE_SHAPE_BYTES
EndProcedure
Procedure nvgDraws(what.i, *p.nvgPicture, first.i, count.i)
  Define descriptors.i = *p\descriptors
  vkCmdBindPipeline(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvgPipelines[what])
  vkCmdBindDescriptorSets(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvgLayout, 0, 1, @descriptors, 0, 0)
  vkCmdDraw(nvcCommand, 4, count, 0, first)
  nvcDrawCount = nvcDrawCount + 1
EndProcedure

; --- the passes in front of a frame ------------------------------------
Procedure nvgPassBegin(*to.nvgPicture, w.i, h.i)
  Define rpbi.VkRenderPassBeginInfo
  rpbi\sType = #VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO : rpbi\renderPass = nvgPass : rpbi\framebuffer = *to\framebuffer
  rpbi\renderArea\extent\width = w : rpbi\renderArea\extent\height = h
  vkCmdBeginRenderPass(nvcCommand, @rpbi, #VK_SUBPASS_CONTENTS_INLINE)
  nvgNow[2] = nvgNow[2] + 1
EndProcedure
; What the pass has drawn is there for the next one to read.
Procedure nvgPassEnd(*to.nvgPicture, w.i, h.i)
  Define mb.VkMemoryBarrier
  vkCmdEndRenderPass(nvcCommand)
  mb\sType = #VK_STRUCTURE_TYPE_MEMORY_BARRIER : mb\srcAccessMask = #VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT : mb\dstAccessMask = #VK_ACCESS_SHADER_READ_BIT
  vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 1, @mb, 0, 0, 0, 0)
  *to\rw = w : *to\rh = h
EndProcedure

; Begins the capture, in a recording that NeonVkChromeOpen has opened: a picture of w by h of the canvas's units at
; 1/scale of their size, one color all over. Until NeonVkGlassEnd everything that is drawn goes into it.
Procedure.i NeonVkGlassBegin(w.i, h.i, scale.i, r.f, g.f, b.f)
  Define rc.i, tw.i, th.i, *to.nvgPicture = @nvgImage[0], back.nvsShape
  If nvcPrelude = 0 Or nvcInFrame <> 0 Or nvcLent <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  tw = w / scale : th = h / scale
  If tw < 1 Or th < 1 Or tw * scale <> w Or th * scale <> h : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  nvgSweep()
  rc = nvgReady() : If rc = 0 : rc = nvsReady() : EndIf
  If rc = 0 : rc = nvgRoom(*to, tw, th) : EndIf
  If rc <> 0 : ProcedureReturn rc : EndIf
  nvsFrameNew()
  nvgKeptFramebuffer = nvcFramebuffer : nvgKeptLogicalW = nvcLogicalW : nvgKeptLogicalH = nvcLogicalH
  nvgKeptPhysicalW = nvcPhysicalW : nvgKeptPhysicalH = nvcPhysicalH : nvgKeptPitch = nvcPitch : nvgKeptRotation = nvcRotation
  nvgKeptCanvasW = NeonVkPortCanvasWidth() : nvgKeptCanvasH = NeonVkPortCanvasHeight() : nvgKeptTargetW = NeonVkPortTargetWidth() : nvgKeptTargetH = NeonVkPortTargetHeight()
  nvgKeptCameraX = NeonVkPortCameraX() : nvgKeptCameraY = NeonVkPortCameraY() : nvgKeptZoom = NeonVkPortCameraZoom()
  nvcLent = 1
  nvcFramebuffer = *to\framebuffer : nvcLogicalW = *to\w : nvcLogicalH = *to\h : nvcPhysicalW = *to\w : nvcPhysicalH = *to\h
  nvcWidth = *to\w : nvcHeight = *to\h : nvcPitch = *to\w * 4 : nvcRotation = 0
  nvsWideX = *to\w : nvsWideX = nvsWideX / tw : nvsWideY = *to\h : nvsWideY = nvsWideY / th
  rc = NeonVkPortCanvas(w, h, tw, th)
  nvgPassBegin(*to, tw, th)
  nvcPassState()
  nvgCaptureScale = scale : nvgCapturedW = tw : nvgCapturedH = th : nvgCapturedFrame = 0
  nvgNow[1] = nvgNow[1] + 1
  If rc = 0
    back\w = w : back\h = h : back\r = w : back\b = h : back\hx = w : back\hy = h : back\clipRadius = -1.0 : back\kind = #NVS_BOX
    back\colorA[0] = r : back\colorA[1] = g : back\colorA[2] = b : back\colorA[3] = 1.0
    rc = NeonVkShapesDraw(@back, 1, w, h)
  EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i NeonVkGlassCapturing()
  ProcedureReturn nvcLent
EndProcedure
; How many of the canvas's units a texel of the capture is wide.
Procedure.i NeonVkGlassScale()
  If nvcLent = 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn nvgCaptureScale
EndProcedure
Procedure.i NeonVkGlassEnd()
  If nvcLent = 0 Or nvcInFrame = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  nvgPassEnd(@nvgImage[0], nvgCapturedW, nvgCapturedH)
  nvcInFrame = 0
  NeonVkGlassGiveBack()
  nvgCapturedFrame = nvcFrameNumber
  ProcedureReturn 0
EndProcedure

; THE CURVE. 17 weights that fall as a bell does, as wide as asked: `spread` is the square of its standard
; deviation, in texels. The weights are q to the power of the distance squared, and q is found by halving: cut off
; after eight texels the bell is narrower than its formula says, and what is asked for is the width that comes out.
Procedure nvgCurve(spread.f)
  Define low.f, high.f = 1.0, q.f, k.i, i.i, sum.f, wide.f, w.f, p.f, qq.f, Dim one.f[9]
  If spread = nvgCurveOf : ProcedureReturn : EndIf
  nvgCurveOf = spread
  For k = 1 To 24
    q = (low + high) * 0.5
    sum = 0.5 : wide = 0.0 : w = 1.0 : p = q : qq = q * q
    For i = 1 To 8 : w = w * p : p = p * qq : one[i] = w : sum = sum + w : wide = wide + w * i * i : Next
    If wide < spread * sum : low = q : Else : high = q : EndIf
  Next
  nvgWeight[0] = 0.5 / sum
  For i = 1 To 4                                               ; two and two: the read lies between them
    w = one[i * 2 - 1] + one[i * 2]
    nvgFar[i - 1] = i * 2 - 1
    If w > 0.0 : nvgFar[i - 1] = nvgFar[i - 1] + one[i * 2] / w : EndIf
    nvgWeight[i] = w * 0.5 / sum
  Next
EndProcedure

; One pass from the part of *from that begins at ox, oy into the first w by h texels of *to: across or down through
; the curve, or, for #NVG_HALVE, twice as much of *from on each side made half as big.
Procedure.i nvgStep(what.i, *from.nvgPicture, *to.nvgPicture, ox.i, oy.i, w.i, h.i, down.i)
  Define rc.i, *rec.nvsShape, n.i, view.VkViewport, sc.VkRect2D, buffer.i, offset.q, fw.f = *from\w, fh.f = *from\h, sw.i = w, sh.i = h, k.i, v.f
  rc = nvgPipeline(what) : If rc = 0 : rc = nvgRoom(*to, w, h) : EndIf
  If rc <> 0 : ProcedureReturn rc : EndIf
  *rec = nvgRecord(@n) : If *rec = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  If what = #NVG_HALVE : sw = w * 2 : sh = h * 2 : EndIf
  For k = 0 To 15 : PokeQ(*rec + k * 8, 0) : Next
  *rec\w = w : *rec\h = h
  *rec\l = ox / fw : *rec\t = oy / fh : *rec\r = (ox + sw) / fw : *rec\b = (oy + sh) / fh
  *rec\clip[0] = (ox + 0.5) / fw : *rec\clip[1] = (oy + 0.5) / fh : *rec\clip[2] = (ox + sw - 0.5) / fw : *rec\clip[3] = (oy + sh - 0.5) / fh
  *rec\clipRadius = -1.0
  If what = #NVG_BLUR
    *rec\extra[0] = nvgWeight[0]
    If down : v = 1.0 / fh : *rec\extra[2] = v : Else : v = 1.0 / fw : *rec\extra[1] = v : EndIf
    For k = 0 To 3 : *rec\colorA[k] = nvgFar[k] : *rec\colorB[k] = nvgWeight[k + 1] : Next
  EndIf
  If nvcFillMost : nvcFillUsed = nvcFillUsed + w * h * #NVC_FILL_BLUR : EndIf
  nvgPassBegin(*to, w, h)
  view\width = *to\w : view\height = *to\h : view\maxDepth = 1.0
  vkCmdSetViewport(nvcCommand, 0, 1, @view)
  sc\extent\width = w : sc\extent\height = h
  vkCmdSetScissor(nvcCommand, 0, 1, @sc)
  For k = 0 To 7 : nvsPlace[k] = 0.0 : Next
  nvsPlace[0] = 2.0 / *to\w : nvsPlace[2] = -1.0 : nvsPlace[5] = 2.0 / *to\h : nvsPlace[6] = -1.0
  buffer = nvsBuffer
  vkCmdBindVertexBuffers(nvcCommand, 0, 1, @buffer, @offset)
  vkCmdPushConstants(nvcCommand, nvgLayout, #VK_SHADER_STAGE_VERTEX_BIT, 0, 32, @nvsPlace[0])
  nvgDraws(what, *from, n, 1)
  nvgPassEnd(*to, w, h)
  ProcedureReturn 0
EndProcedure

; Glass `slot` from the part x, y, w, h of what was captured last, in the canvas's units; all of them multiples of
; work, which is how many units a texel of the finished blur is wide. sigma, the curve's standard deviation, in units too.
Procedure.i NeonVkGlassBlur(slot.i, x.i, y.i, w.i, h.i, work.i, sigma.f)
  Define rc.i, n.i, ox.i, oy.i, tw.i, th.i, from.i, into.i, spread.f, own.f, *made.nvgPicture
  If nvcPrelude = 0 Or nvcInFrame <> 0 Or nvcLent <> 0 Or nvgCapturedFrame <> nvcFrameNumber : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If slot < 0 Or slot >= #NEON_SERVICE_MAX_GLASS Or work < nvgCaptureScale Or x < 0 Or y < 0 Or w < work Or h < work : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  If x % work Or y % work Or w % work Or h % work Or work % nvgCaptureScale : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  ox = x / nvgCaptureScale : oy = y / nvgCaptureScale : tw = w / nvgCaptureScale : th = h / nvgCaptureScale
  If ox + tw > nvgCapturedW Or oy + th > nvgCapturedH : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  ; What the way there and back blurs by itself comes off, in texels of the finished blur squared: a texel of the
  ; capture is the mean of its square (1/12), one of a halving is two next to each other (1/16 of its own), and
  ; between two texels the texture unit draws a straight line (1/6).
  own = 0.0 : n = work / nvgCaptureScale
  If nvgCaptureScale > 1 : own = 1.0 / (12.0 * n * n) : EndIf
  If work > 1 : own = own + 1.0 / 6.0 : EndIf
  While n > 1
    own = own + 4.0 / (16.0 * n * n)
    into = 1 + Bool(from = 1)
    tw = tw / 2 : th = th / 2
    rc = nvgStep(#NVG_HALVE, @nvgImage[from], @nvgImage[into], ox, oy, tw, th, 0) : If rc <> 0 : ProcedureReturn rc : EndIf
    ox = 0 : oy = 0 : from = into : n = n / 2
  Wend
  spread = sigma / work : spread = spread * spread - own
  If spread < 0.0001 : spread = 0.0001 : EndIf
  If spread > 23.0 : spread = 23.0 : EndIf
  nvgCurve(spread)
  into = 1 + Bool(from = 1) : *made = @nvgImage[#NVG_SCRATCH + slot]
  rc = nvgStep(#NVG_BLUR, @nvgImage[from], @nvgImage[into], ox, oy, tw, th, 0)
  If rc = 0 : rc = nvgStep(#NVG_BLUR, @nvgImage[into], *made, 0, 0, tw, th, 1) : EndIf
  ProcedureReturn rc
EndProcedure

; --- in a frame --------------------------------------------------------
Procedure nvgFill(*rec.nvsShape)
  If nvcFillMost : nvcFill(nvsPixel(*rec\x * nvsPxX) - 1, nvsPixel(*rec\y * nvsPxY) - 1, nvsPixel((*rec\x + *rec\w) * nvsPxX) + 1, nvsPixel((*rec\y + *rec\h) * nvsPxY) + 1, #NVC_FILL_SHAPE) : EndIf
EndProcedure
; The glass at *rec, a shape as the service takes it (its colors: the tint, whose alpha says how much of it), with
; the blur of `slot`, which was made from the part x, y, w, h of this canvas.
Procedure.i NeonVkGlassDraw(*rec.nvsShape, slot.i, x.f, y.f, w.f, h.f, canvasW.f, canvasH.f)
  Define rc.i, *p.nvgPicture, one.nvsShape, k.i, sx.f, sy.f, pw.f, ph.f, clipped.i, n.i, rim.i, Dim cut.f[44], cuts.i, *into
  If nvcInFrame = 0 Or slot < 0 Or slot >= #NEON_SERVICE_MAX_GLASS : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  *p = @nvgImage[#NVG_SCRATCH + slot]
  If *p\rw < 1 Or nvgDevice <> nvcDevice : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If w < 0.01 Or h < 0.01 Or canvasW <= 0.0 Or canvasH <= 0.0 : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf      ; divided by below; a blur is of whole units
  rc = nvsReady() : If rc <> 0 : ProcedureReturn rc : EndIf
  nvsFrameNew()
  If *rec\clipRadius >= 0.0 : clipped = #NVG_CLIPPED : EndIf
  rc = nvgPipeline(#NVG_GLASS + clipped) : If rc = 0 : rc = nvgPipeline(#NVG_INSIDE + clipped) : EndIf
  If rc <> 0 : ProcedureReturn rc : EndIf
  For k = 0 To 15 : PokeQ(@one + k * 8, PeekQ(*rec + k * 8)) : Next
  pw = *p\w : ph = *p\h
  sx = *p\rw / (w * pw) : sy = *p\rh / (h * ph)
  one\extra[0] = sx : one\extra[1] = sy : one\extra[2] = 0.0 - x * sx : one\extra[3] = 0.0 - y * sy
  one\colorB[0] = 0.5 / pw : one\colorB[1] = 0.5 / ph : one\colorB[2] = (*p\rw - 0.5) / pw : one\colorB[3] = (*p\rh - 0.5) / ph
  rc = nvsStateFor(canvasW, canvasH, nvgLayout) : If rc <> 0 : ProcedureReturn rc : EndIf
  If nvsUsed + 11 > #NVS_MAX : nvsStateBack() : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  nvgFill(*rec)
  rim = nvsUsed
  If nvsCut(@one, nvsSoft(@one), -1.0)
    cut[0] = nvsU[2] : cut[1] = nvsV[1] : cut[2] = nvsU[3] : cut[3] = nvsV[2]            ; the inside, in three
    cut[4] = nvsU[1] : cut[5] = nvsV[4] : cut[6] = nvsU[2] : cut[7] = nvsV[5]
    cut[8] = nvsU[3] : cut[9] = nvsV[6] : cut[10] = nvsU[4] : cut[11] = nvsV[7]
    cut[12] = nvsU[0] : cut[13] = nvsV[0] : cut[14] = nvsU[2] : cut[15] = nvsV[4]        ; the corners
    cut[16] = nvsU[0] : cut[17] = nvsV[5] : cut[18] = nvsU[2] : cut[19] = nvsV[3]
    cut[20] = nvsU[3] : cut[21] = nvsV[0] : cut[22] = nvsU[5] : cut[23] = nvsV[6]
    cut[24] = nvsU[3] : cut[25] = nvsV[7] : cut[26] = nvsU[5] : cut[27] = nvsV[3]
    cut[28] = nvsU[2] : cut[29] = nvsV[0] : cut[30] = nvsU[3] : cut[31] = nvsV[1]        ; the edges
    cut[32] = nvsU[2] : cut[33] = nvsV[2] : cut[34] = nvsU[3] : cut[35] = nvsV[3]
    cut[36] = nvsU[0] : cut[37] = nvsV[4] : cut[38] = nvsU[1] : cut[39] = nvsV[5]
    cut[40] = nvsU[4] : cut[41] = nvsV[6] : cut[42] = nvsU[5] : cut[43] = nvsV[7]
    cuts = 11
  EndIf
  For k = 0 To cuts - 1
    If k = 3 And nvsUsed > rim : nvgDraws(#NVG_INSIDE + clipped, *p, rim, nvsUsed - rim) : rim = nvsUsed : EndIf
    If cut[k * 4 + 2] > cut[k * 4] And cut[k * 4 + 3] > cut[k * 4 + 1]
      *into = nvgRecord(@n) : nvsPieceAt(@one, *into, cut[k * 4], cut[k * 4 + 1], cut[k * 4 + 2], cut[k * 4 + 3])
    EndIf
  Next
  If cuts = 0                                                  ; its corners reach into each other: whole
    *into = nvgRecord(@n) : For k = 0 To 15 : PokeQ(*into + k * 8, PeekQ(@one + k * 8)) : Next
  EndIf
  If nvsUsed > rim : nvgDraws(#NVG_GLASS + clipped, *p, rim, nvsUsed - rim) : EndIf
  nvsStateBack()
  nvgNow[0] = nvgNow[0] + 1
  ProcedureReturn 0
EndProcedure

; What a frame of the window came to, when it has been handed to the graphics unit; and nothing counted, for a new program.
Procedure NeonVkGlassFrameDone()
  Define k.i
  For k = 0 To 2 : nvgLast[k] = nvgNow[k] : nvgAll[k] = nvgAll[k] + nvgNow[k] : nvgNow[k] = 0 : Next
EndProcedure
Procedure NeonVkGlassCountNew()
  Define k.i
  For k = 0 To 2 : nvgLast[k] = 0 : nvgAll[k] = 0 : nvgNow[k] = 0 : Next
EndProcedure

; --- the program's pictures --------------------------------------------
; A picture is copied to the graphics unit's memory once, with every smaller size of it down to a single texel, each
; the mean of four of the one before: drawn small it is as smooth as drawn large. The mean is of the colors as far as
; they show, so nothing of what lies under a transparent texel comes out at an edge.
Procedure nvgHalf(from.i, fw.i, fh.i, into.i, w.i, h.i)
  Define x.i, y.i, k.i, at.i, x1.i, y1.i, c.i, a.i, all.i, r.i, g.i, b.i, Dim four.i[4]
  For y = 0 To h - 1
    y1 = y * 2 + 1 : If y1 >= fh : y1 = fh - 1 : EndIf
    For x = 0 To w - 1
      x1 = x * 2 + 1 : If x1 >= fw : x1 = fw - 1 : EndIf
      four[0] = (y * 2 * fw + x * 2) * 4 : four[1] = (y * 2 * fw + x1) * 4 : four[2] = (y1 * fw + x * 2) * 4 : four[3] = (y1 * fw + x1) * 4
      all = 0 : r = 0 : g = 0 : b = 0
      For k = 0 To 3
        at = from + four[k] : c = PeekL(at) & $FFFFFFFF : a = c >> 24
        all = all + a : b = b + (c & 255) * a : g = g + ((c >> 8) & 255) * a : r = r + ((c >> 16) & 255) * a
      Next
      c = 0                                                    ; | binds tighter than << in this language: every shift has its brackets
      If all : c = (((all + 2) / 4) << 24) | (((r + all / 2) / all) << 16) | (((g + all / 2) / all) << 8) | ((b + all / 2) / all) : EndIf
      PokeL(into + (y * w + x) * 4, c)
    Next
  Next
EndProcedure

; Picture `slot` from width by height texels of four bytes: red, green, blue, alpha, or blue first when bgra is set.
; Outside a frame, with nothing on its way.
Procedure.i NeonVkPictureLoad(slot.i, *pixels, width.i, height.i, bgra.i)
  Define rc.i, *p.nvgPicture, fresh.nvgPicture, levels.i = 1, k.i, w.i, h.i, bytes.i, buffer.i, memory.i, mapped.i, c.i, Dim at.i[12], Dim copy.VkBufferImageCopy[12]
  Define bi.VkCommandBufferBeginInfo, bar.VkImageMemoryBarrier
  If slot < 0 Or slot >= #NEON_SERVICE_MAX_PICTURES Or *pixels = 0 Or width < 1 Or height < 1 Or width > #NEON_SERVICE_MAX_PICTURE_DIM Or height > #NEON_SERVICE_MAX_PICTURE_DIM : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvcOtherPending <> 0 Or nvdPresentPending() <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  rc = nvgReady() : If rc = 0 : rc = vkDeviceWaitIdle(nvgDevice) : EndIf
  If rc <> 0 : ProcedureReturn rc : EndIf
  w = width : h = height : While (w > 1 Or h > 1) And levels < 11 : w = w / 2 : h = h / 2 : If w < 1 : w = 1 : EndIf : If h < 1 : h = 1 : EndIf : levels = levels + 1 : Wend
  w = width : h = height
  For k = 0 To levels - 1                                      ; where each size lies in the buffer
    bytes = bytes + #NEON_VK_CHROME_ATLAS_PAD : at[k] = bytes
    copy[k]\bufferOffset = bytes : copy[k]\imageSubresource\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT : copy[k]\imageSubresource\mipLevel = k : copy[k]\imageSubresource\layerCount = 1
    copy[k]\imageExtent\width = w : copy[k]\imageExtent\height = h : copy[k]\imageExtent\depth = 1
    bytes = (bytes + w * h * 4 + #NEON_VK_CHROME_ATLAS_PAD - 1) & ~(#NEON_VK_CHROME_ATLAS_PAD - 1)
    w = w / 2 : h = h / 2 : If w < 1 : w = 1 : EndIf : If h < 1 : h = 1 : EndIf
  Next
  rc = nvcBufferCreate(bytes, #VK_BUFFER_USAGE_TRANSFER_SRC_BIT, @buffer, @memory)
  If rc = 0 : rc = vkMapMemory(nvgDevice, memory, 0, #VK_WHOLE_SIZE, 0, @mapped) : EndIf
  If rc = 0 : rc = nvgMake(@fresh, width, height, levels, 0) : EndIf
  If rc = 0
    For k = 0 To width * height - 1
      c = PeekA(*pixels + k * 4) | (PeekA(*pixels + k * 4 + 1) << 8) | (PeekA(*pixels + k * 4 + 2) << 16) | (PeekA(*pixels + k * 4 + 3) << 24)
      If bgra = 0 : c = (c & $FF00FF00) | ((c & 255) << 16) | ((c >> 16) & 255) : EndIf
      PokeL(mapped + at[0] + k * 4, c)
    Next
    w = width : h = height
    For k = 1 To levels - 1
      nvgHalf(mapped + at[k - 1], w, h, mapped + at[k], copy[k]\imageExtent\width, copy[k]\imageExtent\height)
      w = copy[k]\imageExtent\width : h = copy[k]\imageExtent\height
    Next
    bar\sType = #VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER : bar\dstAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_UNDEFINED : bar\newLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
    bar\srcQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED : bar\dstQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED : bar\image = fresh\image
    bar\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT : bar\subresourceRange\levelCount = levels : bar\subresourceRange\layerCount = 1
    bi\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO : bi\flags = #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    rc = vkResetCommandBuffer(nvcCommand, 0) : If rc = 0 : rc = vkBeginCommandBuffer(nvcCommand, @bi) : EndIf
  EndIf
  If rc = 0
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, #VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    vkCmdCopyBufferToImage(nvcCommand, buffer, fresh\image, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, levels, @copy[0])
    bar\srcAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT : bar\dstAccessMask = #VK_ACCESS_SHADER_READ_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : bar\newLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TRANSFER_BIT, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    rc = vkEndCommandBuffer(nvcCommand)
    If rc = 0 : rc = nvcSubmitAndWait() : EndIf
    If rc <> 0
      If vkDeviceWaitIdle(nvgDevice) <> 0 : nvcReady = 0 : ProcedureReturn rc : EndIf      ; the copy may still run: everything stays where it is
    EndIf
  EndIf
  If mapped : vkUnmapMemory(nvgDevice, memory) : EndIf
  If buffer : vkDestroyBuffer(nvgDevice, buffer, 0) : EndIf
  If memory : vkFreeMemory(nvgDevice, memory, 0) : EndIf
  If rc <> 0 : nvgDrop(@fresh) : ProcedureReturn rc : EndIf
  *p = @nvgImage[#NVG_PICTURE + slot]
  If *p\image : nvgDrop(*p) : Else : nvgPictures = nvgPictures + 1 : EndIf
  For k = 0 To SizeOf(nvgPicture) - 8 Step 8 : PokeI(*p + k, PeekI(@fresh + k)) : Next
  *p\rw = width : *p\rh = height
  ProcedureReturn 0
EndProcedure
Procedure.i NeonVkPictureFree(slot.i)
  Define rc.i, *p.nvgPicture
  If slot < 0 Or slot >= #NEON_SERVICE_MAX_PICTURES : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvcOtherPending <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  *p = @nvgImage[#NVG_PICTURE + slot] : If *p\image = 0 : ProcedureReturn 0 : EndIf
  rc = vkDeviceWaitIdle(nvgDevice) : If rc <> 0 : ProcedureReturn rc : EndIf
  nvgDrop(*p) : nvgPictures = nvgPictures - 1
  ProcedureReturn 0
EndProcedure
; The picture in a circle: *rec is a disc's shape, its color what the picture is multiplied by.
Procedure.i NeonVkPictureDraw(*rec.nvsShape, slot.i, canvasW.f, canvasH.f)
  Define rc.i, k.i, n.i, what.i = #NVG_ROUND, *into, *p.nvgPicture
  If nvcInFrame = 0 Or slot < 0 Or slot >= #NEON_SERVICE_MAX_PICTURES Or canvasW <= 0.0 Or canvasH <= 0.0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  *p = @nvgImage[#NVG_PICTURE + slot] : If *p\image = 0 Or nvgDevice <> nvcDevice : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  rc = nvsReady() : If rc <> 0 : ProcedureReturn rc : EndIf
  nvsFrameNew()
  If *rec\clipRadius >= 0.0 : what = what + #NVG_CLIPPED : EndIf
  rc = nvgPipeline(what) : If rc = 0 : rc = nvsStateFor(canvasW, canvasH, nvgLayout) : EndIf
  If rc <> 0 : ProcedureReturn rc : EndIf
  *into = nvgRecord(@n) : If *into = 0 : nvsStateBack() : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  For k = 0 To 15 : PokeQ(*into + k * 8, PeekQ(*rec + k * 8)) : Next
  nvgFill(*rec)
  nvgDraws(what, *p, n, 1)
  nvsStateBack()
  ProcedureReturn 0
EndProcedure
