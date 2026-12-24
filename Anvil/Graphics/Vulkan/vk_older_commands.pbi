; What the older path (vk_sizes.pbi) records: draws, copies and clears of images whose
; layouts are followed from command to command.
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

#ANVIL_VK_RECORDED_DRAW_BYTES = 344

Structure AnvilVkRecordedDraw Align #PB_Structure_AlignC
  next.i
  kind.i
  pipeline.i
  descriptorSet.i
  extraDescriptorSet.i[#ANVIL_VK_MAX_BOUND_SETS-1]
  firstVertex.i
  vertexCount.i
  indexBuffer.i
  indexOffset.i
  indexType.l
  baseVertex.l
  pushBytes.i
  viewportX.i
  viewportY.i
  viewportW.i
  viewportH.i
  viewportDepth.q
  scissorX.i
  scissorY.i
  scissorW.i
  scissorH.i
  vertexBuffer.i[4]
  vertexOffset.i[4]
  pushWord.l[4]
  clearValue.i         ; a clear rectangle's color as one native texel, its first eight bytes
  clearValueHigh.i     ; and the last eight of a sixteen-byte texel
  instanceCount.i
  firstInstance.i
  indirectBuffer.i
  indirectOffset.i
  queryPool.i
  queryIndex.i
  stencil.AnvilVkDynamicStencil
  biasConstantBits.l
  biasSlopeBits.l
  blendConstants01.q
  blendConstants23.q
  clearBaseLayer.l
  clearLayerCount.l
EndStructure

#ANVIL_VK_OP_COPY_IMAGE = 9
#ANVIL_VK_BUFFER_TILED_RECT_TAG = -1 ; avkOpDstOffset marker for optimal buffer uploads
#ANVIL_VK_BUFFER_TILED_MICRO_TAG = -2 ; one-utile, byte-bounded optimal buffer upload
#ANVIL_VK_BUFFER_TILED_GRID_TAG = -3 ; at most two adjacent UIF tile rows and columns
#ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG = -4 ; at most four adjacent UIF tile rows and columns

Global Dim avkRefRenderLayout.l[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]

; Completed passes share the command operation pool and the draw pool.
Structure AvkRecordedRenderPass Align #PB_Structure_AlignC
  framebuffer.i
  renderPass.i
  clearWord.i
  clearHigh.i
  loadColor.i
  depth.AnvilVkBackendDepthTarget
  colorClear.i[#ANVIL_VK_MAX_COLOR_TARGETS]
  colorClearHigh.i[#ANVIL_VK_MAX_COLOR_TARGETS]
  drawHead.i
  drawTail.i
  drawCount.i
  refCount.i
  layout.l[#ANVIL_VK_MAX_CB_REFS]
EndStructure

Global Dim avkRecordedPass.AvkRecordedRenderPass[#ANVIL_VK_HEAVY_OPS+1]

#ANVIL_VK_ALL_PUSH_WORDS = (1 << (#ANVIL_VK_PUSH_BYTES / 4)) - 1

Global Dim avkCbViewportX.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportY.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportW.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportH.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportDepth.q[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

; Slot zero is the null link. The live slots move between one
; deterministic free chain and at most one command-buffer chain. Allocation
; and append are O(1); clear validates the owned chain before splicing it back.
Global Dim avkRecordedDraw.AnvilVkRecordedDraw[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkCbDrawHead.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbDrawTail.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global avkRecordedDrawFreeHead.i = 0
Global avkRecordedDrawPoolReady.i = 0
Global Dim avkBatchLayouts.l[#ANVIL_VK_SUBRESOURCE_COUNT]

#ANVIL_VK_TRANSFER_BLIT = 0
#ANVIL_VK_TRANSFER_RESOLVE = 1
#ANVIL_VK_TRANSFER_RAW_COPY = 2

Procedure.i avkGraphicsSetSlot(c.i,setNumber.i)
  ProcedureReturn avkBoundSetSlot(c,0,setNumber)
EndProcedure

Procedure.i avkRecordedGraphicsSet(draw.i,setNumber.i)
  If setNumber=0 : ProcedureReturn avkRecordedDraw[draw]\descriptorSet : EndIf
  ProcedureReturn avkRecordedDraw[draw]\extraDescriptorSet[setNumber-1]
EndProcedure

Procedure.i avkCbRef(c.i,image.i,s.i)
  ProcedureReturn avkCbMipRef(c,image,s,0,0)
EndProcedure

Procedure.i avkCbLayerRef(c.i,image.i,s.i,layer.i)
  ProcedureReturn avkCbMipRef(c,image,s,layer,0)
EndProcedure

; Find, or add, this command buffer's reference to an image. Returns the
; reference index, or -1 when the buffer already references as many
; images as it can hold.
Procedure.i avkCbMipRef(c.i,image.i,s.i,layer.i,level.i)
  Define k.i
  k = 0
  While k < avkCbRefCount[c]
    If avkRefImage[avkRefIndex(c, k)] = image And avkRefLayer[avkRefIndex(c,k)]=layer And avkRefMip[avkRefIndex(c,k)]=level : ProcedureReturn k : EndIf
    k = k + 1
  Wend
  If avkCbRefCount[c] >= #ANVIL_VK_MAX_CB_REFS : ProcedureReturn -1 : EndIf
  k = avkCbRefCount[c]
  avkRefImage[avkRefIndex(c, k)] = image
  avkRefLayer[avkRefIndex(c,k)]=layer
  avkRefMip[avkRefIndex(c,k)]=level
  avkRefSlot[avkRefIndex(c, k)] = s
  avkRefEntry[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_ANY
  avkRefCur[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_UNKNOWN
  avkCbRefCount[c] = k + 1
  ProcedureReturn k
EndProcedure

; The layout the recording believes an image is in at this point, or the
; entry requirement it has just acquired. `claim` is the layout the caller
; asserted in the command. Returns 1 if the claim is consistent.
Procedure.i avkRefClaim(c.i, k.i, claim.i)
  Define idx.i
  idx = avkRefIndex(c, k)
  If avkRefCur[idx] = #ANVIL_VK_LAYOUT_UNKNOWN
    avkRefEntry[idx] = claim
    avkRefCur[idx] = claim
    ProcedureReturn 1
  EndIf
  If avkRefCur[idx] <> claim : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

; Two monotone row-interval streams overlap if any pair of byte intervals
; intersects. Image strides can differ, and distinct handles can alias memory.
Procedure.i avkImageRowsOverlap(a.i, aPitch.i, aBytes.i, aRows.i, b.i, bPitch.i, bBytes.i, bRows.i)
  Define ai.i = 0, bi.i = 0, ar.i, br.i
  While ai < aRows And bi < bRows
    ar = a + ai * aPitch
    br = b + bi * bPitch
    If ar < br + bBytes And br < ar + aBytes : ProcedureReturn 1 : EndIf
    If ar + aBytes <= br
      ai = ai + 1
    Else
      bi = bi + 1
    EndIf
  Wend
  ProcedureReturn 0
EndProcedure

; Build the free list once, in increasing slot order. Lazy initialisation keeps
; this include free of executable top-level setup and gives every target the
; same first allocation (slot 1) regardless of its startup path.
Procedure avkRecordedDrawPoolInit()
  Define s.i
  Define k.i
  If avkRecordedDrawPoolReady <> 0
    ProcedureReturn
  EndIf
  s = 1
  While s <= #ANVIL_VK_OLDER_DRAWS
    If s < #ANVIL_VK_OLDER_DRAWS
      avkRecordedDraw[s]\next = s + 1
    Else
      avkRecordedDraw[s]\next = 0
    EndIf
    avkRecordedDraw[s]\pipeline = 0
    avkRecordedDraw[s]\kind = #ANVIL_VK_RENDER_OP_DRAW
    avkRecordedDraw[s]\descriptorSet = 0
    avkRecordedDraw[s]\firstVertex = 0
    avkRecordedDraw[s]\vertexCount = 0
    avkRecordedDraw[s]\indexBuffer = 0
    avkRecordedDraw[s]\indexOffset = 0
    avkRecordedDraw[s]\indexType = 0
    avkRecordedDraw[s]\baseVertex = 0
    avkRecordedDraw[s]\pushBytes = 0
    k = 0
    While k < 4
      avkRecordedDraw[s]\vertexBuffer[k] = 0
      avkRecordedDraw[s]\vertexOffset[k] = 0
      avkRecordedDraw[s]\pushWord[k] = 0
      k = k + 1
    Wend
    s = s + 1
  Wend
  avkRecordedDrawFreeHead = 1
  avkRecordedDrawFreeCount = #ANVIL_VK_OLDER_DRAWS
  avkRecordedDrawPoolReady = 1
EndProcedure

; Snapshot the command buffer's current graphics bind state and append one
; non-empty draw. Returns its positive slot, zero for a zero-vertex or
; zero-instance no-op, or -1 when the aggregate pool refuses the draw. No pool or
; command-buffer field changes on either non-success path.
Procedure.i avkRecordedDrawAppend(c.i, firstVertex.i, vertexCount.i, viewportX.i, viewportY.i, viewportW.i, viewportH.i, scissorX.i, scissorY.i, scissorW.i, scissorH.i, indexBuffer.i, indexOffset.i, indexType.i, instanceCount.i, firstInstance.i, baseVertex.i, indirectBuffer.i, indirectOffset.i)
  Define s.i
  Define nextFree.i
  Define k.i
  If c < 1 Or c > #ANVIL_VK_MAX_COMMAND_BUFFERS Or vertexCount < 0 Or firstVertex < 0 Or instanceCount < 0 Or firstInstance < 0
    ProcedureReturn -1
  EndIf
  If indirectBuffer = 0 And (vertexCount = 0 Or instanceCount = 0) : ProcedureReturn 0 : EndIf
  avkRecordedDrawPoolInit()
  If avkCbDrawCount[c] < 0 Or avkCbDrawCount[c] >= #ANVIL_VK_OLDER_DRAWS
    ProcedureReturn -1
  EndIf
  If (avkCbDrawCount[c] = 0 And (avkCbDrawHead[c] <> 0 Or avkCbDrawTail[c] <> 0)) Or (avkCbDrawCount[c] > 0 And (avkCbDrawHead[c] = 0 Or avkCbDrawTail[c] = 0))
    ProcedureReturn -1
  EndIf
  s = avkRecordedDrawFreeHead
  If s < 1 Or s > #ANVIL_VK_OLDER_DRAWS Or avkRecordedDrawFreeCount < 1
    ProcedureReturn -1
  EndIf
  nextFree = avkRecordedDraw[s]\next

  ; Every field is assigned before publication into the command-buffer chain.
  ; A reused slot therefore cannot expose bytes from its earlier owner.
  avkRecordedDraw[s]\next = 0
  avkRecordedDraw[s]\kind = #ANVIL_VK_RENDER_OP_DRAW
  avkCopyStateWords(@avkCbStencil[c],@avkRecordedDraw[s]\stencil,SizeOf(AnvilVkDynamicStencil))
  avkRecordedDraw[s]\biasConstantBits=avkCbBiasConstant[c]
  avkRecordedDraw[s]\biasSlopeBits=avkCbBiasSlope[c]
  avkRecordedDraw[s]\blendConstants01=avkCbBlendConstants01[c]
  avkRecordedDraw[s]\blendConstants23=avkCbBlendConstants23[c]
  avkRecordedDraw[s]\pipeline = avkCbPipe[c]
  avkRecordedDraw[s]\descriptorSet = avkCbDescSet[c]
  For k=1 To #ANVIL_VK_MAX_BOUND_SETS-1
    avkRecordedDraw[s]\extraDescriptorSet[k-1]=avkCbDescSet[avkGraphicsSetSlot(c,k)]
  Next
  avkRecordedDraw[s]\firstVertex = firstVertex
  avkRecordedDraw[s]\vertexCount = vertexCount
  avkRecordedDraw[s]\instanceCount = instanceCount
  avkRecordedDraw[s]\firstInstance = firstInstance
  avkRecordedDraw[s]\indexBuffer = indexBuffer
  avkRecordedDraw[s]\indexOffset = indexOffset
  avkRecordedDraw[s]\indexType = indexType
  avkRecordedDraw[s]\baseVertex = baseVertex
  avkRecordedDraw[s]\indirectBuffer = indirectBuffer
  avkRecordedDraw[s]\indirectOffset = indirectOffset
  avkRecordedDraw[s]\queryPool = avkCbQueryPool[c] : avkRecordedDraw[s]\queryIndex = avkCbQueryIndex[c]
  avkRecordedDraw[s]\pushBytes = 0
  If avkCbPushMask[c] = #ANVIL_VK_ALL_PUSH_WORDS
    avkRecordedDraw[s]\pushBytes = #ANVIL_VK_PUSH_BYTES
  EndIf
  avkRecordedDraw[s]\viewportX = viewportX
  avkRecordedDraw[s]\viewportY = viewportY
  avkRecordedDraw[s]\viewportW = viewportW
  avkRecordedDraw[s]\viewportH = viewportH
  avkRecordedDraw[s]\viewportDepth = #ANVIL_VK_VIEWPORT_DEPTH_DEFAULT
  avkRecordedDraw[s]\scissorX = scissorX
  avkRecordedDraw[s]\scissorY = scissorY
  avkRecordedDraw[s]\scissorW = scissorW
  avkRecordedDraw[s]\scissorH = scissorH
  Define pipe.i=avkPipeSlot(avkCbPipe[c]), bindings.i=#ANVIL_VK_MAX_BINDINGS, source.i
  If pipe : bindings=AnvilVkPipelineBindingCount(pipe) : EndIf
  For k=0 To #ANVIL_VK_MAX_BINDINGS-1
    If k<bindings
      source=c*#ANVIL_VK_VERTEX_BINDING_SLOTS+avkPipePublicBinding(pipe,k)
      avkRecordedDraw[s]\vertexBuffer[k]=avkCbVtxBuf[source]
      avkRecordedDraw[s]\vertexOffset[k]=avkCbVtxOffset[source]
    Else
      avkRecordedDraw[s]\vertexBuffer[k]=0
      avkRecordedDraw[s]\vertexOffset[k]=0
    EndIf
  Next
  For k=0 To 3
    avkRecordedDraw[s]\pushWord[k]=avkCbPushWord[c*#ANVIL_VK_PUSH_WORDS+k] & $FFFFFFFF
  Next

  avkRecordedDrawFreeHead = nextFree
  avkRecordedDrawFreeCount = avkRecordedDrawFreeCount - 1
  If avkCbDrawCount[c] = 0
    avkCbDrawHead[c] = s
  Else
    avkRecordedDraw[avkCbDrawTail[c]]\next = s
  EndIf
  avkCbDrawTail[c] = s
  avkCbDrawCount[c] = avkCbDrawCount[c] + 1
  ProcedureReturn s
EndProcedure

; Append an already-validated attachment rectangle with its recorded target
; and clear values. It owns no pipeline or descriptor state.
Procedure.i avkRecordedClearRectAppend(c.i, kind.i, x.i, y.i, w.i, h.i, clearValue.i, aspects.i, stencil.i, colorAttachment.i)
  Define s.i, nextFree.i, k.i
  If c < 1 Or c > #ANVIL_VK_MAX_COMMAND_BUFFERS Or x < 0 Or y < 0 Or w < 1 Or h < 1
    ProcedureReturn -1
  EndIf
  avkRecordedDrawPoolInit()
  If avkCbDrawCount[c] < 0 Or avkCbDrawCount[c] >= #ANVIL_VK_OLDER_DRAWS
    ProcedureReturn -1
  EndIf
  If (avkCbDrawCount[c] = 0 And (avkCbDrawHead[c] <> 0 Or avkCbDrawTail[c] <> 0)) Or (avkCbDrawCount[c] > 0 And (avkCbDrawHead[c] = 0 Or avkCbDrawTail[c] = 0))
    ProcedureReturn -1
  EndIf
  s = avkRecordedDrawFreeHead
  If s < 1 Or s > #ANVIL_VK_OLDER_DRAWS Or avkRecordedDrawFreeCount < 1
    ProcedureReturn -1
  EndIf
  nextFree = avkRecordedDraw[s]\next
  avkRecordedDraw[s]\next = 0
  avkRecordedDraw[s]\kind = kind
  avkRecordedDraw[s]\clearBaseLayer=0 : avkRecordedDraw[s]\clearLayerCount=1
  avkRecordedDraw[s]\indirectBuffer = 0 : avkRecordedDraw[s]\indirectOffset = 0
  avkRecordedDraw[s]\pipeline = 0 : avkRecordedDraw[s]\descriptorSet = 0
  avkRecordedDraw[s]\firstVertex = 0 : avkRecordedDraw[s]\vertexCount = 0
  avkRecordedDraw[s]\instanceCount = 0 : avkRecordedDraw[s]\firstInstance = 0 : avkRecordedDraw[s]\baseVertex = 0
  avkRecordedDraw[s]\indexBuffer = 0 : avkRecordedDraw[s]\indexOffset = 0 : avkRecordedDraw[s]\indexType = 0
  avkRecordedDraw[s]\pushBytes = 0
  avkRecordedDraw[s]\viewportX = x : avkRecordedDraw[s]\viewportY = y
  avkRecordedDraw[s]\viewportW = w : avkRecordedDraw[s]\viewportH = h
  avkRecordedDraw[s]\scissorX = 0 : avkRecordedDraw[s]\scissorY = 0
  avkRecordedDraw[s]\scissorW = 0 : avkRecordedDraw[s]\scissorH = 0
  k = 0
  While k < 4
    avkRecordedDraw[s]\vertexBuffer[k] = 0 : avkRecordedDraw[s]\vertexOffset[k] = 0
    avkRecordedDraw[s]\pushWord[k] = 0
    k = k + 1
  Wend
  avkRecordedDraw[s]\pushWord[0] = clearValue & $FFFFFFFF : avkRecordedDraw[s]\clearValue = clearValue : avkRecordedDraw[s]\clearValueHigh = 0
  avkRecordedDraw[s]\pushWord[1] = aspects : avkRecordedDraw[s]\pushWord[2] = stencil & 255
  avkRecordedDraw[s]\pushWord[3] = colorAttachment
  avkRecordedDrawFreeHead = nextFree
  avkRecordedDrawFreeCount = avkRecordedDrawFreeCount - 1
  If avkCbDrawCount[c] = 0
    avkCbDrawHead[c] = s
  Else
    avkRecordedDraw[avkCbDrawTail[c]]\next = s
  EndIf
  avkCbDrawTail[c] = s
  avkCbDrawCount[c] = avkCbDrawCount[c] + 1
  ProcedureReturn s
EndProcedure

; Validate the complete owned chain before changing either owner. Only after
; head, tail, length and terminal link agree is the chain spliced back onto the
; free list. A corrupt chain is therefore refused without a partial return.
Procedure.i avkRecordedDrawRelease(c.i)
  Define count.i
  Define seen.i
  Define s.i
  Define n.i
  If c < 1 Or c > #ANVIL_VK_MAX_COMMAND_BUFFERS : ProcedureReturn 0 : EndIf
  avkRecordedDrawPoolInit()
  count = avkCbDrawCount[c]
  If count = 0
    If avkCbDrawHead[c] <> 0 Or avkCbDrawTail[c] <> 0 : ProcedureReturn 0 : EndIf
    ProcedureReturn 1
  EndIf
  If count < 1 Or count > #ANVIL_VK_OLDER_DRAWS
    ProcedureReturn 0
  EndIf
  If avkCbDrawHead[c] < 1 Or avkCbDrawHead[c] > #ANVIL_VK_OLDER_DRAWS Or avkCbDrawTail[c] < 1 Or avkCbDrawTail[c] > #ANVIL_VK_OLDER_DRAWS
    ProcedureReturn 0
  EndIf
  s = avkCbDrawHead[c]
  seen = 0
  While seen < count
    If s < 1 Or s > #ANVIL_VK_OLDER_DRAWS : ProcedureReturn 0 : EndIf
    n = avkRecordedDraw[s]\next
    seen = seen + 1
    If seen = count
      If s <> avkCbDrawTail[c] Or n <> 0 : ProcedureReturn 0 : EndIf
    Else
      If n < 1 Or n > #ANVIL_VK_OLDER_DRAWS : ProcedureReturn 0 : EndIf
    EndIf
    s = n
  Wend
  If avkRecordedDrawFreeCount < 0 Or avkRecordedDrawFreeCount > (#ANVIL_VK_OLDER_DRAWS - count)
    ProcedureReturn 0
  EndIf

  avkRecordedDraw[avkCbDrawTail[c]]\next = avkRecordedDrawFreeHead
  avkRecordedDrawFreeHead = avkCbDrawHead[c]
  avkRecordedDrawFreeCount = avkRecordedDrawFreeCount + count
  avkCbDrawHead[c] = 0
  avkCbDrawTail[c] = 0
  avkCbDrawCount[c] = 0
  ProcedureReturn 1
EndProcedure

Procedure.i avkQueueMipLayout(s.i,layer.i,level.i)
  s=avkSubresourceIndex(s,layer,level)
  If avkBatchChecking : ProcedureReturn avkBatchLayouts[s] : EndIf
  ProcedureReturn avkImgLayout[s]
EndProcedure

Procedure.i avkRefIndex(c.i, k.i)
  ProcedureReturn ((c - 1) * #ANVIL_VK_MAX_CB_REFS) + k
EndProcedure

Procedure avkCaptureRenderLayouts(c.i)
  Define k.i, idx.i
  avkCbRenderRefCount[c]=avkCbRefCount[c]
  For k=0 To avkCbRenderRefCount[c]-1
    idx=avkRefIndex(c,k)
    avkRefRenderLayout[idx]=avkRefCur[idx]
  Next
EndProcedure

Procedure.i avkRenderMipLayout(c.i,img.i,layer.i,level.i,renderOp.i)
  Define k.i, idx.i, count.i, layout.i
  If c<>0
    If renderOp
      count=avkRecordedPass[renderOp]\refCount
    Else
      count=avkCbRenderRefCount[c]
    EndIf
    For k=0 To count-1
      idx=avkRefIndex(c,k)
      If avkRefSlot[idx]=img And avkRefLayer[idx]=layer And avkRefMip[idx]=level
        If renderOp
          layout=avkRecordedPass[renderOp]\layout[k]
        Else
          layout=avkRefRenderLayout[idx]
        EndIf
        If layout<>#ANVIL_VK_LAYOUT_UNKNOWN : ProcedureReturn layout : EndIf
        Break
      EndIf
    Next
  EndIf
  ProcedureReturn avkQueueMipLayout(img,layer,level)
EndProcedure

; A complete bounded VkImageCopy array is validated before recording.
; Linear rectangles use guarded DMA; whole-image optimal transfers use TFU
; for tiled destinations. Partial linear-to-optimal and optimal-to-linear
; rectangles use guarded 2D DMA.
; The stream is preflighted before submission writes any image byte.
Procedure.i avkRefAddress(index.i)
  ProcedureReturn avkImageSubresourceAddress(avkRefImage[index],avkRefLayer[index],avkRefMip[index])
EndProcedure

Procedure AnvilVkCmdCopyBufferToImage(commandBuffer.i, srcBuffer.i, dstImage.i, dstImageLayout.i, regionCount.i, *regions.VkBufferImageCopy)
  Define c.i
  Define d.i
  Define s.i
  Define k.i
  Define o.i
  Define sourceBytes.i
  Define sourcePitch.i
  Define bufferPitch.i
  Define rows.i
  Define copyAlign.i
  Define i.i, j.i, freeOps.i, group.i, sourceBase.i, destinationBase.i
  Define sourceBufferBytes.i, sourceBufferBase.i
  Define priorSource.i, priorDestination.i, priorBytes.i, priorPitch.i
  Define partialOptimal.i, tailOptimal.i, microOptimal.i, gridOptimal.i
  Define priorPartialOp.i, tileCount.i, tailCols.i, gridCols.i, gridRows.i, firstCols.i, lastCols.i, gridWide.i
  Define gridCopy.AnvilVkBackendLinearTiledRectCopy
  Define *r.VkBufferImageCopy, *prior.VkBufferImageCopy
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyBufferToImage was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage was called inside a render pass (Anvil code -20004, transfer inside render pass); end the render pass before recording this transfer.")
    ProcedureReturn
  EndIf
  If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS Or *regions = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires a bounded non-null region array (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  s=avkImgSlot(dstImage)
  If avkImgLevels[s]>1 Or avkTiledTransferBytes(avkImgFormat[s])
    avkRecordMipTransfer(c,#ANVIL_VK_MIP_UPLOAD,0,0,dstImage,dstImageLayout,srcBuffer,regionCount,*regions) : ProcedureReturn
  EndIf
  If avkPackedDepthFormat(avkImgFormat[s])
    avkPackedRecordCopy(c,#ANVIL_VK_PACKED_UPLOAD,0,0,dstImage,dstImageLayout,srcBuffer,regionCount,*regions) : ProcedureReturn
  EndIf
  o = avkCbOpHead[c]
  While o <> 0
    If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE And (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG)
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage keeps a micro or grid upload in its own command buffer (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    o = avkOpNext[o]
  Wend
  freeOps = avkOpRoom(#ANVIL_VK_OP_COPY_IMAGE)
  If freeOps < regionCount
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyBufferToImage cannot retain every region in the shared command pool (VkResult -1); reset unused command buffers.")
    ProcedureReturn
  EndIf
  s = avkImgSlot(dstImage)
  If s And avkImgSamples[s]<>#VK_SAMPLE_COUNT_1_BIT
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Buffer-image copies require a single-sample image.") : ProcedureReturn
  EndIf
  If s = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdCopyBufferToImage was given a destination VkImage handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is invalid.")
    ProcedureReturn
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If avkImgDev[s] <> d
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdCopyBufferToImage was given a destination image owned by a different device (Anvil code -20003, wrong parent); source, destination and command buffer must share one VkDevice.")
    ProcedureReturn
  EndIf
  If avkImgBound[s] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage was given a destination image with no memory bound (Anvil code -20004, image not bound); call vkBindImageMemory first.")
    ProcedureReturn
  EndIf
  If (avkImageStorageTiling(s) <> #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(s) <> #VK_IMAGE_TILING_LINEAR) Or (avkImgUsage[s] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires a linear or optimal BGRA8 destination with TRANSFER_DST usage (Anvil code -20001, wrong destination contract); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(s) = #VK_IMAGE_TILING_LINEAR And (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage requires a backend that executes linear-image uploads (Anvil code -20005, unsupported transfer); choose a device with linear transfer support.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(s) = #VK_IMAGE_TILING_OPTIMAL And regionCount <> 1
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage supports one optimal-image region per call (Anvil code -20005); no region array was recorded.")
    ProcedureReturn
  EndIf
  If dstImageLayout <> #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL And dstImageLayout <> #VK_IMAGE_LAYOUT_GENERAL
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires TRANSFER_DST_OPTIMAL or GENERAL layout (Anvil code -20001, wrong copy layout); transition the image before copying.")
    ProcedureReturn
  EndIf
  copyAlign = avkImageCopyAlignment(s)
  If copyAlign < 1 Or (copyAlign & (copyAlign - 1)) <> 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage could not obtain a power-of-two source-alignment contract from the active backend (Anvil code -20005, incomplete copy backend); no transfer was recorded.")
    ProcedureReturn
  EndIf
  For i = 0 To regionCount - 1
  *r = *regions + i * SizeOf(VkBufferImageCopy)
  If (*r\bufferOffset % copyAlign) <> 0 Or *r\bufferOffset < 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires a non-negative bufferOffset aligned to the active backend's image-copy source requirement (Anvil code -20001, misaligned buffer offset); query and obey the target's published transfer contract.")
    ProcedureReturn
  EndIf
  If *r\imageSubresource\aspectMask <> avkImageAspect(avkImgFormat[s]) Or *r\imageSubresource\mipLevel <> 0 Or (*r\imageSubresource\baseArrayLayer & $FFFFFFFF) >= avkImgLayers[s] Or *r\imageSubresource\layerCount <> 1
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage was given a subresource other than the expected aspect, mip zero and one existing layer (Anvil code -20005, unsupported subresource); the subresource must select an existing image layer.")
    ProcedureReturn
  EndIf
  If *r\imageOffset\x < 0 Or *r\imageOffset\y < 0 Or *r\imageOffset\z <> 0 Or *r\imageExtent\width < 1 Or *r\imageExtent\height < 1 Or *r\imageExtent\depth <> 1
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires a positive two-dimensional region with non-negative XY offsets and zero Z offset (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If *r\imageOffset\x > avkImgW[s] - *r\imageExtent\width Or *r\imageOffset\y > avkImgH[s] - *r\imageExtent\height
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires the complete rectangle to fit its destination image (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If (*r\bufferRowLength <> 0 And *r\bufferRowLength < *r\imageExtent\width) Or (*r\bufferImageHeight <> 0 And *r\bufferImageHeight < *r\imageExtent\height)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires an explicit bufferRowLength and bufferImageHeight to cover the copied rectangle (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If *r\bufferRowLength > 536870911
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage bufferRowLength cannot be represented as a signed byte pitch (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(s) = #VK_IMAGE_TILING_OPTIMAL And (*r\imageOffset\x <> 0 Or *r\imageOffset\y <> 0 Or *r\imageExtent\width <> avkImgW[s] Or *r\imageExtent\height <> avkImgH[s])
    partialOptimal = 1
    gridCols = (*r\imageOffset\x + *r\imageExtent\width - 1) / 4 - *r\imageOffset\x / 4 + 1
    gridRows = (*r\imageOffset\y + *r\imageExtent\height - 1) / 4 - *r\imageOffset\y / 4 + 1
    gridOptimal = Bool(gridCols <= 4 And gridRows <= 4 And gridCols * gridRows >= 2 And ((*r\imageOffset\x % 4) <> 0 Or (*r\imageOffset\y % 4) <> 0 Or ((*r\imageExtent\width % 4) <> 0 And *r\imageOffset\x <> avkImgW[s] - *r\imageExtent\width) Or ((*r\imageExtent\height % 4) <> 0 And *r\imageOffset\y <> avkImgH[s] - *r\imageExtent\height)))
    gridWide = Bool(gridOptimal <> 0 And (gridCols > 2 Or gridRows > 2))
    If *r\imageExtent\width <= 4 And *r\imageExtent\height <= 4 And (*r\imageOffset\x % 4) + *r\imageExtent\width <= 4 And (*r\imageOffset\y % 4) + *r\imageExtent\height <= 4 And ((*r\imageOffset\x % 4) <> 0 Or (*r\imageOffset\y % 4) <> 0 Or ((*r\imageExtent\width % 4) <> 0 And *r\imageOffset\x <> avkImgW[s] - *r\imageExtent\width) Or ((*r\imageExtent\height % 4) <> 0 And *r\imageOffset\y <> avkImgH[s] - *r\imageExtent\height))
      microOptimal = 1
      gridOptimal = 0
      If (avkBackendCaps() & (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_MICRO_COPY)) <> (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_MICRO_COPY)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage one-utile micro upload requires the dedicated backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    ElseIf gridOptimal <> 0
      If gridWide <> 0 And (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TO_TILED_GRID_4X4_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage extended UIF grid upload requires its dedicated guarded-DMA backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If gridWide = 0 And (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TO_TILED_GRID_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage interior UIF grid upload requires its dedicated guarded-DMA backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If (avkBackendCaps() & (#ANVIL_VK_CAP_BUFFER_TRANSFER | #ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY)) <> (#ANVIL_VK_CAP_BUFFER_TRANSFER | #ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage interior UIF grid upload requires its dedicated guarded-DMA backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    ElseIf (*r\imageExtent\width % 4) <> 0 Or (*r\imageExtent\height % 4) <> 0
      tailOptimal = 1
      If (avkBackendCaps() & (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_TAIL_COPY)) <> (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_TAIL_COPY)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage edge-tail optimal upload requires a backend that executes short UIF tiles (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    ElseIf (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY) = 0
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage partial optimal upload requires a buffer-to-tiled backend (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    o = avkCbOpHead[c]
    While o <> 0
      If (microOptimal <> 0 Or gridOptimal <> 0) And avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage keeps a micro upload in its own command buffer (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE And (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_RECT_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG)
        If microOptimal <> 0 Or gridOptimal <> 0 Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
          avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage keeps a micro upload in its own command buffer (Anvil code -20005); nothing was recorded.")
          ProcedureReturn
        EndIf
        If priorPartialOp <> 0
          avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage supports at most two partial optimal uploads per command buffer (Anvil code -20005); nothing was recorded.")
          ProcedureReturn
        EndIf
        priorPartialOp = o
      EndIf
      o = avkOpNext[o]
    Wend
    If (microOptimal = 0 And gridOptimal = 0 And ((*r\imageOffset\x % 4) <> 0 Or (*r\imageOffset\y % 4) <> 0)) Or ((*r\imageExtent\width - 1) / 4 + 1) > #ANVIL_VK_TILED_RECT_MAX_UTILES Or ((*r\imageExtent\height - 1) / 4 + 1) > #ANVIL_VK_TILED_RECT_MAX_UTILES
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage partial optimal upload requires aligned XY, short extents only at image edges, and at most 256 tiles (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    If (microOptimal = 0 And gridOptimal = 0 And tailOptimal <> 0 And (*r\imageExtent\width % 4) <> 0 And *r\imageOffset\x <> avkImgW[s] - *r\imageExtent\width) Or (microOptimal = 0 And gridOptimal = 0 And tailOptimal <> 0 And (*r\imageExtent\height % 4) <> 0 And *r\imageOffset\y <> avkImgH[s] - *r\imageExtent\height)
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage short partial optimal dimensions must reach the corresponding image edge (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    tileCount = ((*r\imageExtent\width - 1) / 4 + 1) * ((*r\imageExtent\height - 1) / 4 + 1)
    If gridOptimal <> 0 : tileCount = gridCols * gridRows : EndIf
    If tileCount > #ANVIL_VK_TILED_RECT_MAX_UTILES
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage partial optimal upload exceeds 256 tiles (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    If priorPartialOp <> 0
      If avkRefImage[avkRefIndex(c, avkOpRef[priorPartialOp])] <> dstImage
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage orders two partial optimal uploads only to the same destination image (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If tileCount + ((avkOpSourcePitch[priorPartialOp] - 4) / 16 + 1) * ((avkOpRows[priorPartialOp] - 1) / 4 + 1) > #ANVIL_VK_TILED_RECT_MAX_UTILES
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage ordered partial uploads exceed 256 tiles in total (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If *r\imageOffset\x < avkOpImageX[priorPartialOp] + avkOpSourcePitch[priorPartialOp] / 4 And avkOpImageX[priorPartialOp] < *r\imageOffset\x + *r\imageExtent\width And *r\imageOffset\y < avkOpImageY[priorPartialOp] + avkOpRows[priorPartialOp] And avkOpImageY[priorPartialOp] < *r\imageOffset\y + *r\imageExtent\height
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage ordered partial destination rectangles overlap (Anvil code -20001); nothing was recorded.")
        ProcedureReturn
      EndIf
    EndIf
  EndIf
  sourcePitch = *r\imageExtent\width * avkImageTexelBytes(avkImgFormat[s])
  rows = *r\imageExtent\height
  bufferPitch = sourcePitch
  If *r\bufferRowLength <> 0 : bufferPitch = *r\bufferRowLength * avkImageTexelBytes(avkImgFormat[s]) : EndIf
  sourceBytes = (rows - 1) * bufferPitch + sourcePitch
  If sourcePitch < 1 Or bufferPitch < sourcePitch Or sourceBytes < sourcePitch
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage computed a wrapped source span (Anvil code -20001, invalid extent); nothing was recorded.")
    ProcedureReturn
  EndIf
  tailCols = 4
  If (*r\imageExtent\width % 4) <> 0 : tailCols = *r\imageExtent\width % 4 : EndIf
  If microOptimal <> 0 : tailCols = *r\imageExtent\width : EndIf
  If gridOptimal <> 0
    firstCols = 4 - (*r\imageOffset\x % 4)
    If firstCols > *r\imageExtent\width : firstCols = *r\imageExtent\width : EndIf
    tailCols = firstCols
    If gridCols > 1
      lastCols = (*r\imageOffset\x + *r\imageExtent\width - 1) % 4 + 1
      If lastCols < tailCols : tailCols = lastCols : EndIf
    EndIf
  EndIf
  If partialOptimal <> 0 And bufferPitch - tailCols * 4 > 32767
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage partial optimal upload exceeds the backend DMA source stride (Anvil code -20005); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(s) = #VK_IMAGE_TILING_LINEAR And (sourcePitch > avkImgPitch[s] Or *r\imageOffset\y * avkImgPitch[s] + *r\imageOffset\x * avkImageTexelBytes(avkImgFormat[s]) + (*r\imageExtent\height - 1) * avkImgPitch[s] + sourcePitch > avkImgLayerBytes[s])
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage found a linear image pitch or allocation too short for the requested rows (Anvil code -20004); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCopyBufferResolve(srcBuffer, d, *r\bufferOffset, sourceBytes, @sourceBase, copyAlign) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage could not resolve a live, bound VK_BUFFER_USAGE_TRANSFER_SRC_BIT buffer covering the complete source region (Anvil code -20004, invalid source buffer); bind sufficient memory and keep the buffer live.")
    ProcedureReturn
  EndIf
  If partialOptimal <> 0
    destinationBase = AnvilVkImageAddress(dstImage)+*r\imageSubresource\baseArrayLayer*avkImgLayerStride[s]
    sourceBufferBytes = AnvilVkBufferSize(srcBuffer)
    sourceBufferBase = AnvilVkBufferAddress(srcBuffer)
    If sourceBufferBytes < 1 Or sourceBufferBase = 0 Or avkImageRowsOverlap(sourceBufferBase, sourceBufferBytes, sourceBufferBytes, 1, destinationBase, avkImgLayerBytes[s], avkImgLayerBytes[s], 1) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage partial source buffer and optimal destination allocations overlap (Anvil code -20001); nothing was recorded.")
      ProcedureReturn
    EndIf
    If priorPartialOp <> 0
      priorBytes = avkOpSourceBytes[priorPartialOp]
      If avkCopyBufferResolve(avkOpBuffer[priorPartialOp], d, avkOpBufferOffset[priorPartialOp], priorBytes, @priorSource, copyAlign) = 0
        avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage lost the earlier partial upload source (Anvil code -20004); nothing was recorded.")
        ProcedureReturn
      EndIf
      If avkImageRowsOverlap(sourceBase, sourceBytes, sourceBytes, 1, priorSource, priorBytes, priorBytes, 1) <> 0
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage ordered partial source spans overlap (Anvil code -20001); nothing was recorded.")
        ProcedureReturn
      EndIf
    EndIf
    If gridOptimal <> 0
      gridCopy\windowBase = avkHeapBase : gridCopy\windowBytes = avkHeapBytes
      gridCopy\sourceBase = sourceBase : gridCopy\sourceBytes = sourceBytes : gridCopy\sourcePitch = bufferPitch
      gridCopy\sourceViewWidth = *r\imageExtent\width : gridCopy\sourceViewHeight = *r\imageExtent\height
      gridCopy\destinationBase = destinationBase : gridCopy\destinationBytes = avkImgLayerBytes[s]
      gridCopy\width = avkImgW[s] : gridCopy\height = avkImgH[s]
      gridCopy\destinationLayout = avkImgBackendLayout[s]
      gridCopy\paddedWidth = avkImgPaddedW[s] : gridCopy\paddedHeight = avkImgPaddedH[s]
      gridCopy\sourceX = 0 : gridCopy\sourceY = 0
      gridCopy\destinationX = *r\imageOffset\x : gridCopy\destinationY = *r\imageOffset\y
      gridCopy\regionWidth = *r\imageExtent\width : gridCopy\regionHeight = *r\imageExtent\height
      If avkBackendLinearTiledGridCopyValidate(@gridCopy) <> 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBufferToImage grid upload failed per-tile DMA preflight (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    EndIf
  EndIf
  If avkImageStorageTiling(s) = #VK_IMAGE_TILING_LINEAR
    destinationBase = AnvilVkImageAddress(dstImage)+*r\imageSubresource\baseArrayLayer*avkImgLayerStride[s] + *r\imageOffset\y * avkImgPitch[s] + *r\imageOffset\x * avkImageTexelBytes(avkImgFormat[s])
    If avkImageRowsOverlap(sourceBase, bufferPitch, sourcePitch, rows, destinationBase, avkImgPitch[s], sourcePitch, rows) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage source and destination memory overlap (Anvil code -20001); no array region was recorded.")
      ProcedureReturn
    EndIf
    For j = 0 To i - 1
      *prior = *regions + j * SizeOf(VkBufferImageCopy)
      priorBytes = *prior\imageExtent\width * avkImageTexelBytes(avkImgFormat[s])
      priorPitch = priorBytes
      If *prior\bufferRowLength <> 0 : priorPitch = *prior\bufferRowLength * avkImageTexelBytes(avkImgFormat[s]) : EndIf
      If avkCopyBufferResolve(srcBuffer, d, *prior\bufferOffset, (*prior\imageExtent\height - 1) * priorPitch + priorBytes, @priorSource, copyAlign) = 0
        avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage lost an earlier source while validating the array (Anvil code -20004); nothing was recorded.")
        ProcedureReturn
      EndIf
      priorDestination = AnvilVkImageAddress(dstImage)+*prior\imageSubresource\baseArrayLayer*avkImgLayerStride[s] + *prior\imageOffset\y * avkImgPitch[s] + *prior\imageOffset\x * avkImageTexelBytes(avkImgFormat[s])
      If avkImageRowsOverlap(sourceBase, bufferPitch, sourcePitch, rows, priorDestination, avkImgPitch[s], priorBytes, *prior\imageExtent\height) <> 0 Or avkImageRowsOverlap(priorSource, priorPitch, priorBytes, *prior\imageExtent\height, destinationBase, avkImgPitch[s], sourcePitch, rows) <> 0 Or avkImageRowsOverlap(destinationBase, avkImgPitch[s], sourcePitch, rows, priorDestination, avkImgPitch[s], priorBytes, *prior\imageExtent\height) <> 0
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage regions overlap source and destination memory or two destinations (Anvil code -20001); no array region was recorded.")
        ProcedureReturn
      EndIf
    Next
  EndIf
  Next
  group = 0
  For i = 0 To regionCount - 1
    *r = *regions + i * SizeOf(VkBufferImageCopy)
    k = avkCbLayerRef(c,dstImage,s,*r\imageSubresource\baseArrayLayer)
    If k < 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyBufferToImage exceeded this command buffer's retained-image capacity (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); split the work across command buffers.")
      ProcedureReturn
    EndIf
    If avkRefClaim(c, k, dstImageLayout) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBufferToImage claims a destination layout that earlier commands in this recording did not leave (Anvil code -20004, layout mismatch); record the transfer-destination barrier first.")
      ProcedureReturn
    EndIf
    o = avkOpAppend(c, #ANVIL_VK_OP_COPY_BUFFER_IMAGE)
    If o = 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool ran out of recorded-command storage while recording vkCmdCopyBufferToImage (VkResult -1); reset the invalid command buffer.")
      ProcedureReturn
    EndIf
    If group = 0 : group = o : EndIf
    avkOpCopyGroup[o] = group
    avkOpRef[o] = k
    avkOpOldLayout[o] = dstImageLayout
    avkOpNewLayout[o] = dstImageLayout
    avkOpBuffer[o] = srcBuffer
    avkOpBufferOffset[o] = *r\bufferOffset
    If avkImageStorageTiling(s) = #VK_IMAGE_TILING_LINEAR
      avkOpDstOffset[o] = *r\imageOffset\y * avkImgPitch[s] + *r\imageOffset\x * avkImageTexelBytes(avkImgFormat[s])
    ElseIf partialOptimal <> 0
      avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_RECT_TAG
      If microOptimal <> 0 : avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG : EndIf
      If gridOptimal <> 0 : avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG : EndIf
      If gridWide <> 0 : avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG : EndIf
      avkOpImageX[o] = *r\imageOffset\x : avkOpImageY[o] = *r\imageOffset\y
    EndIf
    avkOpSourcePitch[o] = *r\imageExtent\width * avkImageTexelBytes(avkImgFormat[s])
    avkOpBufferPitch[o] = avkOpSourcePitch[o]
    If *r\bufferRowLength <> 0 : avkOpBufferPitch[o] = *r\bufferRowLength * avkImageTexelBytes(avkImgFormat[s]) : EndIf
    avkOpRows[o] = *r\imageExtent\height
    avkOpSourceBytes[o] = (avkOpRows[o] - 1) * avkOpBufferPitch[o] + avkOpSourcePitch[o]
  Next
EndProcedure

Procedure avkBlitImageResolve(index.i,*out.AnvilVkBlitImage)
  Protected s.i=avkRefSlot[index],mip.i=avkRefMip[index]
  Protected *plan.AnvilVkBackendImagePlan=@avkImgMipPlan[avkMipIndex(s,mip)]
  *out\base=avkRefAddress(index) : *out\bytes=*plan\bytes
  *out\samples=avkImgSamples[s] : *out\mip=mip
  *out\width=avkMipDimension(avkImgW[s],mip) : *out\height=avkMipDimension(avkImgH[s],mip)
  *out\pitch=*plan\rowPitch : *out\backendLayout=*plan\backendLayout : *out\paddedHeight=*plan\paddedHeight
  If mip
    *out\textureBase=avkImageSubresourceAddress(avkRefImage[index],avkRefLayer[index],0)
    *out\textureWidth=avkImgW[s] : *out\textureHeight=avkImgH[s]
  EndIf
  *out\tiling=avkImageStorageTiling(s) : *out\format=avkImageStorageFormat(avkImgFormat[s])
EndProcedure

Procedure.i avkBlitBoxValid(*sub.VkImageSubresourceLayers,*start.VkOffset3D,*stop.VkOffset3D,s.i)
  Define mip.i=avkU32(@*sub\mipLevel), w.i,h.i
  If *sub\aspectMask=0 Or (*sub\aspectMask & (~avkImageAspect(avkImgFormat[s]))) : ProcedureReturn 0 : EndIf
  If mip>=avkImgLevels[s] Or (*sub\baseArrayLayer & $FFFFFFFF)>=avkImgLayers[s] Or *sub\layerCount<1 Or *sub\layerCount>avkImgLayers[s]-*sub\baseArrayLayer : ProcedureReturn 0 : EndIf
  If *start\z<>0 Or *stop\z<>1 : ProcedureReturn 0 : EndIf
  w=avkMipDimension(avkImgW[s],mip) : h=avkMipDimension(avkImgH[s],mip)
  If *start\x<0 Or *start\x>w Or *stop\x<0 Or *stop\x>w : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(*start\y>=0 And *start\y<=h And *stop\y>=0 And *stop\y<=h)
EndProcedure

Procedure avkRecordImageBlit(commandBuffer.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,count.i,*regions.VkImageBlit,filter.i,transferMode.i)
  Protected c.i=avkCmdSlot(commandBuffer),src.i,dst.i,i.i,k.i,o.i,freeOps.i,srcRef.i,dstRef.i
  Protected layer.i
  Protected *r.VkImageBlit
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdBlitImage requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING Or avkCbRpActive[c]
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"vkCmdBlitImage requires a transfer recording outside a render pass.") : ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_IMAGE_BLIT)=0
    avkCbFail(c,#VK_ERROR_FEATURE_NOT_PRESENT,"The active backend cannot blit images.") : ProcedureReturn
  EndIf
  If count<1 Or count>#ANVIL_VK_MAX_OPS Or *regions=0 Or (filter<>#VK_FILTER_NEAREST And filter<>#VK_FILTER_LINEAR)
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Invalid blit region array or filter.") : ProcedureReturn
  EndIf
  src=avkImgSlot(srcImage) : dst=avkImgSlot(dstImage)
  If src=0 Or dst=0 Or avkImgDev[src]<>avkPoolDev[avkCmdPool[c]] Or avkImgDev[dst]<>avkImgDev[src] Or avkImgBound[src]=0 Or avkImgBound[dst]=0
    avkCbFail(c,#ANVIL_VK_ERR_HANDLE,"The blit needs bound images on the recording device.") : ProcedureReturn
  EndIf
  If transferMode=#ANVIL_VK_TRANSFER_BLIT And (avkImgSamples[src]<>#VK_SAMPLE_COUNT_1_BIT Or avkImgSamples[dst]<>#VK_SAMPLE_COUNT_1_BIT)
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdBlitImage requires single-sample images.") : ProcedureReturn
  EndIf
  If (avkImgUsage[src] & #VK_IMAGE_USAGE_TRANSFER_SRC_BIT)=0 Or (avkImgUsage[dst] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT)=0 Or (srcLayout<>#VK_IMAGE_LAYOUT_GENERAL And srcLayout<>#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL) Or (dstLayout<>#VK_IMAGE_LAYOUT_GENERAL And dstLayout<>#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The blit images need transfer usage and matching transfer or GENERAL layouts.") : ProcedureReturn
  EndIf
  ; Resolves and copies need no blit support.
  If transferMode=#ANVIL_VK_TRANSFER_BLIT And ((avkImageBlitFeatures(avkImgFormat[src]) & #VK_FORMAT_FEATURE_BLIT_SRC_BIT) = 0 Or (avkImageBlitFeatures(avkImgFormat[dst]) & #VK_FORMAT_FEATURE_BLIT_DST_BIT) = 0)
    avkCbFail(c,#VK_ERROR_FORMAT_NOT_SUPPORTED,"The selected source or destination format lacks blit support.") : ProcedureReturn
  EndIf
  If (avkImageAspect(avkImgFormat[src])<>#VK_IMAGE_ASPECT_COLOR_BIT Or avkImageAspect(avkImgFormat[dst])<>#VK_IMAGE_ASPECT_COLOR_BIT) And avkImgFormat[src]<>avkImgFormat[dst]
    avkCbFail(c,#VK_ERROR_FORMAT_NOT_SUPPORTED,"A depth/stencil blit requires matching formats.") : ProcedureReturn
  EndIf
  If transferMode=#ANVIL_VK_TRANSFER_BLIT And filter=#VK_FILTER_LINEAR And (avkImageBlitFeatures(avkImgFormat[src]) & #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT)=0
    avkCbFail(c,#VK_ERROR_FORMAT_NOT_SUPPORTED,"The source image format does not support linear blit filtering.") : ProcedureReturn
  EndIf
  freeOps=avkOpRoom(#ANVIL_VK_OP_BLIT_IMAGE)
  If count>freeOps : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The blit region array exceeds the remaining operation pool.") : ProcedureReturn : EndIf
  For i=0 To count-1
    *r=*regions+i*SizeOf(VkImageBlit)
    If *r\srcSubresource\aspectMask<>*r\dstSubresource\aspectMask Or *r\srcSubresource\layerCount<>*r\dstSubresource\layerCount Or Not avkBlitBoxValid(@*r\srcSubresource,@*r\srcOffsets[0],@*r\srcOffsets[1],src) Or Not avkBlitBoxValid(@*r\dstSubresource,@*r\dstOffsets[0],@*r\dstOffsets[1],dst) Or *r\dstOffsets[0]\x=*r\dstOffsets[1]\x Or *r\dstOffsets[0]\y=*r\dstOffsets[1]\y
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"A blit region has an invalid subresource or extent.") : ProcedureReturn
    EndIf
    freeOps=freeOps-*r\srcSubresource\layerCount
    If freeOps<0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The blit layers exceed the operation pool.") : ProcedureReturn : EndIf
  Next
  For i=0 To count-1
    *r=*regions+i*SizeOf(VkImageBlit)
    For layer=0 To *r\srcSubresource\layerCount-1
      srcRef=avkCbMipRef(c,srcImage,src,*r\srcSubresource\baseArrayLayer+layer,*r\srcSubresource\mipLevel)
      dstRef=avkCbMipRef(c,dstImage,dst,*r\dstSubresource\baseArrayLayer+layer,*r\dstSubresource\mipLevel)
      If srcRef<0 Or dstRef<0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The blit exceeded the image reference pool.") : ProcedureReturn : EndIf
      If avkRefClaim(c,srcRef,srcLayout)=0 Or avkRefClaim(c,dstRef,dstLayout)=0 : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Blit layouts disagree with earlier commands.") : ProcedureReturn : EndIf
      o=avkOpAppend(c,#ANVIL_VK_OP_BLIT_IMAGE)
      avkOpRef[o]=srcRef : avkOpDstRef[o]=dstRef : avkOpBlit[o]\filter=filter
      avkOpBlit[o]\rawCopy=Bool(transferMode=#ANVIL_VK_TRANSFER_RAW_COPY)
      For k=0 To SizeOf(VkImageBlit)-4 Step 4
        PokeL(@avkOpBlit[o]\region+k,PeekL(*r+k))
      Next
      avkOpBlit[o]\region\srcSubresource\baseArrayLayer=0 : avkOpBlit[o]\region\srcSubresource\layerCount=1
      avkOpBlit[o]\region\dstSubresource\baseArrayLayer=0 : avkOpBlit[o]\region\dstSubresource\layerCount=1
    Next
  Next
EndProcedure

Procedure AnvilVkCmdBlitImage(commandBuffer.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,count.i,*regions.VkImageBlit,filter.i)
  avkRecordImageBlit(commandBuffer,srcImage,srcLayout,dstImage,dstLayout,count,*regions,filter,#ANVIL_VK_TRANSFER_BLIT)
EndProcedure

; VkImageResolve and VkImageCopy have the same core subresources, offsets and extent.
; Record a bounded region array in logical pixels. The backend owns the sample layout.
Procedure avkRecordColorTransfer(commandBuffer.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,count.i,*regions.VkImageResolve,resolve.i)
  Protected c.i=avkCmdSlot(commandBuffer),src.i=avkImgSlot(srcImage),dst.i=avkImgSlot(dstImage)
  Protected i.i,k.i,filter.i=#VK_FILTER_NEAREST,*r.VkImageResolve
  Protected Dim boxes.VkImageBlit[#ANVIL_VK_HEAVY_OPS]
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"A multisample transfer requires a live command buffer.") : ProcedureReturn : EndIf
  If src=0 Or dst=0 Or *regions=0 Or count<1 Or count>#ANVIL_VK_HEAVY_OPS
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"A multisample transfer needs live images and a bounded region array.") : ProcedureReturn
  EndIf
  If resolve And avkImgSamples[src]<>#VK_SAMPLE_COUNT_4_BIT
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The multisample transfer requires a four-sample source.") : ProcedureReturn
  EndIf
  If resolve
    If avkImgSamples[dst]<>#VK_SAMPLE_COUNT_1_BIT Or avkImgFormat[src]<>avkImgFormat[dst]
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdResolveImage requires a single-sample destination with the source format.") : ProcedureReturn
    EndIf
    filter=#VK_FILTER_LINEAR
  ElseIf avkImgSamples[src]<>avkImgSamples[dst]
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdCopyImage requires matching sample counts.") : ProcedureReturn
  EndIf
  If avkImageTexelBytes(avkImgFormat[src])<>avkImageTexelBytes(avkImgFormat[dst]) : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The image copy needs compatible texel sizes.") : ProcedureReturn : EndIf
  For i=0 To count-1
    *r=*regions+i*SizeOf(VkImageResolve)
    If *r\extent\width<1 Or *r\extent\height<1 Or *r\extent\depth<>1 Or *r\srcOffset\z<>0 Or *r\dstOffset\z<>0
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Invalid two-dimensional multisample transfer extent.") : ProcedureReturn
    EndIf
    If *r\srcOffset\x<0 Or *r\srcOffset\y<0 Or *r\dstOffset\x<0 Or *r\dstOffset\y<0 Or *r\srcOffset\x>avkImgW[src]-*r\extent\width Or *r\srcOffset\y>avkImgH[src]-*r\extent\height Or *r\dstOffset\x>avkImgW[dst]-*r\extent\width Or *r\dstOffset\y>avkImgH[dst]-*r\extent\height
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"A multisample transfer region exceeds its image.") : ProcedureReturn
    EndIf
    For k=0 To SizeOf(VkImageSubresourceLayers)-4 Step 4
      PokeL(@boxes[i]\srcSubresource+k,PeekL(@*r\srcSubresource+k))
      PokeL(@boxes[i]\dstSubresource+k,PeekL(@*r\dstSubresource+k))
    Next
    boxes[i]\srcOffsets[0]\x=*r\srcOffset\x : boxes[i]\srcOffsets[0]\y=*r\srcOffset\y : boxes[i]\srcOffsets[0]\z=0
    boxes[i]\dstOffsets[0]\x=*r\dstOffset\x : boxes[i]\dstOffsets[0]\y=*r\dstOffset\y : boxes[i]\dstOffsets[0]\z=0
    boxes[i]\srcOffsets[1]\x=*r\srcOffset\x+*r\extent\width : boxes[i]\srcOffsets[1]\y=*r\srcOffset\y+*r\extent\height : boxes[i]\srcOffsets[1]\z=1
    boxes[i]\dstOffsets[1]\x=*r\dstOffset\x+*r\extent\width : boxes[i]\dstOffsets[1]\y=*r\dstOffset\y+*r\extent\height : boxes[i]\dstOffsets[1]\z=1
  Next
  Protected transferMode.i=#ANVIL_VK_TRANSFER_RAW_COPY
  If resolve : transferMode=#ANVIL_VK_TRANSFER_RESOLVE : EndIf
  avkRecordImageBlit(commandBuffer,srcImage,srcLayout,dstImage,dstLayout,count,@boxes[0],filter,transferMode)
EndProcedure

Procedure AnvilVkCmdCopyImage(commandBuffer.i, srcImage.i, srcLayout.i, dstImage.i, dstLayout.i, regionCount.i, *regions.VkImageCopy)
  Define c.i, d.i, src.i, dst.i, srcRef.i, dstRef.i, o.i, i.i, j.i, freeOps.i, group.i
  Define rowBytes.i, rows.i, srcOffset.i, dstOffset.i, scale.i=1, texelStride.i
  Define sourceBase.i, destinationBase.i, priorSource.i, priorDestination.i
  Define partialRead.i, partialTiled.i, partialLinearTiled.i, microTiled.i, microLinear.i, microLinearTiled.i, tailTiled.i
  Define edgeCopy.AnvilVkBackendTiledRectCopy
  Define *r.VkImageCopy, *prior.VkImageCopy
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyImage was given a stale command buffer (Anvil code -20002); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage requires a recording command buffer outside a render pass (Anvil code -20004); no copy was recorded.")
    ProcedureReturn
  EndIf
  If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS Or *regions = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires a bounded non-null VkImageCopy region array (Anvil code -20001); no copy was recorded.")
    ProcedureReturn
  EndIf
  src=avkImgSlot(srcImage) : dst=avkImgSlot(dstImage)
  If avkImgLevels[src]>1 Or avkImgLevels[dst]>1 Or avkTiledTransferBytes(avkImgFormat[src]) Or avkTiledTransferBytes(avkImgFormat[dst]) Or (avkImgSamples[src]=#VK_SAMPLE_COUNT_4_BIT And avkIntegerColorClass(avkImgFormat[src]))
    avkRecordMipTransfer(c,#ANVIL_VK_MIP_IMAGE_COPY,srcImage,srcLayout,dstImage,dstLayout,0,regionCount,*regions) : ProcedureReturn
  EndIf
  If src And dst
    If avkImgSamples[src]<>avkImgSamples[dst]
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdCopyImage requires matching source and destination sample counts.") : ProcedureReturn
    EndIf
    If avkPackedDepthFormat(avkImgFormat[src]) Or avkPackedDepthFormat(avkImgFormat[dst])
      avkPackedRecordCopy(c,#ANVIL_VK_PACKED_IMAGE_COPY,srcImage,srcLayout,dstImage,dstLayout,0,regionCount,*regions) : ProcedureReturn
    EndIf
    If avkImgSamples[src]=#VK_SAMPLE_COUNT_4_BIT And avkImgFormat[src]=#VK_FORMAT_D16_UNORM And avkImgFormat[dst]=#VK_FORMAT_D16_UNORM
      scale=2
    ElseIf avkImgLayers[src]>1 Or avkImgLayers[dst]>1 Or avkImgSamples[src]=#VK_SAMPLE_COUNT_4_BIT
      avkRecordColorTransfer(commandBuffer,srcImage,srcLayout,dstImage,dstLayout,regionCount,*regions,0) : ProcedureReturn
    EndIf
  EndIf
  freeOps = avkOpRoom(#ANVIL_VK_OP_COPY_IMAGE)
  If freeOps < regionCount
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImage cannot retain every region in the shared command pool (VkResult -1); reset unused command buffers.")
    ProcedureReturn
  EndIf
  o = avkCbOpHead[c]
  While o <> 0
    If avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE And (avkOpRows[o] = 4 Or avkOpRows[o] = 5 Or avkOpRows[o] = 6)
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage keeps a one-utile image micro copy in its own command buffer (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    o = avkOpNext[o]
  Wend
  src = avkImgSlot(srcImage)
  dst = avkImgSlot(dstImage)
  If src = 0 Or dst = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdCopyImage requires live image handles (Anvil code -20002); no copy was recorded.")
    ProcedureReturn
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If avkImgDev[src] <> d Or avkImgDev[dst] <> d
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdCopyImage requires both images to belong to the command buffer's device (Anvil code -20003); no copy was recorded.")
    ProcedureReturn
  EndIf
  If avkImageAspect(avkImgFormat[src]) <> avkImageAspect(avkImgFormat[dst])
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires matching image aspects.")
    ProcedureReturn
  EndIf
  If avkImgBound[src] = 0 Or avkImgBound[dst] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage requires bound source and destination images (Anvil code -20004); no copy was recorded.")
    ProcedureReturn
  EndIf
  If (avkImageStorageTiling(src) <> #VK_IMAGE_TILING_LINEAR And avkImageStorageTiling(src) <> #VK_IMAGE_TILING_OPTIMAL) Or (avkImageStorageTiling(dst) <> #VK_IMAGE_TILING_LINEAR And avkImageStorageTiling(dst) <> #VK_IMAGE_TILING_OPTIMAL)
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage requires linear or optimal BGRA8 images (Anvil code -20005); no copy was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(dst) = #VK_IMAGE_TILING_LINEAR And (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage requires a backend that executes copies into linear images (Anvil code -20005, unsupported transfer); choose a device with linear transfer support.")
    ProcedureReturn
  EndIf
  If (avkImgUsage[src] & #VK_IMAGE_USAGE_TRANSFER_SRC_BIT) = 0 Or (avkImgUsage[dst] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires TRANSFER_SRC usage on the source and TRANSFER_DST usage on the destination (Anvil code -20001); no copy was recorded.")
    ProcedureReturn
  EndIf
  If Not (srcLayout = #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL Or srcLayout = #VK_IMAGE_LAYOUT_GENERAL) Or Not (dstLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL Or dstLayout = #VK_IMAGE_LAYOUT_GENERAL)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires a transfer-source or GENERAL source layout and a transfer-destination or GENERAL destination layout (Anvil code -20001); no copy was recorded.")
    ProcedureReturn
  EndIf
  If srcImage = dstImage And (srcLayout <> #VK_IMAGE_LAYOUT_GENERAL Or dstLayout <> #VK_IMAGE_LAYOUT_GENERAL)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires GENERAL layout for both roles when copying within one image (Anvil code -20001); no copy was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL Or avkImageStorageTiling(dst) = #VK_IMAGE_TILING_OPTIMAL
    *r = *regions
    partialRead = Bool(avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(dst) = #VK_IMAGE_TILING_LINEAR)
    partialTiled = Bool(avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(dst) = #VK_IMAGE_TILING_OPTIMAL And (*r\srcOffset\x <> 0 Or *r\srcOffset\y <> 0 Or *r\dstOffset\x <> 0 Or *r\dstOffset\y <> 0 Or *r\extent\width <> avkImgW[src] Or *r\extent\height <> avkImgH[src]))
    microTiled = Bool(partialTiled <> 0 And *r\srcOffset\x >= 0 And *r\srcOffset\y >= 0 And *r\dstOffset\x >= 0 And *r\dstOffset\y >= 0 And *r\extent\width >= 1 And *r\extent\width <= 4 And *r\extent\height >= 1 And *r\extent\height <= 4 And (*r\srcOffset\x % 4) + *r\extent\width <= 4 And (*r\srcOffset\y % 4) + *r\extent\height <= 4 And (*r\dstOffset\x % 4) + *r\extent\width <= 4 And (*r\dstOffset\y % 4) + *r\extent\height <= 4 And ((*r\srcOffset\x % 4) <> 0 Or (*r\srcOffset\y % 4) <> 0 Or (*r\dstOffset\x % 4) <> 0 Or (*r\dstOffset\y % 4) <> 0 Or *r\extent\width <> 4 Or *r\extent\height <> 4))
    tailTiled = Bool(partialTiled <> 0 And microTiled = 0 And ((*r\extent\width % 4) <> 0 Or (*r\extent\height % 4) <> 0))
    partialLinearTiled = Bool(avkImageStorageTiling(src) = #VK_IMAGE_TILING_LINEAR And avkImageStorageTiling(dst) = #VK_IMAGE_TILING_OPTIMAL And (*r\srcOffset\x <> 0 Or *r\srcOffset\y <> 0 Or *r\dstOffset\x <> 0 Or *r\dstOffset\y <> 0 Or *r\extent\width <> avkImgW[src] Or *r\extent\height <> avkImgH[src]))
    microLinearTiled = Bool(partialLinearTiled <> 0 And *r\dstOffset\x >= 0 And *r\dstOffset\y >= 0 And *r\extent\width >= 1 And *r\extent\width <= 4 And *r\extent\height >= 1 And *r\extent\height <= 4 And (*r\dstOffset\x % 4) + *r\extent\width <= 4 And (*r\dstOffset\y % 4) + *r\extent\height <= 4 And ((*r\dstOffset\x % 4) <> 0 Or (*r\dstOffset\y % 4) <> 0 Or *r\extent\width <> 4 Or *r\extent\height <> 4))
    If regionCount <> 1 Or srcImage = dstImage Or avkImgW[src] <> avkImgW[dst] Or avkImgH[src] <> avkImgH[dst] Or (avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL And avkImgBackendLayout[src] = 0) Or (avkImageStorageTiling(dst) = #VK_IMAGE_TILING_OPTIMAL And avkImgBackendLayout[dst] = 0) Or (avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(dst) = #VK_IMAGE_TILING_OPTIMAL And (avkImgBackendLayout[src] <> avkImgBackendLayout[dst] Or avkImgPaddedW[src] <> avkImgPaddedW[dst] Or avkImgPaddedH[src] <> avkImgPaddedH[dst] Or avkImgSize[src] <> avkImgSize[dst]))
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage requires one region between distinct compatible images when either image is optimal-tiled (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    If avkImageStorageTiling(src) = #VK_IMAGE_TILING_LINEAR And (avkImgPitch[src] < avkImgW[src] * avkImageTexelBytes(avkImgFormat[src]) Or (avkImgPitch[src] % avkImageTexelBytes(avkImgFormat[src])) <> 0 Or avkImgSize[src] < avkImgPitch[src] * avkImgH[src])
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage found an invalid linear source pitch or allocation for the TFU (Anvil code -20004); nothing was recorded.")
      ProcedureReturn
    EndIf
    If avkImageStorageTiling(dst) = #VK_IMAGE_TILING_LINEAR And (avkImgPitch[dst] < avkImgW[dst] * avkImageTexelBytes(avkImgFormat[src]) Or (avkImgPitch[dst] % avkImageTexelBytes(avkImgFormat[src])) <> 0 Or avkImgSize[dst] < avkImgPitch[dst] * avkImgH[dst])
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage found an invalid linear destination pitch or allocation for tiled readback (Anvil code -20004); nothing was recorded.")
      ProcedureReturn
    EndIf
    If *r\srcSubresource\aspectMask <> avkImageAspect(avkImgFormat[src]) Or *r\dstSubresource\aspectMask <> avkImageAspect(avkImgFormat[dst]) Or *r\srcSubresource\mipLevel <> 0 Or *r\dstSubresource\mipLevel <> 0 Or *r\srcSubresource\baseArrayLayer <> 0 Or *r\dstSubresource\baseArrayLayer <> 0 Or *r\srcSubresource\layerCount <> 1 Or *r\dstSubresource\layerCount <> 1 Or *r\srcOffset\z <> 0 Or *r\dstOffset\z <> 0 Or *r\extent\depth <> 1
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage requires colour mip zero and layer zero for an optimal-image transfer (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    If partialRead <> 0
      If *r\srcOffset\x < 0 Or *r\srcOffset\y < 0 Or *r\dstOffset\x < 0 Or *r\dstOffset\y < 0 Or *r\extent\width < 1 Or *r\extent\height < 1 Or *r\srcOffset\x > avkImgW[src] - *r\extent\width Or *r\srcOffset\y > avkImgH[src] - *r\extent\height Or *r\dstOffset\x > avkImgW[dst] - *r\extent\width Or *r\dstOffset\y > avkImgH[dst] - *r\extent\height
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage optimal-to-linear rectangle must fit both image extents (Anvil code -20001); nothing was recorded.")
        ProcedureReturn
      EndIf
      microLinear = Bool(*r\extent\width <= 4 And *r\extent\height <= 4 And (*r\srcOffset\x % 4) + *r\extent\width <= 4 And (*r\srcOffset\y % 4) + *r\extent\height <= 4 And ((*r\srcOffset\x % 4) <> 0 Or (*r\srcOffset\y % 4) <> 0 Or ((*r\extent\width % 4) <> 0 And *r\srcOffset\x <> avkImgW[src] - *r\extent\width) Or ((*r\extent\height % 4) <> 0 And *r\srcOffset\y <> avkImgH[src] - *r\extent\height)))
      If microLinear <> 0 And (avkBackendCaps() & #ANVIL_VK_CAP_TILED_TO_LINEAR_MICRO_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage optimal-to-linear one-utile micro copy requires its dedicated backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If microLinear = 0 And ((*r\srcOffset\x % 4) <> 0 Or (*r\srcOffset\y % 4) <> 0 Or ((*r\extent\width % 4) <> 0 And *r\srcOffset\x <> avkImgW[src] - *r\extent\width) Or ((*r\extent\height % 4) <> 0 And *r\srcOffset\y <> avkImgH[src] - *r\extent\height))
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage optimal-to-linear source requires four-texel-aligned offsets and only right/bottom edge tails (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If microLinear <> 0
        i = avkCbOpHead[c]
        While i <> 0
          If avkOpKind[i] = #ANVIL_VK_OP_COPY_IMAGE
            avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage keeps an optimal-to-linear one-utile micro copy in its own command buffer (Anvil code -20005); nothing was recorded.")
            ProcedureReturn
          EndIf
          i = avkOpNext[i]
        Wend
      EndIf
      rowBytes = *r\extent\width * avkImageTexelBytes(avkImgFormat[src])
      rows = *r\extent\height
      dstOffset = *r\dstOffset\y * avkImgPitch[dst] + *r\dstOffset\x * avkImageTexelBytes(avkImgFormat[src])
      If rowBytes > avkImgPitch[dst] Or dstOffset + (rows - 1) * avkImgPitch[dst] + rowBytes > avkImgSize[dst] Or (microLinear <> 0 And avkImgPitch[dst] - rowBytes > 32767)
        avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage optimal-to-linear destination rows exceed its allocation (Anvil code -20004); nothing was recorded.")
        ProcedureReturn
      EndIf
    ElseIf partialTiled <> 0
      If (avkBackendCaps() & #ANVIL_VK_CAP_TILED_RECT_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage partial optimal-to-optimal copy requires a tiled-rectangle backend (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If microTiled <> 0 And (avkBackendCaps() & #ANVIL_VK_CAP_TILED_MICRO_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage one-utile optimal copy requires the dedicated micro backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If tailTiled <> 0 And (avkBackendCaps() & #ANVIL_VK_CAP_TILED_EDGE_TAIL_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage short optimal-image edge tiles require their dedicated backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If tailTiled <> 0 And avkCbOpHead[c] <> 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage keeps an optimal-image edge-tail copy in its own command buffer (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      i = avkCbOpHead[c]
      While i <> 0
        If avkOpKind[i] = #ANVIL_VK_OP_COPY_IMAGE And (avkOpRows[i] = 1 Or avkOpRows[i] = 3 Or avkOpRows[i] = 6 Or microTiled <> 0 Or tailTiled <> 0)
          avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage supports one partial optimal-to-optimal rectangle per command buffer (Anvil code -20005); nothing was recorded.")
          ProcedureReturn
        EndIf
        i = avkOpNext[i]
      Wend
      If *r\srcOffset\x < 0 Or *r\srcOffset\y < 0 Or *r\dstOffset\x < 0 Or *r\dstOffset\y < 0 Or *r\extent\width < 1 Or *r\extent\height < 1 Or *r\srcOffset\x > avkImgW[src] - *r\extent\width Or *r\srcOffset\y > avkImgH[src] - *r\extent\height Or *r\dstOffset\x > avkImgW[dst] - *r\extent\width Or *r\dstOffset\y > avkImgH[dst] - *r\extent\height
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage partial optimal rectangles must fit both images (Anvil code -20001); nothing was recorded.")
        ProcedureReturn
      EndIf
      If tailTiled <> 0 And (((*r\extent\width % 4) <> 0 And (*r\srcOffset\x <> avkImgW[src] - *r\extent\width Or *r\dstOffset\x <> avkImgW[dst] - *r\extent\width)) Or ((*r\extent\height % 4) <> 0 And (*r\srcOffset\y <> avkImgH[src] - *r\extent\height Or *r\dstOffset\y <> avkImgH[dst] - *r\extent\height)))
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage short optimal-image tiles must reach both corresponding image edges (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If microTiled = 0 And ((*r\srcOffset\x % 4) <> 0 Or (*r\srcOffset\y % 4) <> 0 Or (*r\dstOffset\x % 4) <> 0 Or (*r\dstOffset\y % 4) <> 0 Or (tailTiled = 0 And ((*r\extent\width % 4) <> 0 Or (*r\extent\height % 4) <> 0)) Or ((*r\extent\width - 1) / 4 + 1) * ((*r\extent\height - 1) / 4 + 1) > #ANVIL_VK_TILED_RECT_MAX_UTILES)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage partial optimal rectangles require at most 256 complete aligned 4x4 tiles (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    ElseIf partialLinearTiled <> 0
      If (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TO_TILED_RECT_COPY) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage partial linear-to-optimal copy requires a linear-to-tiled backend (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      If microLinearTiled <> 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_LINEAR_TO_TILED_MICRO_COPY)) <> (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_LINEAR_TO_TILED_MICRO_COPY)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage linear-to-optimal one-utile micro copy requires its dedicated backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      i = avkCbOpHead[c]
      While i <> 0
        If avkOpKind[i] = #ANVIL_VK_OP_COPY_IMAGE And (avkOpRows[i] = 2 Or avkOpRows[i] = 5 Or microLinearTiled <> 0)
          avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage supports one partial linear-to-optimal rectangle per command buffer (Anvil code -20005); nothing was recorded.")
          ProcedureReturn
        EndIf
        i = avkOpNext[i]
      Wend
      If *r\srcOffset\x < 0 Or *r\srcOffset\y < 0 Or *r\dstOffset\x < 0 Or *r\dstOffset\y < 0 Or *r\extent\width < 1 Or *r\extent\height < 1 Or *r\srcOffset\x > avkImgW[src] - *r\extent\width Or *r\srcOffset\y > avkImgH[src] - *r\extent\height Or *r\dstOffset\x > avkImgW[dst] - *r\extent\width Or *r\dstOffset\y > avkImgH[dst] - *r\extent\height
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage partial linear-to-optimal rectangle must fit both images (Anvil code -20001); nothing was recorded.")
        ProcedureReturn
      EndIf
      If microLinearTiled = 0 And ((*r\dstOffset\x % 4) <> 0 Or (*r\dstOffset\y % 4) <> 0 Or (*r\extent\width % 4) <> 0 Or (*r\extent\height % 4) <> 0 Or (*r\extent\width / 4) * (*r\extent\height / 4) > #ANVIL_VK_TILED_RECT_MAX_UTILES)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage partial linear-to-optimal rectangles require at most 256 complete aligned destination tiles (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      rowBytes = *r\extent\width * 4
      srcOffset = *r\srcOffset\y * avkImgPitch[src] + *r\srcOffset\x * 4
      If (microLinearTiled <> 0 And avkImgPitch[src] - rowBytes > 32767) Or (microLinearTiled = 0 And avkImgPitch[src] - 16 > 32767) Or srcOffset + (*r\extent\height - 1) * avkImgPitch[src] + rowBytes > avkImgSize[src]
        avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage partial linear source rows exceed its allocation or DMA stride (Anvil code -20004); nothing was recorded.")
        ProcedureReturn
      EndIf
    ElseIf *r\srcOffset\x <> 0 Or *r\srcOffset\y <> 0 Or *r\dstOffset\x <> 0 Or *r\dstOffset\y <> 0 Or *r\extent\width <> avkImgW[src] Or *r\extent\height <> avkImgH[src]
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage requires the complete level-zero colour subresource for this optimal-image transfer (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[src]] + avkImgMemOffset[src]
    destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[dst]] + avkImgMemOffset[dst]
    If avkImageRowsOverlap(sourceBase, avkImgSize[src], avkImgSize[src], 1, destinationBase, avkImgSize[dst], avkImgSize[dst], 1) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage source and destination allocations overlap (Anvil code -20001); no copy was recorded.")
      ProcedureReturn
    EndIf
    If tailTiled <> 0
      edgeCopy\windowBase = avkHeapBase : edgeCopy\windowBytes = avkHeapBytes
      edgeCopy\sourceBase = sourceBase : edgeCopy\sourceBytes = avkImgSize[src]
      edgeCopy\destinationBase = destinationBase : edgeCopy\destinationBytes = avkImgSize[dst]
      edgeCopy\width = avkImgW[src] : edgeCopy\height = avkImgH[src]
      edgeCopy\sourceLayout = avkImgBackendLayout[src] : edgeCopy\destinationLayout = avkImgBackendLayout[dst]
      edgeCopy\paddedWidth = avkImgPaddedW[src] : edgeCopy\paddedHeight = avkImgPaddedH[src]
      edgeCopy\sourceX = *r\srcOffset\x : edgeCopy\sourceY = *r\srcOffset\y
      edgeCopy\destinationX = *r\dstOffset\x : edgeCopy\destinationY = *r\dstOffset\y
      edgeCopy\regionWidth = *r\extent\width : edgeCopy\regionHeight = *r\extent\height
      If avkBackendTiledEdgeTailCopyValidate(@edgeCopy) <> 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage short optimal-image tiles failed complete DMA preflight (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    EndIf
    srcRef = avkCbRef(c, srcImage, src)
    dstRef = avkCbRef(c, dstImage, dst)
    If srcRef < 0 Or dstRef < 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImage exceeded the command buffer's image-reference capacity (VkResult -1); split the work across command buffers.")
      ProcedureReturn
    EndIf
    If avkRefClaim(c, srcRef, srcLayout) = 0 Or avkRefClaim(c, dstRef, dstLayout) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage optimal-image layouts disagree with earlier commands (Anvil code -20004); transition both images first.")
      ProcedureReturn
    EndIf
    o = avkOpAppend(c, #ANVIL_VK_OP_COPY_IMAGE)
    If o = 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImage exhausted recorded-command storage (VkResult -1); reset the invalid command buffer.")
      ProcedureReturn
    EndIf
    avkOpCopyGroup[o] = o
    avkOpRef[o] = srcRef : avkOpDstRef[o] = dstRef
    If partialRead <> 0
      If microLinear <> 0 : avkOpRows[o] = 4 : EndIf
      avkOpImageX[o] = *r\srcOffset\x : avkOpImageY[o] = *r\srcOffset\y
      avkOpBufferOffset[o] = *r\dstOffset\x : avkOpBufferPitch[o] = *r\dstOffset\y
      avkOpDstOffset[o] = *r\dstOffset\y * avkImgPitch[dst] + *r\dstOffset\x * avkImageTexelBytes(avkImgFormat[src])
      avkOpSourceBytes[o] = *r\extent\width * avkImageTexelBytes(avkImgFormat[src])
      avkOpSourcePitch[o] = *r\extent\height
    ElseIf partialTiled <> 0
      avkOpRows[o] = 1
      If microTiled <> 0 : avkOpRows[o] = 3 : EndIf
      If tailTiled <> 0 : avkOpRows[o] = 6 : EndIf
      avkOpImageX[o] = *r\srcOffset\x : avkOpImageY[o] = *r\srcOffset\y
      avkOpBufferOffset[o] = *r\dstOffset\x : avkOpBufferPitch[o] = *r\dstOffset\y
      avkOpSourceBytes[o] = *r\extent\width * avkImageTexelBytes(avkImgFormat[src])
      avkOpSourcePitch[o] = *r\extent\height
    ElseIf partialLinearTiled <> 0
      avkOpRows[o] = 2
      If microLinearTiled <> 0 : avkOpRows[o] = 5 : EndIf
      avkOpImageX[o] = *r\srcOffset\x : avkOpImageY[o] = *r\srcOffset\y
      avkOpBufferOffset[o] = *r\dstOffset\x : avkOpBufferPitch[o] = *r\dstOffset\y
      avkOpSourceBytes[o] = *r\extent\width * 4
      avkOpSourcePitch[o] = *r\extent\height
    Else
      avkOpSourceBytes[o] = avkImgSize[src]
      avkOpSourcePitch[o] = avkImgH[src]
    EndIf
    ProcedureReturn
  EndIf
  texelStride=avkImageTexelBytes(avkImgFormat[src])*scale
  For i = 0 To regionCount - 1
  *r = *regions + i * SizeOf(VkImageCopy)
  If *r\srcSubresource\aspectMask <> avkImageAspect(avkImgFormat[src]) Or *r\dstSubresource\aspectMask <> avkImageAspect(avkImgFormat[dst]) Or *r\srcSubresource\mipLevel <> 0 Or *r\dstSubresource\mipLevel <> 0 Or *r\srcSubresource\baseArrayLayer <> 0 Or *r\dstSubresource\baseArrayLayer <> 0 Or *r\srcSubresource\layerCount <> 1 Or *r\dstSubresource\layerCount <> 1
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImage supports only the complete colour subresource at mip zero and layer zero (Anvil code -20005); no copy was recorded.")
    ProcedureReturn
  EndIf
  If *r\srcOffset\x < 0 Or *r\srcOffset\y < 0 Or *r\srcOffset\z <> 0 Or *r\dstOffset\x < 0 Or *r\dstOffset\y < 0 Or *r\dstOffset\z <> 0 Or *r\extent\width < 1 Or *r\extent\height < 1 Or *r\extent\depth <> 1
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires a positive two-dimensional region with non-negative XY offsets and zero Z offsets (Anvil code -20001); no copy was recorded.")
    ProcedureReturn
  EndIf
  If *r\srcOffset\x > avkImgW[src] - *r\extent\width Or *r\srcOffset\y > avkImgH[src] - *r\extent\height Or *r\dstOffset\x > avkImgW[dst] - *r\extent\width Or *r\dstOffset\y > avkImgH[dst] - *r\extent\height
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires the complete rectangle to fit both image extents (Anvil code -20001); no copy was recorded.")
    ProcedureReturn
  EndIf
  rowBytes = *r\extent\width * texelStride
  rows = *r\extent\height*scale
  srcOffset = *r\srcOffset\y * scale * avkImgPitch[src] + *r\srcOffset\x * texelStride
  dstOffset = *r\dstOffset\y * scale * avkImgPitch[dst] + *r\dstOffset\x * texelStride
  If rowBytes < 1 Or rowBytes > avkImgPitch[src] Or rowBytes > avkImgPitch[dst] Or srcOffset + (rows - 1) * avkImgPitch[src] + rowBytes > avkImgSize[src] Or dstOffset + (rows - 1) * avkImgPitch[dst] + rowBytes > avkImgSize[dst]
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage found an image pitch or allocation too short for the requested rows (Anvil code -20004); no copy was recorded.")
    ProcedureReturn
  EndIf
  sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[src]] + avkImgMemOffset[src] + srcOffset
  destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[dst]] + avkImgMemOffset[dst] + dstOffset
  If avkImageRowsOverlap(sourceBase, avkImgPitch[src], rowBytes, rows, destinationBase, avkImgPitch[dst], rowBytes, rows)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage source and destination texels overlap (Anvil code -20001); no array region was recorded.")
    ProcedureReturn
  EndIf
  For j = 0 To i - 1
    *prior = *regions + j * SizeOf(VkImageCopy)
    priorSource = avkHeapBase + avkMemOffset[avkImgMemSlot[src]] + avkImgMemOffset[src] + *prior\srcOffset\y * scale * avkImgPitch[src] + *prior\srcOffset\x * texelStride
    priorDestination = avkHeapBase + avkMemOffset[avkImgMemSlot[dst]] + avkImgMemOffset[dst] + *prior\dstOffset\y * scale * avkImgPitch[dst] + *prior\dstOffset\x * texelStride
    If avkImageRowsOverlap(sourceBase, avkImgPitch[src], rowBytes, rows, priorDestination, avkImgPitch[dst], *prior\extent\width * texelStride, *prior\extent\height*scale) <> 0 Or avkImageRowsOverlap(destinationBase, avkImgPitch[dst], rowBytes, rows, priorSource, avkImgPitch[src], *prior\extent\width * texelStride, *prior\extent\height*scale) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage has a source region overlapping a destination region in the same call (Anvil code -20001); no array region was recorded.")
      ProcedureReturn
    EndIf
    If avkImageRowsOverlap(destinationBase, avkImgPitch[dst], rowBytes, rows, priorDestination, avkImgPitch[dst], *prior\extent\width * texelStride, *prior\extent\height*scale)
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage has two overlapping destination regions (Anvil code -20001); no array region was recorded.")
      ProcedureReturn
    EndIf
  Next
  Next
  srcRef = avkCbRef(c, srcImage, src)
  dstRef = avkCbRef(c, dstImage, dst)
  If srcRef < 0 Or dstRef < 0
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImage exceeded the command buffer's two-image reference capacity (VkResult -1); split the work across command buffers.")
    ProcedureReturn
  EndIf
  If avkRefClaim(c, srcRef, srcLayout) = 0 Or avkRefClaim(c, dstRef, dstLayout) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImage layouts disagree with earlier commands in this recording (Anvil code -20004); transition both images before copying.")
    ProcedureReturn
  EndIf
  group = 0
  For i = 0 To regionCount - 1
    *r = *regions + i * SizeOf(VkImageCopy)
    o = avkOpAppend(c, #ANVIL_VK_OP_COPY_IMAGE)
    If o = 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImage exhausted recorded-command storage (VkResult -1); reset the invalid command buffer.")
      ProcedureReturn
    EndIf
    If group = 0 : group = o : EndIf
    avkOpCopyGroup[o] = group
    avkOpRef[o] = srcRef
    avkOpDstRef[o] = dstRef
    avkOpBufferOffset[o] = *r\srcOffset\y * scale * avkImgPitch[src] + *r\srcOffset\x * texelStride
    avkOpDstOffset[o] = *r\dstOffset\y * scale * avkImgPitch[dst] + *r\dstOffset\x * texelStride
    avkOpSourceBytes[o] = *r\extent\width * texelStride
    avkOpSourcePitch[o] = *r\extent\height*scale
  Next
EndProcedure

; Rectangular linear-image readbacks and one optimal-image readback use guarded
; DMA on Pi 4. Optimal partial regions start on 4-texel boundaries; a short
; final utile may reach the image's right or bottom edge. Preflight all regions.
Procedure AnvilVkCmdCopyImageToBuffer(commandBuffer.i, srcImage.i, srcLayout.i, dstBuffer.i, regionCount.i, *regions.VkBufferImageCopy)
  Define offsetAlign.i
  Define c.i, d.i, src.i, ref.i, o.i, i.i, j.i, freeOps.i, group.i
  Define rowBytes.i, rows.i, sourceOffset.i, bytes.i, bufferPitch.i
  Define microReadback.i, bufferBase.i, bufferBytes.i
  Define sourceBase.i, destinationBase.i, priorSource.i, priorDestination.i
  Define priorBytes.i, priorPitch.i
  Define *r.VkBufferImageCopy, *prior.VkBufferImageCopy
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyImageToBuffer was given a stale command buffer (Anvil code -20002); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImageToBuffer requires a recording command buffer outside a render pass (Anvil code -20004); nothing was recorded.")
    ProcedureReturn
  EndIf
  If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS Or *regions = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires a bounded non-null region array (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  src=avkImgSlot(srcImage)
  If avkImgLevels[src]>1 Or avkTiledTransferBytes(avkImgFormat[src])
    avkRecordMipTransfer(c,#ANVIL_VK_MIP_READBACK,srcImage,srcLayout,0,0,dstBuffer,regionCount,*regions) : ProcedureReturn
  EndIf
  If avkPackedDepthFormat(avkImgFormat[src])
    avkPackedRecordCopy(c,#ANVIL_VK_PACKED_READBACK,srcImage,srcLayout,0,0,dstBuffer,regionCount,*regions) : ProcedureReturn
  EndIf
  freeOps = avkOpRoom(#ANVIL_VK_OP_COPY_IMAGE)
  If freeOps < regionCount
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImageToBuffer cannot retain every region in the shared command pool (VkResult -1); reset unused command buffers.")
    ProcedureReturn
  EndIf
  src = avkImgSlot(srcImage)
  If src And avkImgSamples[src]<>#VK_SAMPLE_COUNT_1_BIT
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Buffer-image copies require a single-sample image.") : ProcedureReturn
  EndIf
  If src = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdCopyImageToBuffer requires a live source image (Anvil code -20002); nothing was recorded.")
    ProcedureReturn
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If avkImgDev[src] <> d Or avkImgBound[src] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImageToBuffer requires a bound image owned by the command buffer's device (Anvil code -20004); nothing was recorded.")
    ProcedureReturn
  EndIf
  If (avkImageStorageTiling(src) <> #VK_IMAGE_TILING_LINEAR And avkImageStorageTiling(src) <> #VK_IMAGE_TILING_OPTIMAL) Or (avkImgUsage[src] & #VK_IMAGE_USAGE_TRANSFER_SRC_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer requires a supported source with TRANSFER_SRC usage (Anvil code -20005); nothing was recorded.")
    ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer requires a backend that executes image readback (Anvil code -20005, unsupported transfer); choose a device with linear transfer support.")
    ProcedureReturn
  EndIf
  If srcLayout <> #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL And srcLayout <> #VK_IMAGE_LAYOUT_GENERAL
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires TRANSFER_SRC_OPTIMAL or GENERAL source layout (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  For i = 0 To regionCount - 1
  *r = *regions + i * SizeOf(VkBufferImageCopy)
  microReadback = 0
  offsetAlign = 4 : If avkRasterColor(avkImgFormat[src]) : offsetAlign = avkImageTexelBytes(avkImgFormat[src]) : EndIf
  If *r\bufferOffset < 0 Or (*r\bufferOffset % offsetAlign) <> 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires a non-negative four-byte-aligned destination buffer offset (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If *r\imageSubresource\aspectMask <> avkImageAspect(avkImgFormat[src]) Or *r\imageSubresource\mipLevel <> 0 Or (*r\imageSubresource\baseArrayLayer & $FFFFFFFF) >= avkImgLayers[src] Or *r\imageSubresource\layerCount <> 1
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer supports only colour aspect at mip zero and layer zero (Anvil code -20005); nothing was recorded.")
    ProcedureReturn
  EndIf
  If *r\imageOffset\x < 0 Or *r\imageOffset\y < 0 Or *r\imageOffset\z <> 0 Or *r\imageExtent\width < 1 Or *r\imageExtent\height < 1 Or *r\imageExtent\depth <> 1
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires a positive two-dimensional region with non-negative XY offsets and zero Z offset (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If *r\imageOffset\x > avkImgW[src] - *r\imageExtent\width Or *r\imageOffset\y > avkImgH[src] - *r\imageExtent\height
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires the complete rectangle to fit the source image (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL
    If *r\imageExtent\width <= 4 And *r\imageExtent\height <= 4 And (*r\imageOffset\x % 4) + *r\imageExtent\width <= 4 And (*r\imageOffset\y % 4) + *r\imageExtent\height <= 4 And ((*r\imageOffset\x % 4) <> 0 Or (*r\imageOffset\y % 4) <> 0 Or ((*r\imageExtent\width % 4) <> 0 And *r\imageOffset\x <> avkImgW[src] - *r\imageExtent\width) Or ((*r\imageExtent\height % 4) <> 0 And *r\imageOffset\y <> avkImgH[src] - *r\imageExtent\height))
      microReadback = 1
      If (avkBackendCaps() & #ANVIL_VK_CAP_TILED_MICRO_READBACK) = 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer interior one-utile readback requires the dedicated backend capability (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
    EndIf
    If regionCount <> 1 Or (microReadback = 0 And ((*r\imageOffset\x % 4) <> 0 Or (*r\imageOffset\y % 4) <> 0 Or ((*r\imageExtent\width % 4) <> 0 And *r\imageOffset\x <> avkImgW[src] - *r\imageExtent\width) Or ((*r\imageExtent\height % 4) <> 0 And *r\imageOffset\y <> avkImgH[src] - *r\imageExtent\height)))
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer supports one optimal rectangle with four-texel-aligned source offsets and only right/bottom edge tails (Anvil code -20005); nothing was recorded.")
      ProcedureReturn
    EndIf
    o = avkCbOpHead[c]
    While o <> 0
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER And (microReadback <> 0 Or avkOpRows[o] = 1)
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer keeps an interior one-utile readback in its own command buffer (Anvil code -20005); nothing was recorded.")
        ProcedureReturn
      EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  If (*r\bufferRowLength <> 0 And *r\bufferRowLength < *r\imageExtent\width) Or (*r\bufferImageHeight <> 0 And *r\bufferImageHeight < *r\imageExtent\height)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires an explicit bufferRowLength and bufferImageHeight to cover the copied rectangle (Anvil code -20001); nothing was recorded.")
    ProcedureReturn
  EndIf
  rowBytes = *r\imageExtent\width * avkImageTexelBytes(avkImgFormat[src])
  rows = *r\imageExtent\height
  bufferPitch = rowBytes
  If *r\bufferRowLength <> 0 : bufferPitch = *r\bufferRowLength * avkImageTexelBytes(avkImgFormat[src]) : EndIf
  bytes = (rows - 1) * bufferPitch + rowBytes
  sourceOffset = 0
  If avkImageStorageTiling(src) = #VK_IMAGE_TILING_LINEAR : sourceOffset = *r\imageOffset\y * avkImgPitch[src] + *r\imageOffset\x * avkImageTexelBytes(avkImgFormat[src]) : EndIf
  If rowBytes < 1 Or bufferPitch < rowBytes Or bytes < rowBytes Or (avkImageStorageTiling(src) = #VK_IMAGE_TILING_LINEAR And (rowBytes > avkImgPitch[src] Or sourceOffset + (rows - 1) * avkImgPitch[src] + rowBytes > avkImgLayerBytes[src])) Or (avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL And (avkImgBackendLayout[src] = 0 Or avkImgLayerBytes[src] < rowBytes * rows))
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImageToBuffer found an image pitch or allocation too short for the requested rows (Anvil code -20004); nothing was recorded.")
    ProcedureReturn
  EndIf
  If microReadback <> 0 And bufferPitch - rowBytes > 32767
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyImageToBuffer interior one-utile readback exceeds the backend DMA destination stride (Anvil code -20005); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkTransferBufferResolve(dstBuffer, d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, *r\bufferOffset, bytes, @destinationBase) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImageToBuffer requires a live, bound TRANSFER_DST buffer covering the requested rectangle (Anvil code -20004); nothing was recorded.")
    ProcedureReturn
  EndIf
  sourceBase = AnvilVkImageAddress(srcImage)+*r\imageSubresource\baseArrayLayer*avkImgLayerStride[src] + sourceOffset
  If microReadback <> 0
    bufferBase = AnvilVkBufferAddress(dstBuffer) : bufferBytes = AnvilVkBufferSize(dstBuffer)
    If bufferBase <= 0 Or bufferBytes < bytes Or sourceBase < bufferBase + bufferBytes And bufferBase < sourceBase + avkImgLayerBytes[src]
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer interior readback requires disjoint full source-image and destination-buffer ranges (Anvil code -20001); nothing was recorded.")
      ProcedureReturn
    EndIf
  EndIf
  If (avkImageStorageTiling(src) = #VK_IMAGE_TILING_OPTIMAL And sourceBase < destinationBase + bytes And destinationBase < sourceBase + avkImgLayerBytes[src]) Or (avkImageStorageTiling(src) = #VK_IMAGE_TILING_LINEAR And avkImageRowsOverlap(sourceBase, avkImgPitch[src], rowBytes, rows, destinationBase, bufferPitch, rowBytes, rows) <> 0)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer source and destination memory overlap (Anvil code -20001); no array region was recorded.")
    ProcedureReturn
  EndIf
  If avkImageStorageTiling(src) = #VK_IMAGE_TILING_LINEAR
  For j = 0 To i - 1
    *prior = *regions + j * SizeOf(VkBufferImageCopy)
    priorBytes = *prior\imageExtent\width * avkImageTexelBytes(avkImgFormat[src])
    priorPitch = priorBytes
    If *prior\bufferRowLength <> 0 : priorPitch = *prior\bufferRowLength * avkImageTexelBytes(avkImgFormat[src]) : EndIf
    priorSource = AnvilVkImageAddress(srcImage)+*prior\imageSubresource\baseArrayLayer*avkImgLayerStride[src] + *prior\imageOffset\y * avkImgPitch[src] + *prior\imageOffset\x * avkImageTexelBytes(avkImgFormat[src])
    If avkTransferBufferResolve(dstBuffer, d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, *prior\bufferOffset, (*prior\imageExtent\height - 1) * priorPitch + priorBytes, @priorDestination) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImageToBuffer lost an earlier destination while validating the region array (Anvil code -20004); nothing was recorded.")
      ProcedureReturn
    EndIf
    If avkImageRowsOverlap(sourceBase, avkImgPitch[src], rowBytes, rows, priorDestination, priorPitch, priorBytes, *prior\imageExtent\height) <> 0 Or avkImageRowsOverlap(priorSource, avkImgPitch[src], priorBytes, *prior\imageExtent\height, destinationBase, bufferPitch, rowBytes, rows) <> 0 Or avkImageRowsOverlap(priorDestination, priorPitch, priorBytes, *prior\imageExtent\height, destinationBase, bufferPitch, rowBytes, rows) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer regions overlap source and destination memory or two destinations (Anvil code -20001); no array region was recorded.")
      ProcedureReturn
    EndIf
  Next
  EndIf
  Next
  group = 0
  For i = 0 To regionCount - 1
    *r = *regions + i * SizeOf(VkBufferImageCopy)
    ref = avkCbLayerRef(c,srcImage,src,*r\imageSubresource\baseArrayLayer)
    If ref < 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImageToBuffer exceeded the command buffer's image-reference capacity (VkResult -1); nothing was recorded.")
      ProcedureReturn
    EndIf
    If avkRefClaim(c, ref, srcLayout) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyImageToBuffer cannot retain its source image or match its recorded layout (Anvil code -20004); nothing was recorded.")
      ProcedureReturn
    EndIf
    o = avkOpAppend(c, #ANVIL_VK_OP_COPY_IMAGE_BUFFER)
    If o = 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyImageToBuffer exhausted recorded-command storage (VkResult -1); reset the invalid command buffer.")
      ProcedureReturn
    EndIf
    If group = 0 : group = o : EndIf
    avkOpCopyGroup[o] = group
    avkOpRef[o] = ref
    avkOpBuffer[o] = dstBuffer
    avkOpBufferOffset[o] = *r\bufferOffset
    avkOpDstOffset[o] = *r\imageOffset\y * avkImgPitch[src] + *r\imageOffset\x * avkImageTexelBytes(avkImgFormat[src])
    avkOpImageX[o] = *r\imageOffset\x
    avkOpImageY[o] = *r\imageOffset\y
    avkOpSourceBytes[o] = *r\imageExtent\width * avkImageTexelBytes(avkImgFormat[src])
    avkOpSourcePitch[o] = *r\imageExtent\height
    If microReadback <> 0 : avkOpRows[o] = 1 : EndIf
    avkOpBufferPitch[o] = avkOpSourceBytes[o]
    If *r\bufferRowLength <> 0 : avkOpBufferPitch[o] = *r\bufferRowLength * avkImageTexelBytes(avkImgFormat[src]) : EndIf
  Next
EndProcedure

Procedure.i avkUnorm8FromF32Bits(bits.i)
  ProcedureReturn avkUnormFromF32Bits(bits, 255)
EndProcedure

Procedure.i avkStageAccessKnown(stages.i, access.i)
  ; Each barrier scopes the accesses of its own resources. The queue waits
  ; for the preceding job before issuing the next one. ALL_COMMANDS uses
  ; that full completion boundary, including coherent host visibility.
  Protected allowed.i = #VK_ACCESS_MEMORY_READ_BIT | #VK_ACCESS_MEMORY_WRITE_BIT
  Protected graphics.i = #VK_PIPELINE_STAGE_ALL_GRAPHICS_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT
  If stages & (#VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT | graphics)
    allowed = allowed | #VK_ACCESS_INDIRECT_COMMAND_READ_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_VERTEX_INPUT_BIT | graphics)
    allowed = allowed | #VK_ACCESS_INDEX_READ_BIT | #VK_ACCESS_VERTEX_ATTRIBUTE_READ_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | graphics)
    allowed = allowed | #VK_ACCESS_UNIFORM_READ_BIT | #VK_ACCESS_SHADER_READ_BIT | #VK_ACCESS_SHADER_WRITE_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | graphics)
    allowed = allowed | #VK_ACCESS_INPUT_ATTACHMENT_READ_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT | graphics)
    allowed = allowed | #VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT | #VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | graphics)
    allowed = allowed | #VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | #VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_TRANSFER_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT)
    allowed = allowed | #VK_ACCESS_TRANSFER_READ_BIT | #VK_ACCESS_TRANSFER_WRITE_BIT
  EndIf
  If stages & (#VK_PIPELINE_STAGE_HOST_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT)
    allowed = allowed | #VK_ACCESS_HOST_READ_BIT | #VK_ACCESS_HOST_WRITE_BIT
  EndIf
  ProcedureReturn Bool((access & (~allowed)) = 0)
EndProcedure

Procedure.i avkLayoutKnown(v.i)
  If v = #VK_IMAGE_LAYOUT_UNDEFINED : ProcedureReturn 1 : EndIf
  If v = #VK_IMAGE_LAYOUT_GENERAL : ProcedureReturn 1 : EndIf
  If v = #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : ProcedureReturn 1 : EndIf
  If v = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : ProcedureReturn 1 : EndIf
  If v = #VK_IMAGE_LAYOUT_PREINITIALIZED : ProcedureReturn 1 : EndIf
  If v = #VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL Or v = #VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL Or v = #VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL : ProcedureReturn 1 : EndIf
  If v = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : ProcedureReturn 1 : EndIf
  ProcedureReturn 0
EndProcedure

; One image memory barrier. Void, exactly like vkCmdPipelineBarrier.
Procedure AnvilVkCmdImageBarrier(commandBuffer.i, srcStageMask.i, dstStageMask.i, *b.VkImageMemoryBarrier)
  Define c.i
  Define s.i
  Define k.i
  Define o.i
  Define srcAccessMask.i
  Define dstAccessMask.i
  Define oldLayout.i
  Define newLayout.i
  Define srcQueueFamily.i
  Define dstQueueFamily.i
  Define image.i
  Define aspectMask.i
  Define baseMip.i
  Define levelCount.i
  Define baseLayer.i
  Define layerCount.i
  If *b = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCmdPipelineBarrier was given a null image memory barrier (Anvil code -20001, invalid argument); nothing was recorded.")
    ProcedureReturn
  EndIf
  srcAccessMask = *b\srcAccessMask & $FFFFFFFF
  dstAccessMask = *b\dstAccessMask & $FFFFFFFF
  oldLayout = *b\oldLayout
  newLayout = *b\newLayout
  srcQueueFamily = *b\srcQueueFamilyIndex & $FFFFFFFF
  dstQueueFamily = *b\dstQueueFamilyIndex & $FFFFFFFF
  image = *b\image
  aspectMask = *b\subresourceRange\aspectMask & $FFFFFFFF
  baseMip = *b\subresourceRange\baseMipLevel & $FFFFFFFF
  levelCount = *b\subresourceRange\levelCount & $FFFFFFFF
  baseLayer = *b\subresourceRange\baseArrayLayer & $FFFFFFFF
  layerCount = *b\subresourceRange\layerCount & $FFFFFFFF
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdPipelineBarrier was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdPipelineBarrier was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  s = avkImgSlot(image)
  If s = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdPipelineBarrier was given a VkImage handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is now invalid and vkEndCommandBuffer will say so.")
    ProcedureReturn
  EndIf
  If avkImgDev[s] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdPipelineBarrier was given an image that belongs to a different VkDevice from the command buffer's pool (Anvil code -20003, wrong parent); every object in one command buffer must share one device.")
    ProcedureReturn
  EndIf
  ; Of a general image nothing is tracked: every job is over before the next begins.
  If s > #ANVIL_VK_MAX_IMAGES : ProcedureReturn : EndIf
  If avkImgBound[s] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdPipelineBarrier was given an image with no memory bound to it (Anvil code -20004, image not bound); call vkBindImageMemory before recording any command that touches the image.")
    ProcedureReturn
  EndIf
  If avkStagesKnown(srcStageMask) = 0 Or avkStagesKnown(dstStageMask) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier was given a pipeline stage this implementation does not have (Anvil code -20005, unsupported stage); both scopes must name stages supported by this queue.")
    ProcedureReturn
  EndIf
  If avkStageAccessKnown(srcStageMask,srcAccessMask)=0 Or avkStageAccessKnown(dstStageMask,dstAccessMask)=0
    avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"The image barrier names an access outside its pipeline stages.")
    ProcedureReturn
  EndIf
  If oldLayout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL Or oldLayout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL Or newLayout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL Or newLayout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL
    If (avkImgUsage[s] & #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT)=0
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"A depth attachment layout requires depth attachment usage.") : ProcedureReturn
    EndIf
  EndIf
  If avkLayoutKnown(oldLayout) = 0 Or avkLayoutKnown(newLayout) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier was given an image layout this implementation does not track (Anvil code -20005, unsupported layout); the layouts Anvil tracks are UNDEFINED, PREINITIALIZED, GENERAL, COLOR_ATTACHMENT_OPTIMAL, SHADER_READ_ONLY_OPTIMAL, TRANSFER_SRC_OPTIMAL and TRANSFER_DST_OPTIMAL.")
    ProcedureReturn
  EndIf
  ; Queue-family ownership. There is one family, so the only two legal
  ; spellings are "both ignored" and "both this family". An acquire or
  ; release between two families cannot be honoured by a device that has
  ; one, and saying nothing about it would be the silent wrong answer.
  If Not ((srcQueueFamily = #VK_QUEUE_FAMILY_IGNORED And dstQueueFamily = #VK_QUEUE_FAMILY_IGNORED) Or (srcQueueFamily = #ANVIL_VK_QUEUE_FAMILY And dstQueueFamily = #ANVIL_VK_QUEUE_FAMILY))
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier was asked for a queue-family ownership transfer (Anvil code -20005, unsupported ownership transfer); this device exposes one queue family, so srcQueueFamilyIndex and dstQueueFamilyIndex must both be VK_QUEUE_FAMILY_IGNORED or both be family 0.")
    ProcedureReturn
  EndIf
  If aspectMask <> avkImageAspect(avkImgFormat[s])
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier was given a subresource aspect that this image does not have (Anvil code -20005, unsupported aspect); use the aspect of the image format.")
    ProcedureReturn
  EndIf
  If layerCount=#VK_REMAINING_ARRAY_LAYERS : layerCount=avkImgLayers[s]-baseLayer : EndIf
  If levelCount=#VK_REMAINING_MIP_LEVELS : levelCount=avkImgLevels[s]-baseMip : EndIf
  If baseMip>=avkImgLevels[s] Or levelCount<1 Or levelCount>avkImgLevels[s]-baseMip Or baseLayer>=avkImgLayers[s] Or layerCount<1 Or layerCount>avkImgLayers[s]-baseLayer
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The subresource range exceeds the image mip or layer count.")
    ProcedureReturn
  EndIf
  Define layer.i, level.i
  For level=baseMip To baseMip+levelCount-1
    For layer=baseLayer To baseLayer+layerCount-1
      k = avkCbMipRef(c,image,s,layer,level)
    If k < 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "one command buffer referenced more images than Anvil can retain for a submission (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); the command buffer has exhausted its image reference storage.")
      ProcedureReturn
    EndIf
    If oldLayout <> #VK_IMAGE_LAYOUT_UNDEFINED
      If avkRefClaim(c, k, oldLayout) = 0
        avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdPipelineBarrier claims the image is in a layout that earlier commands in this same command buffer did not leave it in (Anvil code -20004, layout mismatch); a barrier's oldLayout must be the layout the image is actually in at that point in the recording, or VK_IMAGE_LAYOUT_UNDEFINED to discard the contents.")
        ProcedureReturn
      EndIf
    EndIf
      avkRefCur[avkRefIndex(c,k)]=newLayout
    Next
  Next
  o = avkOpAppend(c, #ANVIL_VK_OP_BARRIER)
  If o = 0
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool ran out of recorded-command storage (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); the command buffer is now invalid. Reset command buffers that are no longer needed, or record fewer commands per buffer.")
    ProcedureReturn
  EndIf
  avkOpRef[o] = k
  avkOpOldLayout[o] = oldLayout
  avkOpNewLayout[o] = newLayout
  avkOpColor[o] = 0
EndProcedure

; Add one component to a texel whose bits for it are still zero. The field
; comes from avkTiledColorField and never crosses a 32-bit word.
Procedure avkPackColorComponent(*texel,field.i,bits.i)
  Define width.i=field & 255,position.i=(field>>8) & 255,value.i=bits & $FFFFFFFF
  Define address.i=*texel+4*(position>>5)
  Select field>>16
    Case #ANVIL_VK_CODE_UNORM : value=avkUnormFromF32Bits(value,(1<<width)-1)
    Case #ANVIL_VK_CODE_SNORM : value=avkSnormFromF32Bits(value,width)
    Case #ANVIL_VK_CODE_SRGB : value=avkSrgbFromF32Bits(value)
    Case #ANVIL_VK_CODE_SFLOAT : If width=16 : value=avkF16FromF32Bits(value) : EndIf
  EndSelect
  PokeL(address,PeekL(address) | (value<<(position & 31)))
EndProcedure

; Sixteen bytes of the repeated native texel for one clear color.
Procedure avkTiledColorPattern(format.i,*color,*pattern)
  Define bytes.i=avkTiledColorTexelBytes(format),i.i,field.i
  For i=0 To 12 Step 4 : PokeL(*pattern+i,0) : Next
  For i=0 To 3
    field=avkTiledColorField(format,i)
    If field : avkPackColorComponent(*pattern,field,avkU32(*color+4*i)) : EndIf
  Next
  For i=bytes To 15 : PokeA(*pattern+i,PeekA(*pattern+i-bytes)) : Next
EndProcedure

; vkCmdClearColorImage for any sequence of layer ranges in the supported mip.
; Clear colors are binary32 bit patterns or raw integers, depending on format.
Procedure avkRecordColorClearRanges(commandBuffer.i, image.i, imageLayout.i, *pColor, rangeCount.i, *pRanges.VkImageSubresourceRange)
  Define c.i = avkCmdSlot(commandBuffer), s.i, i.i, layer.i, layers.i
  Define k.i, op.i, active.i, color.i, red.i, green.i, blue.i, alpha.i
  Define baseLayer.i, layerCount.i, levelCount.i
  Define *range.VkImageSubresourceRange
  Protected Dim layerEdges.i[#ANVIL_VK_MAX_COLOR_LAYERS + 1]
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdClearColorImage requires a live command buffer.")
    ProcedureReturn
  EndIf
  If *pColor = 0 Or *pRanges = 0 Or rangeCount < 1 Or rangeCount > $FFFFFFFF
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdClearColorImage requires a clear value and at least one subresource range.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdClearColorImage requires a recording command buffer outside a render pass.")
    ProcedureReturn
  EndIf
  s = avkImgSlot(image)
  If s = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdClearColorImage was given a VkImage handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is now invalid and vkEndCommandBuffer will say so.")
    ProcedureReturn
  EndIf
  If avkEtc2BlockBytes(avkImgFormat[s])
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdClearColorImage requires an uncompressed color format.") : ProcedureReturn
  EndIf
  If avkImgDev[s] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdClearColorImage was given an image that belongs to a different VkDevice from the command buffer's pool (Anvil code -20003, wrong parent); every object in one command buffer must share one device.")
    ProcedureReturn
  EndIf
  If avkImgBound[s] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdClearColorImage was given an image with no memory bound to it (Anvil code -20004, image not bound); call vkBindImageMemory before recording a clear.")
    ProcedureReturn
  EndIf
  If (avkImgUsage[s] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdClearColorImage was given an image that was not created with VK_IMAGE_USAGE_TRANSFER_DST_BIT (Anvil code -20001, missing usage); a clear is a transfer write, so the image must name that usage in VkImageCreateInfo.")
    ProcedureReturn
  EndIf
  If imageLayout <> #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL And imageLayout <> #VK_IMAGE_LAYOUT_GENERAL
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdClearColorImage was told the image is in a layout it may not be cleared in (Anvil code -20001, wrong layout); outside a render pass the specification permits only VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL and VK_IMAGE_LAYOUT_GENERAL. Record a vkCmdPipelineBarrier into that layout first, and then use the layout the image is actually in.")
    ProcedureReturn
  EndIf
  If avkImageAspect(avkImgFormat[s]) <> #VK_IMAGE_ASPECT_COLOR_BIT
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdClearColorImage requires a color format.")
    ProcedureReturn
  EndIf
  Protected Dim pattern.l[4]
  If avkTiledColorTexelBytes(avkImgFormat[s]) And avkRasterColor(avkImgFormat[s])=0
    avkTiledColorPattern(avkImgFormat[s],*pColor,@pattern[0])
    avkRecordMipClearRanges(c,image,s,imageLayout,@pattern[0],rangeCount,*pRanges)
    ProcedureReturn
  EndIf
  If avkImgFormat[s]=#VK_FORMAT_R32_SFLOAT Or avkR32Integer(avkImgFormat[s])
    color=avkU32(*pColor)
  ElseIf avkRgba8Integer(avkImgFormat[s])
    color=avkPackRgba8Integer(*pColor)
  ElseIf avkPackedUfloat(avkImgFormat[s])
    color=avkPackUfloatColor(avkImgFormat[s],*pColor)
  Else
    red = avkUnorm8FromF32Bits(avkU32(*pColor))
    green = avkUnorm8FromF32Bits(avkU32(*pColor + 4))
    blue = avkUnorm8FromF32Bits(avkU32(*pColor + 8))
    alpha = avkUnorm8FromF32Bits(avkU32(*pColor + 12))
    If avkImageStorageFormat(avkImgFormat[s]) = #VK_FORMAT_R8G8B8A8_UNORM
      color=(alpha<<24) | (blue<<16) | (green<<8) | red
    Else
      color=(alpha<<24) | (red<<16) | (green<<8) | blue
    EndIf
  EndIf
  If avkImgLevels[s]>1
    For i=0 To 3 : pattern[i]=color : Next
    avkRecordMipClearRanges(c,image,s,imageLayout,@pattern[0],rangeCount,*pRanges)
    ProcedureReturn
  EndIf
  ; Mark range boundaries first. Overlapping ranges name the same color, so
  ; their union can be recorded without issuing duplicate clears.
  layers = avkImgLayers[s]
  For i = 0 To rangeCount - 1
    *range = *pRanges + i * SizeOf(VkImageSubresourceRange)
    baseLayer = *range\baseArrayLayer & $FFFFFFFF
    layerCount = *range\layerCount & $FFFFFFFF
    levelCount = *range\levelCount & $FFFFFFFF
    If layerCount = #VK_REMAINING_ARRAY_LAYERS : layerCount = layers - baseLayer : EndIf
    If *range\aspectMask <> #VK_IMAGE_ASPECT_COLOR_BIT Or *range\baseMipLevel <> 0 Or (levelCount <> 1 And levelCount <> #VK_REMAINING_MIP_LEVELS) Or baseLayer >= layers Or layerCount < 1 Or layerCount > layers - baseLayer
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The color clear subresource range exceeds the image aspect, mip or layer count.")
      ProcedureReturn
    EndIf
    layerEdges[baseLayer] = layerEdges[baseLayer] + 1
    layerEdges[baseLayer + layerCount] = layerEdges[baseLayer + layerCount] - 1
  Next
  ; The backend has to be able to run it. Asking now, at record time,
  ; means an unsupported clear never reaches a queue at all.
  If avkImgTiling[s] = #VK_IMAGE_TILING_OPTIMAL And (avkBackendCaps() & #ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT) = 0
    avkCbFail(c,#VK_ERROR_FEATURE_NOT_PRESENT,"The selected backend cannot clear tiled images.") : ProcedureReturn
  EndIf
  For layer = 0 To layers - 1
    active = active + layerEdges[layer]
    If active = 0
      op = 0
      Continue
    EndIf
    If op = 0
      If avkTargetSupported(AnvilVkImageAddress(image) + layer * avkImgLayerStride[s], avkImgLayerBytes[s], avkImgW[s], avkImgH[s], avkTargetPitch(s), avkImgFormat[s], 0) <> #VK_SUCCESS
        avkCbFail(c, #VK_ERROR_FEATURE_NOT_PRESENT, "The graphics backend cannot clear the selected image subresources.")
        ProcedureReturn
      EndIf
    EndIf
    k = avkCbLayerRef(c, image, s, layer)
    If k < 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The command buffer has exhausted its image reference storage.")
      ProcedureReturn
    EndIf
    If avkRefClaim(c, k, imageLayout) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "The color clear layout disagrees with the current layout of a selected layer.")
      ProcedureReturn
    EndIf
    If op = 0
      op = avkOpAppend(c, #ANVIL_VK_OP_CLEAR_COLOR)
      If op = 0
        avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The command pool has exhausted its recorded-command storage.")
        ProcedureReturn
      EndIf
      avkOpRef[op] = k
      avkOpClearLayerCount[op] = 0
      avkOpOldLayout[op] = imageLayout
      avkOpNewLayout[op] = imageLayout
      avkOpColor[op] = color
    EndIf
    avkOpClearLayerCount[op] = avkOpClearLayerCount[op] + 1
  Next
EndProcedure

Procedure AnvilVkCmdClearColorImage(commandBuffer.i, image.i, imageLayout.i, *pColor, *pRange.VkImageSubresourceRange)
  avkRecordColorClearRanges(commandBuffer, image, imageLayout, *pColor, 1, *pRange)
EndProcedure

Procedure AnvilVkCmdClearDepthStencilImage(commandBuffer.i, image.i, imageLayout.i, *value.VkClearDepthStencilValue, count.i, *ranges.VkImageSubresourceRange)
  Define c.i=avkCmdSlot(commandBuffer), img.i=avkImgSlot(image), i.i, ref.i, op.i, depth.i, aspects.i
  Define *range.VkImageSubresourceRange
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdClearDepthStencilImage requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING Or avkCbRpActive[c]
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"vkCmdClearDepthStencilImage requires recording outside a render pass.") : ProcedureReturn
  EndIf
  If img=0 Or avkImgDev[img]<>avkPoolDev[avkCmdPool[c]] Or avkImgBound[img]=0
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"vkCmdClearDepthStencilImage requires a bound image on the command buffer's device.") : ProcedureReturn
  EndIf
  If (avkImageAspect(avkImgFormat[img]) & #VK_IMAGE_ASPECT_DEPTH_BIT)=0 Or (avkImgUsage[img] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT)=0
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdClearDepthStencilImage requires a depth/stencil transfer destination.") : ProcedureReturn
  EndIf
  If (imageLayout<>#VK_IMAGE_LAYOUT_GENERAL And imageLayout<>#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL) Or *value=0 Or *ranges=0 Or count<1
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdClearDepthStencilImage requires a writable layout, a clear value and subresource ranges.") : ProcedureReturn
  EndIf
  If avkImgFormat[img]=#VK_FORMAT_D32_SFLOAT And avkD32Attachment()=0
    Protected Dim pattern.l[4]
    For i=0 To 3 : pattern[i]=avkU32(*value) : Next
    avkRecordMipClearRanges(c,image,img,imageLayout,@pattern[0],count,*ranges)
    ProcedureReturn
  EndIf
  For i=0 To count-1
    *range=*ranges+i*SizeOf(VkImageSubresourceRange)
    aspects=aspects | *range\aspectMask
    If *range\aspectMask=0 Or (*range\aspectMask & (~avkImageAspect(avkImgFormat[img]))) Or *range\baseMipLevel<>0 Or *range\baseArrayLayer<>0 Or ((*range\levelCount & $FFFFFFFF)<>#VK_REMAINING_MIP_LEVELS And *range\levelCount<>1) Or ((*range\layerCount & $FFFFFFFF)<>#VK_REMAINING_ARRAY_LAYERS And *range\layerCount<>1)
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"vkCmdClearDepthStencilImage requires valid aspects of mip zero and layer zero.") : ProcedureReturn
    EndIf
  Next
  ref=avkCbRef(c,image,img)
  If ref<0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"Depth clear image reference storage is exhausted.") : ProcedureReturn : EndIf
  If avkRefClaim(c,ref,imageLayout)=0 : avkCbFail(c,#ANVIL_VK_ERR_STATE,"The depth clear layout disagrees with earlier commands.") : ProcedureReturn : EndIf
  op=avkOpAppend(c,#ANVIL_VK_OP_CLEAR_DEPTH)
  If op=0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"Depth clear command storage is exhausted.") : ProcedureReturn : EndIf
  avkOpRef[op]=ref : avkOpOldLayout[op]=imageLayout : avkOpNewLayout[op]=imageLayout
  If avkPackedDepthFormat(avkImgFormat[img])
    ; X8 has no stencil aspect to preserve, so a whole-word fill is valid.
    If avkImgFormat[img]=#VK_FORMAT_X8_D24_UNORM_PACK32 : aspects=aspects | #VK_IMAGE_ASPECT_STENCIL_BIT : EndIf
    avkOpPacked[op]\kind=#ANVIL_VK_PACKED_CLEAR : avkOpPacked[op]\aspects=aspects
    Define scale.i=1
    If avkImgSamples[img]=#VK_SAMPLE_COUNT_4_BIT : scale=2 : EndIf
    avkOpPacked[op]\width=avkImgW[img]*scale : avkOpPacked[op]\height=avkImgH[img]*scale : avkOpPacked[op]\destinationPitch=avkImgPitch[img]
    avkOpPacked[op]\depth24=avkUnormFromF32Bits(avkU32(*value),$FFFFFF) : avkOpPacked[op]\stencil=avkU32(*value+4) & 255
  ElseIf avkImgFormat[img]=#VK_FORMAT_D32_SFLOAT
    avkOpColor[op]=avkU32(*value)
  Else
    depth=avkUnormFromF32Bits(avkU32(*value),65535) : avkOpColor[op]=depth | (depth<<16)
  EndIf
EndProcedure

Procedure.i avkFlightCancelAdmission()
  Define c.i
  If avkFlightActive = 0 Or avkFlightQuarantined <> 0 Or avkFlightBackendAttempted <> 0 Or avkFlightRan <> 0 : ProcedureReturn 0 : EndIf
  If avkFlightGpuLeaseHeld <> 0
    If avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) = 0
      avkBackendGpuLeaseQuarantine(#ANVIL_VK_GPU_LEASE_QUEUE)
      avkFlightQuarantined = 1
      ProcedureReturn 0
    EndIf
    avkFlightGpuLeaseHeld = 0
  EndIf
  c = avkFlightCb
  If avkFlightSemaphoreReservation <> #VK_NULL_HANDLE : avkSemaphoreRollback(avkFlightSemaphoreReservation) : EndIf
  avkFlightReleaseRefs(c)
  If avkFlightFence <> 0 : avkFenceRelease(avkFlightFence) : EndIf
  avkCmdState[c] = #ANVIL_VK_CB_EXECUTABLE
  avkFlightNextOp=0 : avkFlightWaitingForEvents=0
  avkFlightActive = 0 : avkFlightCb = 0 : avkFlightFence = 0
  avkFlightSemaphoreReservation = 0 : avkFlightBackendAttempted = 0
  If avkBatchCount=0 And avkQueuePromoting=0 : avkSubmitCount = avkSubmitCount - 1 : EndIf
  ProcedureReturn 1
EndProcedure

CompilerEndIf
