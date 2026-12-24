; Blits and resolves as draws of the driver's own: a target's rectangle, each
; pixel of which a fragment shader takes from the source. And the resolves of a
; render pass that the backend leaves to the driver.
; SPDX-License-Identifier: MIT

#ANVIL_VK_WORK_BLIT = 4 : #ANVIL_VK_WORK_RESOLVE = 5
Structure AvkPicture Align #PB_Structure_AlignC
  own.i : format.i : mask.i
  source.AnvilVkOwnBinding
  target.AnvilVkBackendSurface
  width.i : height.i                    ; of the target
  x.i : y.i : w.i : h.i
  from.f[2] : step.f[2] : size.f[2] : held.f[2] : slice.f : last.f : corner.f[2] : most.l[2]
EndStructure

; How a format's texels go through a blit: the format to read, and for depth and
; stencil the whole numbers that stand for it with the components aspects names.
Procedure.i avkPictureFormat(format.i, aspects.i, *mask)
  PokeI(*mask, 15)
  Select format
    Case #VK_FORMAT_D16_UNORM : ProcedureReturn #VK_FORMAT_R16_UINT
    Case #VK_FORMAT_D32_SFLOAT : ProcedureReturn #VK_FORMAT_R32_UINT
    Case #VK_FORMAT_X8_D24_UNORM_PACK32, #VK_FORMAT_D24_UNORM_S8_UINT
      PokeI(*mask, Bool(aspects & #VK_IMAGE_ASPECT_STENCIL_BIT) | (Bool(aspects & #VK_IMAGE_ASPECT_DEPTH_BIT) * 14))      ; the stencil is the lowest byte
      ProcedureReturn #VK_FORMAT_R8G8B8A8_UINT
  EndSelect
  ProcedureReturn format
EndProcedure
; The level at *s as the source: layers or slices from first on.
Procedure avkPictureSource(*p.AvkPicture, *s.AnvilVkSurface, format.i, first.i, count.i)
  Define *b.AnvilVkBackendSampledImage = @*p\source\image, info.AnvilVkFormatInfo, w.i = *s\width, h.i = *s\height
  If avkBackendFormatInfo(format, @info) : w = w * info\blockW : h = h * info\blockH : EndIf       ; the memory is in blocks, a texture in texels
  *b\base = *s\base + first * *s\stride : *b\layerStride = *s\stride : *b\layers = count : *b\width = w : *b\height = h : *b\format = format
  *b\tiling = #VK_IMAGE_TILING_OPTIMAL : *b\backendLayout = *s\layout : *b\oneRow = Bool(*s\pitch)
  *b\hasAddressModes = 1 : *b\addressModeU = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : *b\addressModeV = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : *b\addressModeW = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
  *b\magFilter = #VK_FILTER_LINEAR : *b\minFilter = #VK_FILTER_LINEAR
  *p\held[0] = w : *p\held[1] = h : *p\most[0] = -1 : *p\most[1] = -1
EndProcedure

Procedure.i avkPicturePipeline(d.i, *p.AvkPicture)
  ProcedureReturn avkOwnPipeline(d, *p\format, 0, 0, 0, 1, *p\own, *p\mask)
EndProcedure
Procedure.i avkPictureBytes(d.i, *p.AvkPicture)
  Define g.i = avkPicturePipeline(d, *p)
  If g = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn 512 + avkStateBytes(g)
EndProcedure
; One picture as a job, from the free memory at avkPassTop on.
Procedure.i avkPictureRun(d.i, *p.AvkPicture)
  Define job.AnvilVkBackendPass, g.i = avkPicturePipeline(d, *p), k.i, rc.i, draw.AnvilVkBackendVertices, one.f = 1.0, size.f, Dim own.AnvilVkOwnBinding[3]
  Define *gp_g.AvkGraphicsPipeline = avkGpAt[g]
  If g = 0 : ProcedureReturn -1 : EndIf
  For k = 0 To SizeOf(AnvilVkBackendPass) - 8 Step 8 : PokeI(@job + k, 0) : Next
  job\width = *p\width : job\height = *p\height : job\samples = 1 : job\colors = 1 : job\draws = 1 : job\needed = 1 : job\wait = 1
  job\x = *p\x : job\y = *p\y : job\w = *p\w : job\h = *p\h
  avkCopyRecordedData(@job\color[0], @*p\target, SizeOf(AnvilVkBackendSurface)) : job\color[0]\format = *p\format : job\color[0]\store = 1
  job\color[0]\load = Bool(*p\mask <> 15 Or *p\w <> *p\width Or *p\h <> *p\height)
  avkRunRanges = 0 : avkPassStored = 0
  rc = avkBackendPassOpen(@job) : If rc <> #VK_SUCCESS : ProcedureReturn -1 : EndIf
  For k = 0 To SizeOf(AnvilVkDrawState) - 8 Step 8 : PokeI(@avkClearState + k, 0) : Next
  size = *p\width : avkClearState\viewport[2] = PeekL(@size) : size = *p\height : avkClearState\viewport[3] = PeekL(@size) : avkClearState\viewport[5] = PeekL(@one)
  avkClearState\scissor[0] = *p\x : avkClearState\scissor[1] = *p\y : avkClearState\scissor[2] = *p\w : avkClearState\scissor[3] = *p\h : avkClearState\lineWidth = PeekL(@one)
  avkCopyRecordedData(@avkClearState\bind\push[8], @*p\from[0], 56)
  For k = 0 To 2 : avkCopyRecordedData(@own[k], @*p\source, SizeOf(AnvilVkOwnBinding)) : Next
  avkFixedState(@avkClearState\fixed, @*gp_g\g\fixed, 0)
  avkPassOwn = @own[0] : rc = avkStateReady(d, g, @avkClearState) : avkPassOwn = 0
  If rc = #VK_SUCCESS : draw\count = 4 : draw\instances = 1 : rc = avkBackendPassVertices(@*gp_g\g, @draw) : EndIf
  If rc <> #VK_SUCCESS : avkBackendPassDrop() : ProcedureReturn -1 : EndIf
  avkRunSpan(avkPassZero, avkPassTop - avkPassZero)
  ProcedureReturn avkBackendPassClose(@avkRunRange[0], avkRunRanges, avkPassStored)
EndProcedure
; ----------------------------------------------------------------------
;  vkCmdBlitImage AND vkCmdResolveImage
; ----------------------------------------------------------------------
; to, size: the target's rectangle and its layers or slices; from: the source place
; of its first corner; line: how far the source goes, against the target if below 0.
Procedure avkGeneralBlit(c.i, source.i, target.i, count.i, *regions, filter.i, resolve.i)
  Define a.i = avkImgSlot(source), b.i = avkImgSlot(target), from.AnvilVkFormatInfo, into.AnvilVkFormatInfo, w.AnvilVkImageWork, i.i, k.i, d.i = avkPoolDev[avkCmdPool[c]], *bl.VkImageBlit, *r.VkImageResolve
  Define Dim s0.i[3], Dim s1.i[3], Dim d0.i[3], Dim d1.i[3], Dim have.i[3], Dim room.i[3], *src.VkImageSubresourceLayers, *dst.VkImageSubresourceLayers, bad.i, deep.i, step_.i = SizeOf(VkImageBlit)
  If resolve : step_ = SizeOf(VkImageResolve) : EndIf
  If avkWorkOpen(c, count, *regions, "A blit or a resolve needs regions.") = 0 : ProcedureReturn : EndIf
  If a = 0 Or b = 0 : avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "A blit or a resolve names an image that is not live.") : ProcedureReturn : EndIf
  If avkImgDev[a] <> d Or avkImgDev[b] <> d Or avkImgBound[a] = 0 Or avkImgBound[b] = 0 Or avkBackendFormatInfo(avkImgFormat[a], @from) = 0 Or avkBackendFormatInfo(avkImgFormat[b], @into) = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "A blit or a resolve names an image that is not bound or of another device.") : ProcedureReturn
  EndIf
  deep = Bool(from\flags & #ANVIL_VK_FORMAT_DEPTH)
  k = #ANVIL_VK_FORMAT_SINT | #ANVIL_VK_FORMAT_UINT
  If resolve : bad = Bool(avkImgSamples[a] <> 4 Or avkImgSamples[b] <> 1 Or avkImgFormat[a] <> avkImgFormat[b] Or deep)
  Else : bad = Bool(avkImgSamples[a] <> 1 Or avkImgSamples[b] <> 1 Or (from\flags & k) <> (into\flags & k) Or (deep And (avkImgFormat[a] <> avkImgFormat[b] Or filter)) Or avkImgTiling[a] = #VK_IMAGE_TILING_LINEAR) : EndIf
  If resolve = 0 And filter And (from\flags & #ANVIL_VK_FORMAT_FILTER) = 0 : avkCbFail(c, #VK_ERROR_FORMAT_NOT_SUPPORTED, "The texture unit does not filter this format: blit it with VK_FILTER_NEAREST.") : ProcedureReturn : EndIf
  If bad Or (deep = 0 And (into\flags & #ANVIL_VK_FORMAT_TARGET) = 0) Or filter > 1 : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A blit or a resolve has images whose formats, samples, tiling or filter do not go together.") : ProcedureReturn : EndIf
  For i = 0 To count - 1
    *bl = *regions + i * step_ : *r = *bl : *src = @*bl\srcSubresource : *dst = @*bl\dstSubresource
    If resolve
      *dst = @*r\dstSubresource
      s0[0] = *r\srcOffset\x : s0[1] = *r\srcOffset\y : s0[2] = 0 : d0[0] = *r\dstOffset\x : d0[1] = *r\dstOffset\y : d0[2] = 0
      s1[0] = s0[0] + avkU32(@*r\extent\width) : s1[1] = s0[1] + avkU32(@*r\extent\height) : s1[2] = 1 : d1[0] = d0[0] + avkU32(@*r\extent\width) : d1[1] = d0[1] + avkU32(@*r\extent\height) : d1[2] = 1
    Else
      For k = 0 To 2 : s0[k] = PeekL(@*bl\srcOffsets[0] + k * 4) : s1[k] = PeekL(@*bl\srcOffsets[1] + k * 4) : d0[k] = PeekL(@*bl\dstOffsets[0] + k * 4) : d1[k] = PeekL(@*bl\dstOffsets[1] + k * 4) : Next
    EndIf
    w\sourceLevel = avkU32(@*src\mipLevel) : w\targetLevel = avkU32(@*dst\mipLevel) : If w\sourceLevel >= avkImgLevels[a] Or w\targetLevel >= avkImgLevels[b] : bad = 1 : Break : EndIf
    ; Layers count like slices, one to one.
    have[0] = avkMipDimension(avkImgW[a], w\sourceLevel) : have[1] = avkMipDimension(avkImgH[a], w\sourceLevel) : have[2] = avkMipDimension(avkImgD[a], w\sourceLevel)
    room[0] = avkMipDimension(avkImgW[b], w\targetLevel) : room[1] = avkMipDimension(avkImgH[b], w\targetLevel) : room[2] = avkMipDimension(avkImgD[b], w\targetLevel)
    If avkImgType[a] <> #VK_IMAGE_TYPE_3D : s0[2] = avkU32(@*src\baseArrayLayer) : s1[2] = s0[2] + avkU32(@*src\layerCount) : have[2] = avkImgLayers[a] : EndIf
    If avkImgType[b] <> #VK_IMAGE_TYPE_3D : d0[2] = avkU32(@*dst\baseArrayLayer) : d1[2] = d0[2] + avkU32(@*dst\layerCount) : room[2] = avkImgLayers[b] : EndIf
    For k = 0 To 2
      If k And avkImgType[a] = #VK_IMAGE_TYPE_1D And k = 1 : s0[1] = 0 : s1[1] = 1 : EndIf
      If k And avkImgType[b] = #VK_IMAGE_TYPE_1D And k = 1 : d0[1] = 0 : d1[1] = 1 : EndIf
      If d0[k] > d1[k] : Swap d0[k], d1[k] : Swap s0[k], s1[k] : EndIf
      If d0[k] < 0 Or d1[k] > room[k] Or s0[k] < 0 Or s1[k] < 0 Or s0[k] > have[k] Or s1[k] > have[k] Or s0[k] = s1[k] : bad = 1 : EndIf
      w\to[k] = d0[k] : w\size[k] = d1[k] - d0[k] : w\from[k] = s0[k] : w\line[k] = s1[k] - s0[k]
    Next
    If bad : Break : EndIf
    If w\size[0] = 0 Or w\size[1] = 0 Or w\size[2] = 0 : Continue : EndIf
    w\mode = #ANVIL_VK_WORK_BLIT : If resolve : w\mode = #ANVIL_VK_WORK_RESOLVE : EndIf
    w\source = source : w\target = target : w\buffer = 0 : w\shift = filter : w\aspect = avkU32(@*src\aspectMask)
    If avkWorkAppend(c, @w) = 0 : ProcedureReturn : EndIf
  Next
  If bad : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A region of a blit or a resolve reaches outside an image, or is empty in its source.") : EndIf
EndProcedure

; What a recorded blit or resolve needs, but for the layer.
Procedure.i avkPictureOf(*w.AnvilVkImageWork, *p.AvkPicture)
  Define a.i = avkImgSlot(*w\source), b.i = avkImgSlot(*w\target), from.AnvilVkSurface, into.AnvilVkSurface, info.AnvilVkFormatInfo, kind.i = 2, format.i, k.i, high.i, scale.i = 1
  If avkSurfaceOf(*w\source, *w\sourceLevel, @from) = 0 Or avkSurfaceOf(*w\target, *w\targetLevel, @into) = 0 : ProcedureReturn 0 : EndIf
  If *w\mode = #ANVIL_VK_WORK_RESOLVE : kind = 4 : ElseIf avkImgType[a] = #VK_IMAGE_TYPE_1D : kind = 1 : EndIf
  format = avkPictureFormat(avkImgFormat[a], *w\aspect, @*p\mask) : *p\format = avkPictureFormat(avkImgFormat[b], *w\aspect, @*p\mask)
  avkBackendFormatInfo(format, @info) : *p\own = #ANVIL_VK_OWN_PICTURE | (kind << #ANVIL_VK_OWN_KIND)
  If info\flags & (#ANVIL_VK_FORMAT_SINT | #ANVIL_VK_FORMAT_UINT) : *p\own = *p\own | #ANVIL_VK_OWN_WORDS : EndIf
  If *w\shift : *p\own = *p\own | #ANVIL_VK_OWN_SMOOTH : EndIf
  high = avkImgLayers[a] : If avkImgType[a] = #VK_IMAGE_TYPE_3D : high = avkMipDimension(avkImgD[a], *w\sourceLevel) : EndIf
  If kind = 4 : high = 1 : EndIf                       ; four samples are read from one layer: the source begins there
  avkPictureSource(*p, @from, format, *w\from[2] * Bool(kind = 4), high) : *p\last = high - 1
  If *p\format = 62 Or *p\format = 68 : *p\most[0] = 1023 : *p\most[1] = 3 : EndIf              ; A2R10G10B10_UINT and A2B10G10R10_UINT
  *p\size[0] = avkMipDimension(avkImgW[a], *w\sourceLevel) : *p\size[1] = avkMipDimension(avkImgH[a], *w\sourceLevel)
  For k = 0 To 1 : *p\step[k] = *w\line[k] : *p\step[k] = *p\step[k] / *w\size[k] : *p\from[k] = *w\from[k] : *p\corner[k] = *w\to[k] : Next
  *p\width = avkMipDimension(avkImgW[b], *w\targetLevel) : *p\height = avkMipDimension(avkImgH[b], *w\targetLevel)
  *p\x = *w\to[0] : *p\y = *w\to[1] : *p\w = *w\size[0] : *p\h = *w\size[1]
  *p\target\base = into\base : *p\target\layout = into\layout : *p\target\pitch = into\pitch : *p\target\height = into\height : *p\target\shared = Bool(avkImgTiling[b] = #VK_IMAGE_TILING_LINEAR) : *p\target\bytes = avkImgMipPlan[avkMipIndex(b, *w\targetLevel)]\bytes
  ProcedureReturn into\stride
EndProcedure
Procedure.i avkPictureCheck(d.i, op.i, *bytes)
  Define p.AvkPicture
  If avkImgSlot(avkWork[op]\source) = 0 Or avkImgSlot(avkWork[op]\target) = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded blit or resolve names an image that is gone.") : EndIf
  If avkPictureOf(@avkWork[op], @p) = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded blit or resolve names an image without memory.") : EndIf
  PokeI(*bytes, avkPictureBytes(d, @p)) : If PeekI(*bytes) = 0 : ProcedureReturn avkFaultCode : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i avkFlightPicture(d.i, op.i)
  Define *w.AnvilVkImageWork = @avkWork[op], p.AvkPicture, stride.i = avkPictureOf(*w, @p), k.i, rc.i, base.i = p\target\base, per.f
  ; A layer has no depth: every slice made of it is the same.
  per = *w\line[2] : per = per / *w\size[2]
  For k = 0 To *w\size[2] - 1
    p\target\base = base + (*w\to[2] + k) * stride : p\slice = k : p\slice = (p\slice + 0.5) * per + *w\from[2]
    If avkImgType[avkImgSlot(*w\source)] <> #VK_IMAGE_TYPE_3D And avkImgType[avkImgSlot(*w\target)] = #VK_IMAGE_TYPE_3D : p\slice = *w\from[2] + 0.5 : EndIf
    If *w\mode = #ANVIL_VK_WORK_RESOLVE : p\slice = 0.5 : If k : p\source\image\base = p\source\image\base + p\source\image\layerStride : EndIf : EndIf
    avkPassMemory() : avkFlightBackendAttempted = 1 : rc = avkPictureRun(d, @p) : If rc <> #ANVIL_VK_JOB_DONE : ProcedureReturn -1 : EndIf
  Next
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure

; One resolve of a render pass, attachment from into attachment into. With *bytes
; only what memory it needs, if that is more than *bytes says.
Procedure.i avkPassAverage(d.i, op.i, from.i, into.i, aspects.i, *bytes)
  Define f.i = avkFrameOf(avkDraw[op]\framebuffer), iv.i = avkIvSlot(avkOpView(op, from)), at.AnvilVkSurface, p.AvkPicture, need.i, info.AnvilVkFormatInfo
  p\format = avkPictureFormat(avkIvFormat[iv], aspects << 1, @p\mask) : p\own = #ANVIL_VK_OWN_PICTURE | (4 << #ANVIL_VK_OWN_KIND)
  avkBackendFormatInfo(p\format, @info) : If info\flags & (#ANVIL_VK_FORMAT_SINT | #ANVIL_VK_FORMAT_UINT) : p\own = p\own | #ANVIL_VK_OWN_WORDS : EndIf      ; sample 0, not an average
  If *bytes : need = avkPictureBytes(d, @p) : If need > PeekI(*bytes) : PokeI(*bytes, need) : EndIf : ProcedureReturn need : EndIf
  avkSurfaceOf(avkIvImage[iv], avkIvBaseMip[iv], @at) : avkPictureSource(@p, @at, p\format, avkIvBaseLayer[iv] + avkPassLayerNow, 1)
  avkPassSurface(op, into, @p\target)
  p\width = avkFrames[f]\width : p\height = avkFrames[f]\height : p\x = avkDraw[op]\x : p\y = avkDraw[op]\y : p\w = avkDraw[op]\w : p\h = avkDraw[op]\h
  p\step[0] = 1.0 : p\step[1] = 1.0 : p\size[0] = p\width : p\size[1] = p\height : p\slice = 0.5
  avkPassMemory() : ProcedureReturn Bool(avkPictureRun(d, @p) = #ANVIL_VK_JOB_DONE)
EndProcedure
