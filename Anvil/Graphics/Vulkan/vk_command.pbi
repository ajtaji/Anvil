; ======================================================================
;  Vulkan command recording and queue submission -- portable engine
; ======================================================================
; SPDX-License-Identifier: MIT
;
; Target-neutral. It records a command stream, tracks what each command
; buffer assumes and leaves behind for every image it touches, retains
; every resource a submission references until that submission completes,
; and hands one closed draw or transfer job to the backend seam.
;
; Read from the Vulkan specification:
;   .../chapters/cmdbuffers.html      the five command-buffer states and
;                                     the rule that a recording error is
;                                     reported by vkEndCommandBuffer
;   .../chapters/synchronization.html image memory barriers, layout
;                                     transitions, queue-family ownership,
;                                     access and stage scopes
;   .../chapters/clears.html          vkCmdClearColorImage outside a
;                                     render pass: the permitted layouts,
;                                     the required usage, and the fact
;                                     that the clear value's components
;                                     are given in R, G, B, A order
;                                     whatever the image format is
; No implementation source was consulted or translated.
;
XIncludeFile "Anvil/Graphics/Vulkan/vk_sync.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_semaphore.pbi"

; Ops are drawn from ONE pool rather than reserved per command buffer, so
; running out of them is a real VK_ERROR_OUT_OF_HOST_MEMORY that a test
; can provoke, and so a hundred idle command buffers cost nothing.
#ANVIL_VK_MAX_OPS = 64
#ANVIL_VK_MAX_UPDATE_BYTES = 65536
#ANVIL_VK_MAX_CB_REFS = #ANVIL_VK_MAX_COLOR_LAYERS + #ANVIL_VK_MAX_IMAGES

; One shared pool holds every non-empty vkCmdDraw snapshot recorded by every
; command buffer. Native Neon has 4096 flat plus 2048 textured draw records.
; An immutable indexed outline uses two physical draws for one native draw.
; Thus 2 * 4096 flat + 2048 textured = 10240 bounded snapshots support the
; full combined native quota without per-command-buffer reservations.
XIncludeFile "Anvil/Graphics/Vulkan/vk_draw_limits.pbi"
#ANVIL_VK_RECORDED_DRAW_BYTES = 344

; Exactly 344 bytes on the AArch64 ABI. Pipeline, descriptor and buffer values
; remain generation-tagged Vulkan handles. They are deliberately not resolved
; to slots or addresses while recording: submission owns that later lifetime
; boundary. Binding count/strides and all other immutable graphics state remain
; pipeline-owned and therefore need not be duplicated in every snapshot.
Structure AnvilVkDynamicStencil Align #PB_Structure_AlignC
  compareMask.l[2]
  writeMask.l[2]
  reference.l[2]
  defined.i[2]
EndStructure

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

#ANVIL_VK_OP_NONE = 0
#ANVIL_VK_OP_BARRIER = 1
#ANVIL_VK_OP_CLEAR_COLOR = 2
#ANVIL_VK_OP_COPY_BUFFER_IMAGE = 3
#ANVIL_VK_OP_COPY_BUFFER = 4
#ANVIL_VK_OP_FILL_BUFFER = 5
#ANVIL_VK_OP_UPDATE_BUFFER = 6
#ANVIL_VK_OP_BUFFER_BARRIER = 7
#ANVIL_VK_OP_MEMORY_BARRIER = 8
#ANVIL_VK_OP_COPY_IMAGE = 9
#ANVIL_VK_OP_COPY_IMAGE_BUFFER = 10
#ANVIL_VK_OP_DISPATCH = 11
#ANVIL_VK_OP_BLIT_IMAGE = 12
#ANVIL_VK_OP_RENDER_CLEAR = 13
#ANVIL_VK_OP_CLEAR_DEPTH = 14
#ANVIL_VK_OP_PACKED_COPY = 15
#ANVIL_VK_OP_EVENT_SET = 16
#ANVIL_VK_OP_EVENT_RESET = 17
#ANVIL_VK_OP_EVENT_WAIT = 18
#ANVIL_VK_OP_DRAW_PASS = 19
#ANVIL_VK_OP_RESET_QUERIES = 20
#ANVIL_VK_OP_TIMESTAMP = 21
#ANVIL_VK_OP_COPY_QUERIES = 22
#ANVIL_VK_OP_BEGIN_QUERY = 23
#ANVIL_VK_OP_END_QUERY = 24
#ANVIL_VK_OP_RESOLVE_ATTACHMENT = 25
#ANVIL_VK_OP_MIP_TRANSFER = 26
Global Dim avkCbQueryPool.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbQueryIndex.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbQueryInPass.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]

Structure AnvilVkQueryCommand
  pool.i
  first.i
  count.i
  buffer.i
  offset.i
  stride.i
  flags.i
  inPass.i
EndStructure
Global Dim avkQueryOp.AnvilVkQueryCommand[#ANVIL_VK_MAX_OPS+1]
; A sequence of adjacent event writes at one stage shares its handle table.
; The byte stream retains the order and value of every write.
#ANVIL_VK_EVENT_WRITES_PER_OP = 1024
Global Dim avkOpEventWrites.i[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpEventStage.l[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpEventAction.a[(#ANVIL_VK_MAX_OPS+1)*#ANVIL_VK_EVENT_WRITES_PER_OP]
Global Dim avkOpEventCount.a[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpEvent.i[(#ANVIL_VK_MAX_OPS+1)*#ANVIL_VK_MAX_EVENTS]
Global Dim avkOpPacked.AnvilVkBackendPackedCopy[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpMipTransfer.AnvilVkBackendColorCopy[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpBlit.AnvilVkBackendBlit[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpResolveView.i[#ANVIL_VK_MAX_OPS+1]
; avkOpSourcePitch=1 marks the private CSD-write -> vertex-read barrier.
; It reuses the existing buffer-barrier op so normal in-flight retention applies.
#ANVIL_VK_PRIVATE_COMPUTE_VERTEX_BARRIER = 1
#ANVIL_VK_COMPUTE_INDIRECT_BARRIER = 2
#ANVIL_VK_COMPUTE_STORAGE_BARRIER = 3
#ANVIL_VK_COMPUTE_HOST_BARRIER = 4
#ANVIL_VK_BUFFER_TILED_RECT_TAG = -1 ; avkOpDstOffset marker for optimal buffer uploads
#ANVIL_VK_BUFFER_TILED_MICRO_TAG = -2 ; one-utile, byte-bounded optimal buffer upload
#ANVIL_VK_BUFFER_TILED_GRID_TAG = -3 ; at most two adjacent UIF tile rows and columns
#ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG = -4 ; at most four adjacent UIF tile rows and columns

; "the tracker does not know yet" for a layout inside a recording.
#ANVIL_VK_LAYOUT_UNKNOWN = -2
; "this command buffer imposes no entry layout on that image".
#ANVIL_VK_LAYOUT_ANY = -1

Global Dim avkOpLive.a[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpNext.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpKind.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpRef.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpDstRef.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpOldLayout.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpNewLayout.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpColor.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpClearLayerCount.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpBuffer.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpBufferOffset.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpDstBuffer.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpDstOffset.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpImageX.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpImageY.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpSourceBytes.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpSourcePitch.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpBufferPitch.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpRows.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpCopyGroup.i[#ANVIL_VK_MAX_OPS + 1]
; Each possible update operation owns the complete Vulkan 1.0 maximum so
; its source bytes survive caller mutation until reset or submission.
Global Dim avkOpUpdateData.a[#ANVIL_VK_MAX_OPS * #ANVIL_VK_MAX_UPDATE_BYTES]

Global Dim avkCbOpHead.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbOpTail.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbRefCount.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbFailCode.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbFailText.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

; Flattened [command buffer][reference] tables.
Global Dim avkRefImage.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkRefLayer.w[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkRefMip.a[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkRefSlot.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkRefEntry.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkRefCur.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkRefRenderLayout.l[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
Global Dim avkCbRenderRefCount.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]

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

Global Dim avkRecordedPass.AvkRecordedRenderPass[#ANVIL_VK_MAX_OPS+1]
Global Dim avkCbPassDrawStart.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbPassPreviousDraw.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]

; ----------------------------------------------------------------------
;  THE RECORDED DRAW.
;
;  A render pass with a draw in it is not a list of ops: it is one job,
;  and the state below is what that job is made of. It lives here, next
;  to the rest of the command-buffer state, so that avkCbClear() cannot
;  forget a piece of it - the one failure this engine has already had
;  once, on a table that lived somewhere else.
;
;  It is FILLED by vk_pipeline.pbi, which owns the pipeline objects and
;  the recording rules, and it is READ here at submit time. The two
;  procedures that bridge the two files are declared here and defined
;  there, the same seam shape the backend uses.
; ----------------------------------------------------------------------
Global Dim avkCbPipe.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
; Binding state is per command buffer. Each dispatch snapshots its operands in the op pool.
Global Dim avkCbComputePipe.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbComputeSet.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbComputeRecorded.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Structure AnvilVkRecordedCompute Align #PB_Structure_AlignC
  pipeline.i
  descriptorSet.i
  indirect.i
  indirectOffset.i
  groupsX.i
  groupsY.i
  groupsZ.i
  inputBase.i
  inputBuffer.i
  inputBytes.i
  outputBase.i
  outputBuffer.i
  outputBytes.i
  outputWrittenBytes.i
  items.i
EndStructure
Global Dim avkDispatch.AnvilVkRecordedCompute[#ANVIL_VK_MAX_OPS+1]
; ONE BOUND BUFFER PER BINDING. vkCmdBindVertexBuffers names a first
; binding and a count, so the state it sets is per binding and cannot be
; one buffer and one offset: a pipeline that reads position from binding
; zero and colour from binding one has two of each, at two strides.
Global Dim avkCbVtxBuf.i[(#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkCbVtxOffset.i[(#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * #ANVIL_VK_MAX_BINDINGS]
; Index-buffer binding is independent command-buffer state. A zero handle
; means no binding. Each non-empty indexed draw snapshots all three values.
Global Dim avkCbIndexBuf.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbIndexOffset.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbIndexType.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbSubpass.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbSecondaryContents.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbRpActive.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbRpDone.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbFb.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbFbHandle.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbRpHandle.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbClearWord.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbClearHigh.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbLoadColor.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbDrawCount.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbDrawFirst.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbDrawVerts.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
#ANVIL_VK_CB_SET_SLOTS = (#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * #ANVIL_VK_MAX_BOUND_SETS
#ANVIL_VK_CB_PREFIX_SLOTS = #ANVIL_VK_CB_SET_SLOTS * #ANVIL_VK_MAX_BOUND_SETS
; Each set retains an immutable prefix from the layout used to bind it.
; Layout handles themselves can be destroyed following recording.
Global Dim avkCbDescSet.i[#ANVIL_VK_CB_SET_SLOTS]
Global Dim avkCbDescSetCount.i[#ANVIL_VK_CB_SET_SLOTS]
Global Dim avkCbDescPushBytes.i[#ANVIL_VK_CB_SET_SLOTS]
Global Dim avkCbDescBindingCount.i[#ANVIL_VK_CB_PREFIX_SLOTS]
Global Dim avkCbDescType.i[#ANVIL_VK_CB_PREFIX_SLOTS * #ANVIL_VK_MAX_SET_BINDINGS]
Global Dim avkCbDescStages.i[#ANVIL_VK_CB_PREFIX_SLOTS * #ANVIL_VK_MAX_SET_BINDINGS]
Global Dim avkCbDescImmutableSampler.i[#ANVIL_VK_CB_PREFIX_SLOTS * #ANVIL_VK_MAX_SET_BINDINGS]

Procedure.i avkGraphicsSetSlot(c.i,setNumber.i)
  ProcedureReturn c + setNumber * (#ANVIL_VK_MAX_COMMAND_BUFFERS + 1)
EndProcedure


; A recording may initialize the four fragment words in any order.
#ANVIL_VK_PUSH_BYTES = 16
#ANVIL_VK_ALL_PUSH_WORDS = (1 << (#ANVIL_VK_PUSH_BYTES / 4)) - 1
Global Dim avkCbPushMask.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbPushWord.i[(#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * 4]
Global Dim avkCbPushFrom.a[(#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * 4]    ; the push range of the layout that supplied the word, or 0
; Dynamic viewport geometry and depth are snapshotted together per draw.
Global Dim avkCbStencil.AnvilVkDynamicStencil[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbDepthBoundsMin.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbDepthBoundsMax.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbBiasSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbBiasConstant.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbBiasSlope.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbBlendSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbBlendConstants01.q[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbBlendConstants23.q[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbLineWidthSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportX.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportY.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportW.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportH.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportDepth.q[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
; Dynamic scissor is command-buffer state, independent of the pipeline bind.
; A reset clears the supplied bit; each non-empty dynamic-scissor draw copies
; these four values into its immutable recorded-draw slot.
Global Dim avkCbScissorSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorX.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorY.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorW.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorH.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

; Slot zero is the null link. The live slots are 1..4096 and move between one
; deterministic free chain and at most one command-buffer chain. Allocation
; and append are O(1); clear validates the owned chain before splicing it back.
Global Dim avkRecordedDraw.AnvilVkRecordedDraw[#ANVIL_VK_MAX_RECORDED_DRAWS + 1]

Procedure.i avkRecordedGraphicsSet(draw.i,setNumber.i)
  If setNumber=0 : ProcedureReturn avkRecordedDraw[draw]\descriptorSet : EndIf
  ProcedureReturn avkRecordedDraw[draw]\extraDescriptorSet[setNumber-1]
EndProcedure

Global Dim avkCbDrawHead.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbDrawTail.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global avkRecordedDrawFreeHead.i = 0
Global avkRecordedDrawFreeCount.i = 0
Global avkRecordedDrawPoolReady.i = 0

Declare.i avkPipeSlot(h.i)
Declare.i AnvilVkPipelineBindingCount(pipe.i)
Declare.i avkPipePublicBinding(pipe.i,binding.i)
Declare.i avkRenderOpsPreflight(c.i,validateDraws.i)
Declare.i avkResolveViewRef(view.i,deviceSlot.i,delta.i)
Declare avkDrawListRetain(c.i)
Declare avkDrawListRelease(c.i)
Declare avkDrawListDiscard()
Declare.i avkSubmitRenderSlice(op.i,*more)
Declare avkRenderPassRefs(c.i,delta.i)
Declare.i avkCopyBufferResolve(buffer.i, deviceSlot.i, offset.i, bytes.i, *baseOut)
Declare.i AnvilVkBufferSize(buffer.i)
Declare.i avkTransferBufferResolve(buffer.i, deviceSlot.i, usage.i, offset.i, bytes.i, *baseOut)
Declare.i avkBufferBarrierResolve(buffer.i, deviceSlot.i, offset.i, bytes.i, *actualBytes)
Declare avkCopyBufferRetain(c.i)
Declare avkCopyBufferRelease(c.i)
Declare avkCbFail(c.i, code.i, text.i)
Declare.i avkCbRef(c.i,image.i,s.i)
Declare.i avkCbLayerRef(c.i,image.i,s.i,layer.i)
Declare.i avkCbMipRef(c.i,image.i,s.i,layer.i,level.i)
Declare.i avkRefClaim(c.i, k.i, claim.i)
Declare.i avkOpAppend(c.i, kind.i)
Declare.i avkImageRowsOverlap(a.i, aPitch.i, aBytes.i, aRows.i, b.i, bPitch.i, bBytes.i, bRows.i)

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
  While s <= #ANVIL_VK_MAX_RECORDED_DRAWS
    If s < #ANVIL_VK_MAX_RECORDED_DRAWS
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
  avkRecordedDrawFreeCount = #ANVIL_VK_MAX_RECORDED_DRAWS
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
  If avkCbDrawCount[c] < 0 Or avkCbDrawCount[c] >= #ANVIL_VK_MAX_RECORDED_DRAWS
    ProcedureReturn -1
  EndIf
  If (avkCbDrawCount[c] = 0 And (avkCbDrawHead[c] <> 0 Or avkCbDrawTail[c] <> 0)) Or (avkCbDrawCount[c] > 0 And (avkCbDrawHead[c] = 0 Or avkCbDrawTail[c] = 0))
    ProcedureReturn -1
  EndIf
  s = avkRecordedDrawFreeHead
  If s < 1 Or s > #ANVIL_VK_MAX_RECORDED_DRAWS Or avkRecordedDrawFreeCount < 1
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
    avkRecordedDraw[s]\pushWord[k]=avkCbPushWord[c*4+k] & $FFFFFFFF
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
  If avkCbDrawCount[c] < 0 Or avkCbDrawCount[c] >= #ANVIL_VK_MAX_RECORDED_DRAWS
    ProcedureReturn -1
  EndIf
  If (avkCbDrawCount[c] = 0 And (avkCbDrawHead[c] <> 0 Or avkCbDrawTail[c] <> 0)) Or (avkCbDrawCount[c] > 0 And (avkCbDrawHead[c] = 0 Or avkCbDrawTail[c] = 0))
    ProcedureReturn -1
  EndIf
  s = avkRecordedDrawFreeHead
  If s < 1 Or s > #ANVIL_VK_MAX_RECORDED_DRAWS Or avkRecordedDrawFreeCount < 1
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
  If count < 1 Or count > #ANVIL_VK_MAX_RECORDED_DRAWS
    ProcedureReturn 0
  EndIf
  If avkCbDrawHead[c] < 1 Or avkCbDrawHead[c] > #ANVIL_VK_MAX_RECORDED_DRAWS Or avkCbDrawTail[c] < 1 Or avkCbDrawTail[c] > #ANVIL_VK_MAX_RECORDED_DRAWS
    ProcedureReturn 0
  EndIf
  s = avkCbDrawHead[c]
  seen = 0
  While seen < count
    If s < 1 Or s > #ANVIL_VK_MAX_RECORDED_DRAWS : ProcedureReturn 0 : EndIf
    n = avkRecordedDraw[s]\next
    seen = seen + 1
    If seen = count
      If s <> avkCbDrawTail[c] Or n <> 0 : ProcedureReturn 0 : EndIf
    Else
      If n < 1 Or n > #ANVIL_VK_MAX_RECORDED_DRAWS : ProcedureReturn 0 : EndIf
    EndIf
    s = n
  Wend
  If avkRecordedDrawFreeCount < 0 Or avkRecordedDrawFreeCount > (#ANVIL_VK_MAX_RECORDED_DRAWS - count)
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

; The single outstanding submission.
Global avkFlightActive.i = 0
Global avkFlightWaitingForEvents.i
Global avkFlightClearLayerOffset.i
Global avkFlightRenderOp.i, avkFlightLayer.i, avkFlightLayerDrawIndex.i, avkFlightLayerStarted.i
Global avkFlightNextOp.i
Global avkFlightCb.i = 0
Global avkFlightFence.i = 0
Global avkFlightSemaphoreReservation.i = 0
Global avkFlightGpuLeaseHeld.i = 0
Global avkFlightBackendAttempted.i = 0
Global avkFlightQuarantined.i = 0
Global avkBatchCount.i, avkBatchNext.i, avkBatchCurrent.i, avkBatchQueue.i
Global avkBatchFence.i, avkBatchSemaphores.i, avkBatchChecking.i, avkBatchCheckIndex.i
Global avkBatchScratchBytes.i, avkBatchScratch.i
Global Dim avkBatchLostDevice.i[#ANVIL_VK_MAX_DEVICES+1]
Global Dim avkBatchCommands.i[#ANVIL_VK_MAX_COMMAND_BUFFERS]
Global Dim avkBatchRemaining.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkBatchLayouts.l[#ANVIL_VK_SUBRESOURCE_COUNT]
Global avkQueuedCount.i
Declare.i avkQueueAdvance()
Declare avkQueueDiscard()
Declare.i avkBatchAdvance()
Declare.i avkBatchAbort(rc.i)
Procedure.i avkQueueMipLayout(s.i,layer.i,level.i)
  s=avkSubresourceIndex(s,layer,level)
  If avkBatchChecking : ProcedureReturn avkBatchLayouts[s] : EndIf
  ProcedureReturn avkImgLayout[s]
EndProcedure

Procedure.i avkQueueLayerLayout(s.i,layer.i)
  ProcedureReturn avkQueueMipLayout(s,layer,0)
EndProcedure

Procedure.i avkQueueImageLayout(s.i)
  ProcedureReturn avkQueueLayerLayout(s,0)
EndProcedure

Procedure avkFreeSubmitScratch(s.i)
  If s And s<>avkBatchScratch : avkInternalFree(s) : EndIf
EndProcedure

Global avkFlightComputeScratch.i = 0
Global avkSubmitCount.i = 0
Global avkCompleteCount.i = 0

Structure AnvilVkComputeFlightPlan Align #PB_Structure_AlignC
  pipelineSlot.i
  setSlot.i
  inputBufferSlot.i
  outputBufferSlot.i
  inputBuffer.i
  outputBuffer.i
  inputMemorySlot.i
  outputMemorySlot.i
  inputBase.i
  inputBytes.i
  outputBase.i
  outputBytes.i
  outputWrittenBytes.i
  groupsX.i
  items.i
EndStructure
Declare.i avkComputeFlightPreflight(deviceSlot.i, pipeline.i, set.i, groupsX.i, groupsY.i, groupsZ.i, *out.AnvilVkComputeFlightPlan)
Declare.i avkComputeFlightIr(pipelineSlot.i)
Declare avkComputeFlightRefs(c.i, delta.i)
Declare.i avkFlightDispatch(deviceSlot.i, op.i)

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

Procedure avkOpsRelease(c.i)
  Define o.i
  Define n.i
  o = avkCbOpHead[c]
  While o <> 0
    n = avkOpNext[o]
    avkOpLive[o] = 0
    avkOpNext[o] = 0
    avkOpKind[o] = #ANVIL_VK_OP_NONE
    avkOpBuffer[o] = 0
    avkOpBufferOffset[o] = 0
    avkOpDstBuffer[o] = 0
    avkOpDstOffset[o] = 0
    avkOpImageX[o] = 0
    avkOpImageY[o] = 0
    avkOpSourceBytes[o] = 0
    avkOpSourcePitch[o] = 0
    avkOpBufferPitch[o] = 0
    avkOpRows[o] = 0
    avkOpCopyGroup[o] = 0
    o = n
  Wend
  avkCbOpHead[c] = 0
  avkCbOpTail[c] = 0
EndProcedure

; A complete VkBufferCopy array is validated before any region is appended.
; All source regions must be disjoint from every destination region, and
; destination regions must be mutually disjoint within this one Vulkan call.
; Separate commands remain ordered and may use an earlier command's output.
Procedure AnvilVkCmdCopyBuffer(commandBuffer.i, srcBuffer.i, dstBuffer.i, regionCount.i, *regions.VkBufferCopy)
  Define c.i
  Define d.i
  Define o.i
  Define i.i
  Define j.i
  Define freeOps.i
  Define sourceBase.i
  Define destinationBase.i
  Define source.i
  Define destination.i
  Define priorSource.i
  Define priorDestination.i
  Define *r.VkBufferCopy
  Define *prior.VkBufferCopy
  c = avkCmdSlot(commandBuffer)
  If c = 0
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBuffer requires a recording command buffer outside a render pass (Anvil code -20004, wrong recording state); begin recording and end the pass first.")
    ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TRANSFER) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdCopyBuffer requires a backend that executes buffer transfers (Anvil code -20005, unsupported transfer); choose a transfer-capable device before recording this command.")
    ProcedureReturn
  EndIf
  If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyBuffer has more regions than the command pool can retain (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); split the transfer across command buffers.")
    ProcedureReturn
  EndIf
  freeOps = 0
  o = 1
  While o <= #ANVIL_VK_MAX_OPS
    If avkOpLive[o] = 0 : freeOps = freeOps + 1 : EndIf
    o = o + 1
  Wend
  If freeOps < regionCount
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdCopyBuffer cannot retain every region in the shared command pool (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); reset unused command buffers.")
    ProcedureReturn
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  sourceBase = AnvilVkBufferAddress(srcBuffer)
  destinationBase = AnvilVkBufferAddress(dstBuffer)
  i = 0
  While i < regionCount
    *r = *regions + (i * SizeOf(VkBufferCopy))
    If *r\size < 1 Or *r\srcOffset < 0 Or *r\dstOffset < 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBuffer requires positive sizes and non-negative offsets (Anvil code -20001, invalid VkBufferCopy); correct every region before recording.")
      ProcedureReturn
    EndIf
    If avkTransferBufferResolve(srcBuffer, d, #VK_BUFFER_USAGE_TRANSFER_SRC_BIT, *r\srcOffset, *r\size, @source) = 0 Or avkTransferBufferResolve(dstBuffer, d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, *r\dstOffset, *r\size, @destination) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdCopyBuffer needs live, bound, same-device transfer buffers covering every region (Anvil code -20004, invalid buffer); repair the bindings or ranges.")
      ProcedureReturn
    EndIf
    If source < destination + *r\size And destination < source + *r\size
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBuffer source and destination memory ranges overlap (Anvil code -20001, overlapping copy); use disjoint regions as Vulkan requires.")
      ProcedureReturn
    EndIf
    j = 0
    While j < i
      *prior = *regions + (j * SizeOf(VkBufferCopy))
      priorSource = sourceBase + *prior\srcOffset
      priorDestination = destinationBase + *prior\dstOffset
      If source < priorDestination + *prior\size And priorDestination < source + *r\size
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBuffer has a source region overlapping an earlier destination region (Anvil code -20001, overlapping copy); every source and destination region in one call must be disjoint.")
        ProcedureReturn
      EndIf
      If destination < priorSource + *prior\size And priorSource < destination + *r\size
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBuffer has a destination region overlapping an earlier source region (Anvil code -20001, overlapping copy); every source and destination region in one call must be disjoint.")
        ProcedureReturn
      EndIf
      If destination < priorDestination + *prior\size And priorDestination < destination + *r\size
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBuffer has two overlapping destination regions (Anvil code -20001, overlapping destinations); each destination byte may be written only once in one call.")
        ProcedureReturn
      EndIf
      j = j + 1
    Wend
    i = i + 1
  Wend
  i = 0
  While i < regionCount
    *r = *regions + (i * SizeOf(VkBufferCopy))
    o = avkOpAppend(c, #ANVIL_VK_OP_COPY_BUFFER)
    If o = 0
      avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool ran out of recorded-command storage while appending vkCmdCopyBuffer (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); reset the invalid command buffer.")
      ProcedureReturn
    EndIf
    avkOpBuffer[o] = srcBuffer
    avkOpBufferOffset[o] = *r\srcOffset
    avkOpDstBuffer[o] = dstBuffer
    avkOpDstOffset[o] = *r\dstOffset
    avkOpSourceBytes[o] = *r\size
    i = i + 1
  Wend
EndProcedure

; A fill is a transfer into one bound coherent buffer. VK_WHOLE_SIZE is
; rounded down to complete four-byte words, as required by core Vulkan.
Procedure AnvilVkCmdFillBuffer(commandBuffer.i, dstBuffer.i, dstOffset.i, size.i, data.i)
  Define c.i
  Define d.i
  Define bytes.i
  Define targetSize.i
  Define destination.i
  Define o.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdFillBuffer requires a recording command buffer outside a render pass (Anvil code -20004, wrong recording state); begin recording and end the pass first.")
    ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TRANSFER) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdFillBuffer requires a backend that executes buffer transfers (Anvil code -20005, unsupported transfer); choose a transfer-capable device before recording this command.")
    ProcedureReturn
  EndIf
  targetSize = AnvilVkBufferSize(dstBuffer)
  If dstOffset < 0 Or (dstOffset % 4) <> 0 Or dstOffset >= targetSize
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdFillBuffer requires a four-byte aligned offset inside the destination buffer (Anvil code -20001, invalid offset); correct the offset and buffer.")
    ProcedureReturn
  EndIf
  If size = #VK_WHOLE_SIZE
    bytes = ((targetSize - dstOffset) / 4) * 4
  Else
    bytes = size
    If bytes < 1 Or (bytes % 4) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdFillBuffer requires a positive four-byte multiple or VK_WHOLE_SIZE (Anvil code -20001, invalid size); correct the fill range.")
      ProcedureReturn
    EndIf
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  ; A whole-size range can round to zero. Validate the destination's owner,
  ; usage and binding with one byte, then record no write.
  If bytes = 0
    If avkTransferBufferResolve(dstBuffer, d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, dstOffset, 1, @destination) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdFillBuffer needs a live, bound same-device transfer-destination buffer (Anvil code -20004, invalid buffer); bind the buffer and set TRANSFER_DST usage.")
    EndIf
    ProcedureReturn
  EndIf
  If avkTransferBufferResolve(dstBuffer, d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, dstOffset, bytes, @destination) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdFillBuffer needs a live, bound same-device transfer-destination buffer covering the complete range (Anvil code -20004, invalid buffer); repair the binding or range.")
    ProcedureReturn
  EndIf
  o = avkOpAppend(c, #ANVIL_VK_OP_FILL_BUFFER)
  If o = 0
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool ran out of recorded-command storage for vkCmdFillBuffer (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); reset unused command buffers.")
    ProcedureReturn
  EndIf
  avkOpBuffer[o] = dstBuffer
  avkOpBufferOffset[o] = dstOffset
  avkOpSourceBytes[o] = bytes
  avkOpColor[o] = data & $FFFFFFFF
EndProcedure

; vkCmdUpdateBuffer copies pData at recording time. The operation's slot owns
; a private 64 KiB maximum payload; reset releases the slot for reuse.
Procedure AnvilVkCmdUpdateBuffer(commandBuffer.i, dstBuffer.i, dstOffset.i, dataSize.i, *pData)
  Define c.i
  Define d.i
  Define destination.i
  Define o.i
  Define i.i
  Define *payload
  c = avkCmdSlot(commandBuffer)
  If c = 0
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdUpdateBuffer requires a recording command buffer outside a render pass (Anvil code -20004, wrong recording state); begin recording and end the pass first.")
    ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TRANSFER) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdUpdateBuffer requires a backend that executes buffer transfers (Anvil code -20005, unsupported transfer); choose a transfer-capable device before recording this command.")
    ProcedureReturn
  EndIf
  If dstOffset < 0 Or (dstOffset % 4) <> 0 Or dataSize < 1 Or dataSize > #ANVIL_VK_MAX_UPDATE_BYTES Or (dataSize % 4) <> 0 Or *pData = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdUpdateBuffer needs a four-byte aligned destination, a non-null source, and a positive four-byte multiple of at most 65536 bytes (Anvil code -20001, invalid update); correct the arguments.")
    ProcedureReturn
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If avkTransferBufferResolve(dstBuffer, d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, dstOffset, dataSize, @destination) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdUpdateBuffer needs a live, bound same-device transfer-destination buffer covering the complete range (Anvil code -20004, invalid buffer); repair the binding or range.")
    ProcedureReturn
  EndIf
  o = avkOpAppend(c, #ANVIL_VK_OP_UPDATE_BUFFER)
  If o = 0
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool ran out of recorded-command storage for vkCmdUpdateBuffer (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); reset unused command buffers.")
    ProcedureReturn
  EndIf
  *payload = @avkOpUpdateData[(o - 1) * #ANVIL_VK_MAX_UPDATE_BYTES]
  i = 0
  While i < dataSize
    PokeA(*payload + i, PeekA(*pData + i))
    i = i + 1
  Wend
  avkOpBuffer[o] = dstBuffer
  avkOpBufferOffset[o] = dstOffset
  avkOpSourceBytes[o] = dataSize
EndProcedure

; One complete BGRA8 region uses TFU for an optimal destination. A bounded
; array of linear regions uses guarded DMA rows. The command captures handles
; and immutable region values here;
; the queue resolves and validates the live resources again before retaining
; them, as Vulkan lifetime belongs to submission rather than recording.
Declare.i avkRefAddress(index.i)
XIncludeFile "Anvil/Graphics/Vulkan/vk_packed_depth_transfer.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_mip_transfer.pbi"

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
  freeOps = 0
  For o = 1 To #ANVIL_VK_MAX_OPS
    If avkOpLive[o] = 0 : freeOps = freeOps + 1 : EndIf
  Next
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

; A complete bounded VkImageCopy array is validated before recording.
; Linear rectangles use guarded DMA; whole-image optimal transfers use TFU
; for tiled destinations. Partial linear-to-optimal and optimal-to-linear
; rectangles use guarded 2D DMA.
; The stream is preflighted before submission writes any image byte.
Procedure.i avkRefAddress(index.i)
  ProcedureReturn avkImageSubresourceAddress(avkRefImage[index],avkRefLayer[index],avkRefMip[index])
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

#ANVIL_VK_TRANSFER_BLIT = 0
#ANVIL_VK_TRANSFER_RESOLVE = 1
#ANVIL_VK_TRANSFER_RAW_COPY = 2
Procedure avkRecordImageBlit(commandBuffer.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,count.i,*regions.VkImageBlit,filter.i,transferMode.i)
  Protected c.i=avkCmdSlot(commandBuffer),src.i,dst.i,i.i,k.i,o.i,freeOps.i,srcRef.i,dstRef.i
  Protected layer.i
  Protected *r.VkImageBlit
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdBlitImage requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] Or avkCbComputeRecorded[c]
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
  For o=1 To #ANVIL_VK_MAX_OPS : If avkOpLive[o]=0 : freeOps=freeOps+1 : EndIf : Next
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
  Protected Dim boxes.VkImageBlit[#ANVIL_VK_MAX_OPS]
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"A multisample transfer requires a live command buffer.") : ProcedureReturn : EndIf
  If src=0 Or dst=0 Or *regions=0 Or count<1 Or count>#ANVIL_VK_MAX_OPS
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
  freeOps = 0
  For o = 1 To #ANVIL_VK_MAX_OPS
    If avkOpLive[o] = 0 : freeOps = freeOps + 1 : EndIf
  Next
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
  freeOps = 0
  For o = 1 To #ANVIL_VK_MAX_OPS
    If avkOpLive[o] = 0 : freeOps = freeOps + 1 : EndIf
  Next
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

; Return a command buffer to the initial state: no ops, no references, no
; recorded failure. Every reset path goes through this one procedure, so
; a new piece of per-buffer state cannot be forgotten by one of them.
Procedure avkResetRecordingBindings(c.i)
  Define k.i
  avkCbPipe[c] = 0
  avkCbComputePipe[c] = 0 : avkCbComputeSet[c] = 0
  k = 0
  While k < #ANVIL_VK_VERTEX_BINDING_SLOTS
    avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + k] = 0
    avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + k] = 0
    k = k + 1
  Wend
  avkCbIndexBuf[c] = 0
  avkCbIndexOffset[c] = 0
  avkCbIndexType[c] = 0
  For k=0 To #ANVIL_VK_MAX_BOUND_SETS-1
    avkCbDescSet[avkGraphicsSetSlot(c,k)]=0
    avkCbDescSetCount[avkGraphicsSetSlot(c,k)]=0
  Next
  avkCbDescBindingCount[c] = 0
  avkCbDescPushBytes[c] = 0
  avkCbPushMask[c] = 0
  avkCbScissorSet[c] = 0
  avkCbStencil[c]\defined[0]=0 : avkCbStencil[c]\defined[1]=0
  avkCbDepthBoundsMin[c]=0 : avkCbDepthBoundsMax[c]=0
  avkCbBiasSet[c] = 0
  avkCbBlendSet[c] = 0
  avkCbLineWidthSet[c] = 0
  avkCbViewportSet[c] = 0
  avkCbScissorX[c] = 0
  avkCbScissorY[c] = 0
  avkCbScissorW[c] = 0
  avkCbScissorH[c] = 0
  k = 0
  While k < #ANVIL_VK_MAX_SET_BINDINGS
    avkCbDescType[(c * #ANVIL_VK_MAX_SET_BINDINGS) + k] = -1
    avkCbDescStages[(c * #ANVIL_VK_MAX_SET_BINDINGS) + k] = 0
    avkCbDescImmutableSampler[(c * #ANVIL_VK_MAX_SET_BINDINGS) + k] = 0
    k = k + 1
  Wend
  k = 0
  While k < 4
    avkCbPushWord[(c * 4) + k] = 0
    avkCbPushFrom[(c * 4) + k] = 0
    k = k + 1
  Wend
EndProcedure

Procedure.i avkCbClear(c.i)
  Define k.i
  If avkRecordedDrawRelease(c) = 0
    avkCmdState[c] = #ANVIL_VK_CB_INVALID
    avkFault(#VK_ERROR_INITIALIZATION_FAILED, "the command buffer's recorded-draw chain is inconsistent (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no draw slot was returned and the command buffer was invalidated. This is an internal ownership fault, not an application recording error.")
    ProcedureReturn 0
  EndIf
  avkSecondaryClearLinks(c)
  avkOpsRelease(c)
  k = 0
  While k < #ANVIL_VK_MAX_CB_REFS
    avkRefImage[avkRefIndex(c, k)] = 0
    avkRefSlot[avkRefIndex(c, k)] = 0
    avkRefEntry[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_ANY
    avkRefCur[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_UNKNOWN
    k = k + 1
  Wend
  avkCbRefCount[c] = 0 : avkCbRenderRefCount[c] = 0
  avkCbPassDrawStart[c]=0 : avkCbPassPreviousDraw[c]=0
  avkCbFailCode[c] = #ANVIL_VK_OK
  avkCbFailText[c] = 0
  avkCmdBeginFlags[c] = 0
  avkCmdOps[c] = 0
  avkCmdState[c] = #ANVIL_VK_CB_INITIAL
  avkCbComputeRecorded[c] = 0
  avkCbQueryPool[c]=0 : avkCbQueryIndex[c]=0 : avkCbQueryInPass[c]=0
  avkCbSubpass[c] = 0
  avkCbSecondaryContents[c] = 0
  avkCbRpActive[c] = 0
  avkCbRpDone[c] = 0
  avkCbFb[c] = 0
  avkCbFbHandle[c] = 0
  avkCbRpHandle[c] = 0
  avkCbClearWord[c] = 0 : avkCbClearHigh[c] = 0
  avkCbLoadColor[c] = 0
  avkCbDrawCount[c] = 0
  avkCbDrawFirst[c] = 0
  avkCbDrawVerts[c] = 0
  avkResetRecordingBindings(c)
  ProcedureReturn 1
EndProcedure

; A RECORDING ERROR DOES NOT RETURN. vkCmd* commands are void, so the
; specification's answer is that the command buffer becomes invalid and
; vkEndCommandBuffer reports the failure. That is exactly what happens
; here, and the sentence is kept so a caller can print it.
Procedure avkCbFail(c.i, code.i, text.i)
  If avkCbFailCode[c] = #ANVIL_VK_OK
    avkCbFailCode[c] = code
    avkCbFailText[c] = text
  EndIf
  avkCmdState[c] = #ANVIL_VK_CB_INVALID
  avkFault(code, text)
EndProcedure

Procedure.i AnvilVkCommandBufferFailureText(commandBuffer.i)
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkCbFailText[c]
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

Procedure.i avkCbLayerRef(c.i,image.i,s.i,layer.i)
  ProcedureReturn avkCbMipRef(c,image,s,layer,0)
EndProcedure

Procedure.i avkCbRef(c.i,image.i,s.i)
  ProcedureReturn avkCbMipRef(c,image,s,0,0)
EndProcedure

Procedure.i avkOpAppend(c.i, kind.i)
  Define o.i
  o = 1
  While o <= #ANVIL_VK_MAX_OPS And avkOpLive[o] <> 0 : o = o + 1 : Wend
  If o > #ANVIL_VK_MAX_OPS : ProcedureReturn 0 : EndIf
  avkOpLive[o] = 1
  avkOpNext[o] = 0
  avkOpKind[o] = kind
  If avkCbOpHead[c] = 0
    avkCbOpHead[c] = o
  Else
    avkOpNext[avkCbOpTail[c]] = o
  EndIf
  avkCbOpTail[c] = o
  avkCmdOps[c] = avkCmdOps[c] + 1
  ProcedureReturn o
EndProcedure

; Round binary32 to UNORM8 or UNORM16 without requiring the floating-point unit.
; The significand times either maximum fits in a 64-bit integer.
Procedure.i avkUnormFromF32Bits(bits.i, maximum.i)
  Define exp.i
  Define man.i
  Define shift.i
  Define n.i
  Define r.i
  bits = bits & $FFFFFFFF
  If (bits >> 31) <> 0 : ProcedureReturn 0 : EndIf          ; negative, or -0
  exp = (bits >> 23) & $FF
  man = bits & $7FFFFF
  If exp = $FF
    ; An infinity clamps to 1.0; a NaN has no defined colour, so it is
    ; taken as 0 rather than as whatever its payload happens to be.
    If man <> 0 : ProcedureReturn 0 : EndIf
    ProcedureReturn maximum
  EndIf
  If exp = 0 : ProcedureReturn 0 : EndIf                    ; zero or subnormal
  If exp >= 127 : ProcedureReturn maximum : EndIf               ; 1.0 or greater
  shift = 150 - exp                                         ; 24 .. 149
  If shift > 48 : ProcedureReturn 0 : EndIf                 ; below half a UNORM24 step
  n = ($800000 | man) * maximum
  r = (n + (1 << (shift - 1))) >> shift
  If r > maximum : r = maximum : EndIf
  ProcedureReturn r
EndProcedure

Procedure.i avkUnorm8FromF32Bits(bits.i)
  ProcedureReturn avkUnormFromF32Bits(bits, 255)
EndProcedure

; ----------------------------------------------------------------------
;  COMMAND BUFFER LIFECYCLE
; ----------------------------------------------------------------------
Procedure.i AnvilVkCommandBufferBegin(commandBuffer.i, flags.i)
  Define c.i
  Define id.i=avkCommandHandle(commandBuffer)
  If id=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  c=avkHandleRecord[id]
  If c And avkEffectiveCommandState(c) = #ANVIL_VK_CB_PENDING
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkBeginCommandBuffer was called on a command buffer that is still executing (Anvil code -20004, command buffer pending); wait on the submission's fence with vkWaitForFences before recording into it again.")
  EndIf
  If c And avkCmdState[c] <> #ANVIL_VK_CB_INITIAL
    If avkCmdState[c] = #ANVIL_VK_CB_RECORDING Or (avkPoolFlags[avkCmdPool[c]] & #VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "Implicit command buffer reset requires an individual-reset pool and a completed command buffer.")
    EndIf
  EndIf
  If (flags & (~(#VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT | #VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT | #VK_COMMAND_BUFFER_USAGE_SIMULTANEOUS_USE_BIT))) <> 0
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If avkHandleLevel[id] = #VK_COMMAND_BUFFER_LEVEL_PRIMARY And (flags & #VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT) <> 0
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  c=avkAcquireCommandRecord(id)
  If c=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  If avkCbClear(c) = 0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
  avkCmdBeginFlags[c] = flags
  avkCmdState[c] = #ANVIL_VK_CB_RECORDING
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Supported CSD jobs always clean their writes and finish before later work
; or a host fence completes. These dependencies may therefore surround the
; dispatch, even when only part of a buffer participates in the dependency.
Procedure.i avkOnlyComputeOps(c.i)
  Define o.i = avkCbOpHead[c]
  While o <> 0
    Select avkOpKind[o]
      Case #ANVIL_VK_OP_BEGIN_QUERY, #ANVIL_VK_OP_END_QUERY, #ANVIL_VK_OP_TIMESTAMP, #ANVIL_VK_OP_RESET_QUERIES, #ANVIL_VK_OP_COPY_QUERIES, #ANVIL_VK_OP_DISPATCH, #ANVIL_VK_OP_EVENT_SET, #ANVIL_VK_OP_EVENT_RESET, #ANVIL_VK_OP_EVENT_WAIT, #ANVIL_VK_OP_BUFFER_BARRIER, #ANVIL_VK_OP_MEMORY_BARRIER
        ; Each supported dispatch completes its reads and writes before the cursor advances.
      Default
        ProcedureReturn 0
    EndSelect
    o=avkOpNext[o]
  Wend
  ProcedureReturn 1
EndProcedure

Procedure.i AnvilVkCommandBufferEnd(commandBuffer.i)
  Define c.i
  Define k.i
  c = avkCmdSlot(commandBuffer)
  If c=0
    If avkCommandHandle(commandBuffer) : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    ProcedureReturn #ANVIL_VK_ERR_HANDLE
  EndIf
  If avkCmdState[c] = #ANVIL_VK_CB_INVALID And avkCbFailCode[c] <> #ANVIL_VK_OK
    ; The recording failed earlier. Report it now, which is the only
    ; place the specification gives a void vkCmd* a way to be heard.
    ProcedureReturn avkCbFailCode[c]
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkCbQueryPool[c] : avkCbFail(c,#ANVIL_VK_ERR_STATE,"End the active query before ending the command buffer.") : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkCmdLevel[c]=#VK_COMMAND_BUFFER_LEVEL_SECONDARY And (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT)
    avkCbRpActive[c]=0
  EndIf
  If avkCbRpActive[c] <> 0
    avkCmdState[c] = #ANVIL_VK_CB_INVALID
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkEndCommandBuffer was called inside a render pass (Anvil code -20004, render pass still open); the specification requires every vkCmdBeginRenderPass to be matched by a vkCmdEndRenderPass before the recording ends, and a pass left open would have had its store operation skipped.")
  EndIf
  k=avkCbOpHead[c]
  If avkCbComputeRecorded[c] <> 0 Or (k <> 0 And avkOpKind[k] = #ANVIL_VK_OP_BUFFER_BARRIER And avkOpSourcePitch[k] <> 0)
    If avkOnlyComputeOps(c)=0 Or avkCbDrawCount[c] <> 0 Or avkCbRpDone[c] <> 0
      avkCmdState[c] = #ANVIL_VK_CB_INVALID
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "This command buffer combines compute work with unsupported graphics or transfer commands.")
    EndIf
  EndIf
  ; A reference whose layout was never established inside the recording
  ; leaves the image exactly as it found it.
  k = 0
  While k < avkCbRefCount[c]
    If avkRefCur[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_UNKNOWN
      avkRefEntry[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_ANY
    EndIf
    k = k + 1
  Wend
  avkCmdState[c] = #ANVIL_VK_CB_EXECUTABLE
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkCommandBufferReset(commandBuffer.i, flags.i)
  Define c.i
  Define p.i
  Define id.i=avkCommandHandle(commandBuffer)
  If id=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  c=avkHandleRecord[id]
  If (flags & (~#VK_COMMAND_BUFFER_RESET_RELEASE_RESOURCES_BIT)) <> 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  p = avkHandlePool[id]
  If (avkPoolFlags[p] & #VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkResetCommandBuffer was called on a command buffer from a pool that was not created with VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT (Anvil code -20004, individual reset not allowed); reset the whole pool with vkResetCommandPool, or create the pool with that bit.")
  EndIf
  If c=0 : ProcedureReturn #VK_SUCCESS : EndIf
  If avkEffectiveCommandState(c) = #ANVIL_VK_CB_PENDING
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkResetCommandBuffer was called on a command buffer that is still executing (Anvil code -20004, command buffer pending); wait on the submission's fence with vkWaitForFences first.")
  EndIf
  If avkCbClear(c) = 0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
  avkReleaseCommandRecord(c)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkCommandPoolReset(device.i, pool.i, flags.i)
  Define d.i
  Define p.i
  Define c.i
  d = avkDevSlot(device)
  p = avkPoolSlot(pool)
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (flags & (~#VK_COMMAND_POOL_RESET_RELEASE_RESOURCES_BIT)) <> 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkPoolDev[p] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  c = 1
  While c <= #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkCmdLive[c] <> 0 And avkCmdPool[c] = p
      If avkEffectiveCommandState(c) = #ANVIL_VK_CB_PENDING
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkResetCommandPool was called while one of the pool's command buffers is still executing (Anvil code -20004, command buffer pending); no buffer in the pool was reset. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
      EndIf
    EndIf
    c = c + 1
  Wend
  c = 1
  While c <= #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkCmdLive[c] <> 0 And avkCmdPool[c] = p
      If avkCbClear(c) = 0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
      avkReleaseCommandRecord(c)
    EndIf
    c = c + 1
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkCommandBufferFree(device.i, pool.i, commandBuffer.i)
  Define d.i
  Define p.i
  Define c.i
  d = avkDevSlot(device)
  p = avkPoolSlot(pool)
  Define id.i=avkCommandHandle(commandBuffer)
  c=avkHandleRecord[id]
  If d = 0 Or p = 0 Or id = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkPoolDev[p] <> d Or avkHandlePool[id] <> p : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkEffectiveCommandState(c) = #ANVIL_VK_CB_PENDING
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkFreeCommandBuffers was called on a command buffer that is still executing (Anvil code -20004, command buffer pending); nothing was freed. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
  EndIf
  If c
    If avkCbClear(c) = 0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
    avkReleaseCommandRecord(c)
  EndIf
  avkReleaseCommandHandle(id)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkCommandPoolDestroy(device.i, pool.i)
  Define d.i
  Define p.i
  Define c.i
  d = avkDevSlot(device)
  p = avkPoolSlot(pool)
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkPoolDev[p] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  c = 1
  While c <= #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkCmdLive[c] <> 0 And avkCmdPool[c] = p
      If avkEffectiveCommandState(c) = #ANVIL_VK_CB_PENDING
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyCommandPool was called while one of the pool's command buffers is still executing (Anvil code -20004, command buffer pending); the pool was left alone. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
      EndIf
    EndIf
    c = c + 1
  Wend
  c = 1
  While c <= #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkCmdLive[c] <> 0 And avkCmdPool[c] = p
      If avkCbClear(c) = 0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
      avkReleaseCommandRecord(c)
    EndIf
    c = c + 1
  Wend
  Define id.i
  For id=1 To avkHandleHigh
    If avkHandlePool[id]=p : avkReleaseCommandHandle(id) : EndIf
  Next
  avkPoolLive[p] = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ----------------------------------------------------------------------
;  RECORDING
; ----------------------------------------------------------------------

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

XIncludeFile "Anvil/Graphics/Vulkan/vk_secondary.pbi"

Procedure.i avkStagesKnown(mask.i)
  If mask = 0 : ProcedureReturn 0 : EndIf
  If (mask & (~(#VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT | #VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT | #VK_PIPELINE_STAGE_TRANSFER_BIT | #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | #VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT | #VK_PIPELINE_STAGE_HOST_BIT | #VK_PIPELINE_STAGE_ALL_GRAPHICS_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT | #VK_PIPELINE_STAGE_VERTEX_INPUT_BIT | #VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | #VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT))) <> 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn 1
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

Procedure.i avkAccessKnown(access.i)
  ProcedureReturn avkStageAccessKnown(#VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, access)
EndProcedure

; The Pi releases CSD output to coherent memory on completion. Record the
; buffer generation and range so submission validates the dependency again.
Procedure.i AnvilVkCmdRecordComputeOutputBarrier(commandBuffer.i, srcStageMask.i, dstStageMask.i, *barrier.VkBufferMemoryBarrier)
  Define c.i, d.i, o.i, actualBytes.i, dstUsage.i, dstAccess.i, tag.i
  c = avkCmdSlot(commandBuffer)
  If c = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkOnlyComputeOps(c) = 0 Or avkCbDrawCount[c] <> 0 Or avkCbRpActive[c] <> 0 Or avkCbRpDone[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "Compute buffer barriers require a recording outside a render pass with no graphics or transfer operations.")
    ProcedureReturn #ANVIL_VK_ERR_STATE
  EndIf
  If avkBackendGpuLeaseRequired() = 0 Or avkBackendComputeScratchBytes() = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "private compute output barrier requires the leased GPU compute backend.")
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  Select dstStageMask
    Case #VK_PIPELINE_STAGE_VERTEX_INPUT_BIT
      dstUsage = #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT : dstAccess = #VK_ACCESS_VERTEX_ATTRIBUTE_READ_BIT
      tag = #ANVIL_VK_PRIVATE_COMPUTE_VERTEX_BARRIER
    Case #VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT
      dstUsage = #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT : dstAccess = #VK_ACCESS_INDIRECT_COMMAND_READ_BIT
      tag = #ANVIL_VK_COMPUTE_INDIRECT_BARRIER
    Case #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT
      dstUsage = #VK_BUFFER_USAGE_STORAGE_BUFFER_BIT : dstAccess = #VK_ACCESS_SHADER_READ_BIT
      tag = #ANVIL_VK_COMPUTE_STORAGE_BARRIER
    Case #VK_PIPELINE_STAGE_HOST_BIT
      dstUsage = #VK_BUFFER_USAGE_STORAGE_BUFFER_BIT : dstAccess = #VK_ACCESS_HOST_READ_BIT
      tag = #ANVIL_VK_COMPUTE_HOST_BARRIER
    Default
      avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"Compute output barriers support vertex, indirect command, compute storage and host reads.")
      ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndSelect
  If srcStageMask <> #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT Or *barrier = 0
    avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"A compute output dependency needs a compute source stage and a buffer barrier.")
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  If *barrier\sType <> #VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER Or *barrier\pNext <> 0 Or *barrier\srcAccessMask <> #VK_ACCESS_SHADER_WRITE_BIT Or *barrier\dstAccessMask <> dstAccess
    avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"Compute output barriers require shader writes and the destination stage's matching access.")
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  If Not (((*barrier\srcQueueFamilyIndex & $FFFFFFFF) = #VK_QUEUE_FAMILY_IGNORED And (*barrier\dstQueueFamilyIndex & $FFFFFFFF) = #VK_QUEUE_FAMILY_IGNORED) Or (*barrier\srcQueueFamilyIndex = #ANVIL_VK_QUEUE_FAMILY And *barrier\dstQueueFamilyIndex = #ANVIL_VK_QUEUE_FAMILY))
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "private compute output barrier cannot transfer queue-family ownership.")
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  d = avkPoolDev[avkCmdPool[c]]
  If avkBufferBarrierResolve(*barrier\buffer, d, *barrier\offset, *barrier\size, @actualBytes) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "private compute output barrier needs a live, bound same-device buffer and nonempty range.")
    ProcedureReturn #ANVIL_VK_ERR_STATE
  EndIf
  If avkTransferBufferResolve(*barrier\buffer, d, #VK_BUFFER_USAGE_STORAGE_BUFFER_BIT, *barrier\offset, actualBytes, 0) = 0 Or avkTransferBufferResolve(*barrier\buffer, d, dstUsage, *barrier\offset, actualBytes, 0) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "The buffer must support storage writes and the requested destination usage.")
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  o = avkOpAppend(c, #ANVIL_VK_OP_BUFFER_BARRIER)
  If o = 0
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool cannot retain the private compute output barrier.")
    ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY
  EndIf
  avkOpBuffer[o] = *barrier\buffer
  avkOpBufferOffset[o] = *barrier\offset
  avkOpSourceBytes[o] = actualBytes
  avkOpSourcePitch[o] = tag
  ProcedureReturn #VK_SUCCESS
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

; Each threshold is the least binary32 value at or above the sRGB decoding
; of (code + 0.5)/255. Search in linear light to round to the nearest code.
DataSection
avkSrgbThresholds:
  Data.l $391F22B4,$39EEB40E,$3A46EB61,$3A8B3E5E,$3AB3070B,$3ADACFB8,$3B014C33,$3B153089
  Data.l $3B2914DF,$3B3CF936,$3B50F2D1,$3B65FB9B,$3B7C3403,$3B89D060,$3B962333,$3BA314BD
  Data.l $3BB0A731,$3BBEDCB7,$3BCDB76D,$3BDD3967,$3BED64AF,$3BFE3B46,$3C07DF91,$3C10F91B
  Data.l $3C1A6B32,$3C2436C8,$3C2E5CC7,$3C38DE1A,$3C43BBA4,$3C4EF648,$3C5A8EE4,$3C668654
  Data.l $3C72DD71,$3C7F950F,$3C865702,$3C8D148F,$3C940396,$3C9B247C,$3CA277A6,$3CA9FD78
  Data.l $3CB1B653,$3CB9A298,$3CC1C2A9,$3CCA16E3,$3CD29FA4,$3CDB5D4B,$3CE45032,$3CED78B5
  Data.l $3CF6D72E,$3D0035FC,$3D051BB4,$3D0A1CEC,$3D0F39D0,$3D14728A,$3D19C745,$3D1F382C
  Data.l $3D24C567,$3D2A6F22,$3D303584,$3D3618B7,$3D3C18E4,$3D423632,$3D4870CA,$3D4EC8D2
  Data.l $3D553E73,$3D5BD1D3,$3D628318,$3D69526A,$3D703FEE,$3D774BCA,$3D7E7624,$3D82DF90
  Data.l $3D869372,$3D8A56CB,$3D8E29AB,$3D920C27,$3D95FE4F,$3D9A0035,$3D9E11EC,$3DA23384
  Data.l $3DA66510,$3DAAA6A0,$3DAEF847,$3DB35A15,$3DB7CC1B,$3DBC4E6B,$3DC0E114,$3DC58429
  Data.l $3DCA37B9,$3DCEFBD6,$3DD3D08F,$3DD8B5F5,$3DDDAC19,$3DE2B30A,$3DE7CAD9,$3DECF395
  Data.l $3DF22D50,$3DF77817,$3DFCD3FC,$3E012087,$3E03DFAE,$3E06A77B,$3E0977F6,$3E0C5126
  Data.l $3E0F3314,$3E121DC5,$3E151143,$3E180D95,$3E1B12C2,$3E1E20D1,$3E2137CB,$3E2457B6
  Data.l $3E278099,$3E2AB27D,$3E2DED68,$3E313161,$3E347E70,$3E37D49C,$3E3B33EC,$3E3E9C67
  Data.l $3E420E15,$3E4588FB,$3E490D22,$3E4C9A90,$3E50314C,$3E53D15D,$3E577ACA,$3E5B2D9A
  Data.l $3E5EE9D4,$3E62AF7E,$3E667E9F,$3E6A573E,$3E6E3962,$3E722511,$3E761A52,$3E7A192C
  Data.l $3E7E21A5,$3E8119E2,$3E8327C7,$3E853A86,$3E875222,$3E896E9D,$3E8B8FFC,$3E8DB641
  Data.l $3E8FE170,$3E92118B,$3E944696,$3E968095,$3E98BF89,$3E9B0377,$3E9D4C62,$3E9F9A4C
  Data.l $3EA1ED38,$3EA4452B,$3EA6A226,$3EA9042E,$3EAB6B44,$3EADD76D,$3EB048AA,$3EB2BF00
  Data.l $3EB53A71,$3EB7BB00,$3EBA40B1,$3EBCCB85,$3EBF5B81,$3EC1F0A7,$3EC48AF9,$3EC72A7C
  Data.l $3EC9CF32,$3ECC791E,$3ECF2842,$3ED1DCA2,$3ED49641,$3ED75521,$3EDA1946,$3EDCE2B2
  Data.l $3EDFB168,$3EE2856A,$3EE55EBD,$3EE83D63,$3EEB215D,$3EEE0AB1,$3EF0F95F,$3EF3ED6B
  Data.l $3EF6E6D8,$3EF9E5A8,$3EFCE9DE,$3EFFF37E,$3F018145,$3F030B82,$3F049877,$3F062827
  Data.l $3F07BA92,$3F094FB9,$3F0AE79F,$3F0C8244,$3F0E1FAA,$3F0FBFD2,$3F1162BE,$3F13086E
  Data.l $3F14B0E4,$3F165C22,$3F180A29,$3F19BAFA,$3F1B6E96,$3F1D24FF,$3F1EDE36,$3F209A3C
  Data.l $3F225913,$3F241ABC,$3F25DF38,$3F27A689,$3F2970AF,$3F2B3DAD,$3F2D0D83,$3F2EE032
  Data.l $3F30B5BD,$3F328E24,$3F346968,$3F36478B,$3F38288F,$3F3A0C73,$3F3BF33A,$3F3DDCE5
  Data.l $3F3FC975,$3F41B8EB,$3F43AB48,$3F45A08F,$3F4798BF,$3F4993DB,$3F4B91E3,$3F4D92D8
  Data.l $3F4F96BD,$3F519D92,$3F53A758,$3F55B411,$3F57C3BE,$3F59D65F,$3F5BEBF7,$3F5E0486
  Data.l $3F60200E,$3F623E90,$3F64600C,$3F668485,$3F68ABFB,$3F6AD670,$3F6D03E5,$3F6F345A
  Data.l $3F7167D2,$3F739E4D,$3F75D7CC,$3F781451,$3F7A53DD,$3F7C9671,$3F7EDC0E
EndDataSection

Procedure.i avkSrgbFromF32Bits(bits.i)
  If (bits & $80000000) Or bits>$7F800000 : ProcedureReturn 0 : EndIf
  Define first.i=0,last.i=255,middle.i
  While first<last
    middle=(first+last)/2
    If bits<avkU32(?avkSrgbThresholds+4*middle)
      last=middle
    Else
      first=middle+1
    EndIf
  Wend
  ProcedureReturn first
EndProcedure

; Signed normalized codes are symmetric: -1.0 is the code after the lowest.
Procedure.i avkSnormFromF32Bits(bits.i,width.i)
  Define magnitude.i=avkUnormFromF32Bits(bits & $7FFFFFFF,(1<<(width-1))-1)
  If bits & $80000000 : magnitude=-magnitude : EndIf
  ProcedureReturn magnitude & ((1<<width)-1)
EndProcedure

; Binary16 has the exponent of the small unsigned floats, ten fraction bits
; and a sign.
Procedure.i avkF16FromF32Bits(bits.i)
  ProcedureReturn avkPackSmallUfloat(bits & $7FFFFFFF,10) | ((bits>>16) & $8000)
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

; ----------------------------------------------------------------------
;  SUBMISSION
; ----------------------------------------------------------------------
Procedure avkIndirectDrawReferences(c.i, delta.i)
  Define slot.i = avkCbDrawHead[c]
  Define b.i
  While slot <> 0
    If avkRecordedDraw[slot]\indirectBuffer <> 0
      b = avkBufSlot(avkRecordedDraw[slot]\indirectBuffer)
      avkBufInFlight[b] = avkBufInFlight[b] + delta
      avkMemInFlight[avkBufMemSlot[b]] = avkMemInFlight[avkBufMemSlot[b]] + delta
    EndIf
    slot = avkRecordedDraw[slot]\next
  Wend
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/vk_query.pbi"

; Resolve full handles before admission and retain synchronization resources through completion.

Procedure.i avkFlightSyncRefs(c.i,d.i,delta.i)
  Define op.i=avkCbOpHead[c], i.i, slot.i
  While op
    If avkOpKind[op]=#ANVIL_VK_OP_RESOLVE_ATTACHMENT
      If avkResolveViewRef(avkOpResolveView[op],d,delta)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    EndIf
    If avkIsQueryOp(avkOpKind[op])
      If avkQueryRefs(op,d,delta)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    EndIf
    If avkOpKind[op]>=#ANVIL_VK_OP_EVENT_SET And avkOpKind[op]<=#ANVIL_VK_OP_EVENT_WAIT
      For i=0 To avkOpEventCount[op]-1
        slot=avkEventSlot(avkOpEvent[op*#ANVIL_VK_MAX_EVENTS+i])
        If slot=0 Or avkEventDev[slot]<>d : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
        avkEventInFlight[slot]=avkEventInFlight[slot]+delta
      Next
    EndIf
    op=avkOpNext[op]
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkFlightRetain(c.i)
  Define k.i
  Define s.i
  avkFlightSyncRefs(c,avkPoolDev[avkCmdPool[c]],1)
  avkIndirectDrawReferences(c, 1)
  k = 0
  While k < avkCbRefCount[c]
    s = avkRefSlot[avkRefIndex(c, k)]
    avkImgInFlight[s] = avkImgInFlight[s] + 1
    avkMemInFlight[avkImgMemSlot[s]] = avkMemInFlight[avkImgMemSlot[s]] + 1
    k = k + 1
  Wend
EndProcedure

Procedure avkFlightReleaseRefs(c.i)
  Define k.i
  Define s.i
  avkFlightSyncRefs(c,avkPoolDev[avkCmdPool[c]],-1)
  avkIndirectDrawReferences(c, -1)
  avkDrawListRelease(c)
  avkRenderPassRefs(c,-1)
  avkCopyBufferRelease(c)
  k = 0
  While k < avkCbRefCount[c]
    s = avkRefSlot[avkRefIndex(c, k)]
    If avkImgInFlight[s] > 0 : avkImgInFlight[s] = avkImgInFlight[s] - 1 : EndIf
    If avkMemInFlight[avkImgMemSlot[s]] > 0
      avkMemInFlight[avkImgMemSlot[s]] = avkMemInFlight[avkImgMemSlot[s]] - 1
    EndIf
    k = k + 1
  Wend
  If avkCbComputeRecorded[c] : avkComputeFlightRefs(c,-1) : EndIf
  If avkFlightComputeScratch <> 0
    avkFreeSubmitScratch(avkFlightComputeScratch) : avkFlightComputeScratch = 0
  EndIf
EndProcedure

; Apply the recorded layout results and let the retained resources go.
; `ok` is 0 when the device faulted, in which case the image's layout is
; NOT advanced: a clear that did not happen did not leave the image in
; the layout a completed clear would have.
Procedure avkFlightComplete(ok.i)
  Define c.i
  Define k.i
  Define s.i
  Define semRc.i
  If avkFlightActive = 0
    ProcedureReturn
  EndIf
  If avkFlightQuarantined <> 0
    ProcedureReturn
  EndIf
  If ok = 0 And avkFlightGpuLeaseHeld <> 0 And avkFlightBackendAttempted <> 0
    avkBackendGpuLeaseQuarantine(#ANVIL_VK_GPU_LEASE_QUEUE)
    avkFlightQuarantined = 1
    ProcedureReturn
  EndIf
  If avkFlightGpuLeaseHeld <> 0
    If avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) = 0
      avkBackendGpuLeaseQuarantine(#ANVIL_VK_GPU_LEASE_QUEUE)
      avkFlightQuarantined = 1
      ProcedureReturn
    EndIf
    avkFlightGpuLeaseHeld = 0
  EndIf
  c = avkFlightCb
  If ok <> 0
    k = 0
    While k < avkCbRefCount[c]
      s = avkRefSlot[avkRefIndex(c, k)]
      If avkRefCur[avkRefIndex(c, k)] <> #ANVIL_VK_LAYOUT_UNKNOWN
        avkImgLayout[avkSubresourceIndex(s,avkRefLayer[avkRefIndex(c,k)],avkRefMip[avkRefIndex(c,k)])] = avkRefCur[avkRefIndex(c, k)]
      EndIf
      k = k + 1
    Wend
  EndIf
  ; Semaphore state follows the same real completion boundary as images,
  ; buffers, command buffers and fences. A pending backend keeps the ticket
  ; committed until a later avkFlightPoll settles this flight.
  If avkFlightSemaphoreReservation <> #VK_NULL_HANDLE
    If ok <> 0
      semRc = avkSemaphoreComplete(avkFlightSemaphoreReservation)
      If semRc <> #VK_SUCCESS
        avkSemaphoreRollback(avkFlightSemaphoreReservation)
        ok = 0
        avkFault(#VK_ERROR_DEVICE_LOST, "the graphics device completed but its binary semaphore transaction could not be published (VkResult -4, VK_ERROR_DEVICE_LOST); the semaphore states were rolled back and the command buffer was invalidated.")
      EndIf
    Else
      avkSemaphoreRollback(avkFlightSemaphoreReservation)
    EndIf
  EndIf
  avkFlightReleaseRefs(c)
  If ok = 0
    avkCmdState[c] = #ANVIL_VK_CB_INVALID
  ElseIf (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT) <> 0
    avkCmdState[c] = #ANVIL_VK_CB_INVALID
  Else
    avkCmdState[c] = #ANVIL_VK_CB_EXECUTABLE
  EndIf
  If ok : avkSecondaryFinish(c) : EndIf
  If avkFlightFence <> 0 : avkFenceSignal(avkFlightFence) : EndIf
  avkFlightActive = 0
  avkFlightCb = 0
  avkFlightNextOp = 0 : avkFlightWaitingForEvents=0
  avkFlightFence = 0
  avkFlightSemaphoreReservation = 0
  avkFlightBackendAttempted = 0
  If avkBatchCount=0 : avkCompleteCount = avkCompleteCount + 1 : EndIf
EndProcedure

; Undo only an explicitly unlaunched draw admission. No image layouts,
; semaphore signals, fence completion or completion counters are published.
Procedure.i avkFlightCancelAdmission()
  Define c.i
  If avkFlightActive = 0 Or avkFlightQuarantined <> 0 Or avkFlightBackendAttempted <> 0 : ProcedureReturn 0 : EndIf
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

XIncludeFile "Anvil/Graphics/Vulkan/vk_submit_transfer.pbi"

Procedure.i avkFlightAdvance()
  Define op.i, img.i, job.i, slot.i, i.i, more.i, layout.AnvilVkBackendTargetLayout
  avkFlightWaitingForEvents=0
  While avkFlightNextOp
    op=avkFlightNextOp : more=0
    Select avkOpKind[op]
      Case #ANVIL_VK_OP_CLEAR_DEPTH
        img = avkRefSlot[avkRefIndex(avkFlightCb, avkOpRef[op])]
        If avkPackedDepthFormat(avkImgFormat[img])
          Define packed.AnvilVkBackendImageCopy
          packed\packed=@avkOpPacked[op] : job=avkBackendSubmitImageCopy(@packed)
        Else
          job = avkBackendSubmitBufferFill(AnvilVkImageAddress(avkRefImage[avkRefIndex(avkFlightCb, avkOpRef[op])]), avkImgSize[img], avkOpColor[op])
        EndIf
        If job = #ANVIL_VK_JOB_DONE Or job = #ANVIL_VK_JOB_PENDING : avkFlightBackendAttempted = 1 : EndIf
      Case #ANVIL_VK_OP_CLEAR_COLOR
        img = avkRefSlot[avkRefIndex(avkFlightCb, avkOpRef[op])]
        avkTargetLayout(img, @layout)
        ; The transfer payload already has destination channel order.
        layout\swapRedBlue = 0
        Define clearBase.i = avkRefAddress(avkRefIndex(avkFlightCb,avkOpRef[op])) + avkFlightClearLayerOffset * avkImgLayerStride[img]
        job = avkBackendSubmitTargetClear(clearBase, avkImgLayerBytes[img], avkImgW[img], avkImgH[img], avkTargetPitch(img), avkOpColor[op], 0, @layout)
        If job = #ANVIL_VK_JOB_DONE Or job = #ANVIL_VK_JOB_PENDING
          avkFlightBackendAttempted = 1
          avkFlightClearLayerOffset = avkFlightClearLayerOffset + 1
          more = Bool(avkFlightClearLayerOffset < avkOpClearLayerCount[op])
          If more = 0 : avkFlightClearLayerOffset = 0 : EndIf
        EndIf
      Case #ANVIL_VK_OP_RENDER_CLEAR, #ANVIL_VK_OP_DRAW_PASS
        avkBackendRefusalCode = 0
        job = avkSubmitRenderSlice(op,@more)
        If job = #ANVIL_VK_JOB_REFUSED And avkBackendRefusalCode < 0
          job = avkBackendRefusalCode
          If avkFlightCancelAdmission() <> 0
            ProcedureReturn avkFault(job, "the graphics backend refused draw admission before launch; reservations were rolled back, the fence remains unsignalled and the command buffer may be retried.")
          EndIf
          avkFlightComplete(0)
          ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"The queued render operation could not complete after GPU admission.")
        EndIf
        If job < 0
          avkFlightBackendAttempted = 1
          avkFlightComplete(0)
          avkFault(#VK_ERROR_DEVICE_LOST, "the graphics device failed while executing a draw (VkResult -4, VK_ERROR_DEVICE_LOST); the flight may remain quarantined until completion is proven. AnvilVkBackendNativeError() carries the backend's own diagnostic code; inspect that backend's fault and capacity telemetry before resubmitting.")
          ProcedureReturn #VK_ERROR_DEVICE_LOST
        EndIf
      Case #ANVIL_VK_OP_DISPATCH
        job = avkFlightDispatch(avkPoolDev[avkCmdPool[avkFlightCb]], op)
        If job < 0 : ProcedureReturn job : EndIf
      Case #ANVIL_VK_OP_RESET_QUERIES,#ANVIL_VK_OP_TIMESTAMP,#ANVIL_VK_OP_COPY_QUERIES,#ANVIL_VK_OP_BEGIN_QUERY,#ANVIL_VK_OP_END_QUERY
        job=avkExecuteQuery(op,avkPoolDev[avkCmdPool[avkFlightCb]])
        If job=#VK_NOT_READY
          avkFlightWaitingForEvents=1 : ProcedureReturn #VK_SUCCESS
        EndIf
        If job<>#VK_SUCCESS : avkFlightComplete(0) : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
        job=#ANVIL_VK_JOB_DONE
      Case #ANVIL_VK_OP_EVENT_SET, #ANVIL_VK_OP_EVENT_RESET
        Define action.i
        For i=0 To avkOpEventWrites[op]-1
          action=avkOpEventAction[op*#ANVIL_VK_EVENT_WRITES_PER_OP+i]
          slot=avkEventSlot(avkOpEvent[op*#ANVIL_VK_MAX_EVENTS+(action & $7F)])
          avkEventSet[slot]=action>>7
        Next
        job=#ANVIL_VK_JOB_DONE
      Case #ANVIL_VK_OP_EVENT_WAIT
        For i=0 To avkOpEventCount[op]-1
          slot=avkEventSlot(avkOpEvent[op*#ANVIL_VK_MAX_EVENTS+i])
          If avkEventSet[slot]=0
            avkFlightWaitingForEvents=1
            ProcedureReturn #VK_SUCCESS
          EndIf
        Next
        job=#ANVIL_VK_JOB_DONE
      Default
        job=avkFlightTransfer(avkFlightCb,avkPoolDev[avkCmdPool[avkFlightCb]],op)
        If job<0 : ProcedureReturn job : EndIf
    EndSelect
    If more=0 : avkFlightNextOp=avkOpNext[op] : EndIf
    If job=#ANVIL_VK_JOB_PENDING : ProcedureReturn #VK_SUCCESS : EndIf
    If job<>#ANVIL_VK_JOB_DONE
      avkFlightBackendAttempted=1 : avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"The graphics backend failed during a queued operation.")
    EndIf
  Wend
  avkFlightComplete(1)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkQueueFinishEmpty(d.i, fence.i, semaphoreReservation.i)
  Define f.i, job.i
  f = 0
  If fence <> #VK_NULL_HANDLE
    f = avkFenceAcquire(d, fence)
    If f <= 0 : ProcedureReturn f : EndIf
  EndIf
  If semaphoreReservation <> #VK_NULL_HANDLE
    job = avkSemaphoreCommit(semaphoreReservation)
    If job <> #VK_SUCCESS
      If f > 0 : avkFenceRelease(f) : EndIf
      ProcedureReturn job
    EndIf
    job = avkSemaphoreComplete(semaphoreReservation)
    If job <> #VK_SUCCESS
      avkSemaphoreRollback(semaphoreReservation)
      If f > 0 : avkFenceRelease(f) : EndIf
      ProcedureReturn job
    EndIf
  EndIf
  If f > 0 : avkFenceSignal(f) : EndIf
  If avkBatchCount=0 And avkQueuePromoting=0 : avkSubmitCount = avkSubmitCount + 1 : EndIf
  If avkBatchCount=0 : avkCompleteCount = avkCompleteCount + 1 : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Structure AnvilVkPreparedCompute Align #PB_Structure_AlignC
  plan.AnvilVkComputeFlightPlan
  groupsX.i
  groupsY.i
  groupsZ.i
  arguments.i
  deferred.i
EndStructure

; The queue already serializes submissions. These plans occupy one entry per
; recorded operation and are rebuilt at every submission.
Global Dim avkPreparedDispatch.AnvilVkPreparedCompute[#ANVIL_VK_MAX_OPS+1]

Procedure.i avkPrepareCompute(deviceSlot.i, op.i, defer.i, *work.AnvilVkPreparedCompute)
  Protected *rec.AnvilVkRecordedCompute = @avkDispatch[op]
  Protected *args.VkDispatchIndirectCommand, rc.i
  *work\groupsX = *rec\groupsX : *work\groupsY = *rec\groupsY : *work\groupsZ = *rec\groupsZ
  *work\deferred = defer : *work\plan\outputWrittenBytes = 0
  If *rec\indirect <> 0
    *args = *work\arguments
    If defer
      ; Validate the handles now. A preceding GPU write defines the counts.
      *work\groupsX = 0
    Else
      *work\groupsX = *args\x & $FFFFFFFF : *work\groupsY = *args\y & $FFFFFFFF : *work\groupsZ = *args\z & $FFFFFFFF
      If *work\groupsY = 0 Or *work\groupsZ = 0 : *work\groupsX = 0 : EndIf
    EndIf
  EndIf
  rc = avkComputeFlightPreflight(deviceSlot,*rec\pipeline,*rec\descriptorSet,*work\groupsX,*work\groupsY,*work\groupsZ,@*work\plan)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *work\groupsX <> 0
    If avkBackendComputeCanLower(avkComputeFlightIr(*work\plan\pipelineSlot))=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  EndIf
  If *rec\indirect = 0
    If *work\plan\inputBuffer <> *rec\inputBuffer Or *work\plan\outputBuffer <> *rec\outputBuffer Or *work\plan\inputBase <> *rec\inputBase Or *work\plan\inputBytes <> *rec\inputBytes Or *work\plan\outputBase <> *rec\outputBase Or *work\plan\outputBytes <> *rec\outputBytes Or *work\plan\outputWrittenBytes <> *rec\outputWrittenBytes Or *work\plan\items <> *rec\items
      ProcedureReturn #ANVIL_VK_ERR_STATE
    EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkFlightDispatch(deviceSlot.i, op.i)
  Define work.AnvilVkBackendComputeJob, result.AnvilVkBackendComputeResult
  Define deferred.AnvilVkPreparedCompute, *ready.AnvilVkPreparedCompute, *plan.AnvilVkComputeFlightPlan, rc.i
  *ready=@avkPreparedDispatch[op]
  If *ready\deferred
    ; Resolve the counts at execution. Keep the admission plan for releasing references.
    deferred\arguments=*ready\arguments : *ready=@deferred
    rc=avkPrepareCompute(deviceSlot,op,0,*ready)
    If rc<>#VK_SUCCESS
      avkFlightComplete(0)
      ProcedureReturn avkFault(rc,"The indirect arguments exceed the bound compute resources.")
    EndIf
  EndIf
  *plan=@*ready\plan
  work\scratchBase=avkInternalBase(avkFlightComputeScratch) : work\scratchBytes=4096 : work\timeoutUs=250000
  If *ready\groupsX<>0
    work\ir=avkComputeFlightIr(*plan\pipelineSlot)
    work\inputBase=*plan\inputBase : work\inputBytes=*plan\inputBytes
    work\outputBase=*plan\outputBase : work\outputBytes=*plan\outputBytes : work\outputWrittenBytes=*plan\outputWrittenBytes
    work\groupsX=*ready\groupsX : work\groupsY=*ready\groupsY : work\groupsZ=*ready\groupsZ
    rc=avkBackendSubmitCompute(@work,@result)
    If rc<>#ANVIL_VK_JOB_DONE Or result\complete=0
      If result\mayHaveLaunched
        avkFlightBackendAttempted=1 : avkBackendGpuLeaseQuarantine(#ANVIL_VK_GPU_LEASE_QUEUE) : avkFlightQuarantined=1
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"Compute completion is uncertain. The active job and its GPU lease remain quarantined.")
      EndIf
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"The compute backend refused the job before launch.")
    EndIf
  EndIf
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure

Procedure.i avkQueueSubmitRecordedCompute(deviceSlot.i, commandSlot.i, fence.i, semaphoreReservation.i)
  Define rc.i, f.i, scratch.i, scratchBytes.i, lease.i, op.i, prior.i, defer.i, anyWork.i, hasEvents.i
  Define argsBase.i, start.i, size.i
  If avkOnlyComputeOps(commandSlot) = 0 Or avkCbDrawCount[commandSlot] <> 0 Or avkCbRpDone[commandSlot] <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "compute submission mixes incompatible commands.")
  EndIf
  op = avkCbOpHead[commandSlot]
  While op <> 0
    If avkOpKind[op] = #ANVIL_VK_OP_BUFFER_BARRIER
      If avkBufferBarrierResolve(avkOpBuffer[op],deviceSlot,avkOpBufferOffset[op],avkOpSourceBytes[op],0) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"The recorded compute buffer barrier no longer names a live range.")
      EndIf
    ElseIf avkOpKind[op] = #ANVIL_VK_OP_DISPATCH
      defer=0
      If avkDispatch[op]\indirect <> 0
        If avkTransferBufferResolve(avkDispatch[op]\indirect,deviceSlot,#VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT,avkDispatch[op]\indirectOffset,SizeOf(VkDispatchIndirectCommand),@argsBase)=0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE,"The recorded indirect dispatch buffer or range is no longer live.")
        EndIf
        If avkBatchChecking And avkBatchCheckIndex>0 : defer=1 : EndIf
        avkPreparedDispatch[op]\arguments=argsBase
        prior=avkCbOpHead[commandSlot]
        While prior<>op
          If avkOpKind[prior]=#ANVIL_VK_OP_EVENT_WAIT : defer=1 : Break : EndIf
          If avkOpKind[prior]=#ANVIL_VK_OP_DISPATCH
            start=avkPreparedDispatch[prior]\plan\outputBase : size=avkPreparedDispatch[prior]\plan\outputWrittenBytes
            If avkPreparedDispatch[prior]\deferred Or (size>0 And start<argsBase+SizeOf(VkDispatchIndirectCommand) And argsBase<start+size)
              defer=1 : Break
            EndIf
          EndIf
          prior=avkOpNext[prior]
        Wend
      EndIf
      rc=avkPrepareCompute(deviceSlot,op,defer,@avkPreparedDispatch[op])
      If rc<>#VK_SUCCESS : ProcedureReturn avkFault(rc,"Compute submission found an invalid pipeline, group count, descriptor or range.") : EndIf
      If defer Or avkPreparedDispatch[op]\groupsX<>0 : anyWork=1 : EndIf
    ElseIf (avkOpKind[op]>=#ANVIL_VK_OP_EVENT_SET And avkOpKind[op]<=#ANVIL_VK_OP_EVENT_WAIT) Or avkIsQueryOp(avkOpKind[op])
      hasEvents=1
    EndIf
    op=avkOpNext[op]
  Wend
  If avkBatchChecking
    If (anyWork Or hasEvents) And avkBatchScratchBytes<4096 : avkBatchScratchBytes=4096 : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  If anyWork=0 And hasEvents=0
    rc = avkQueueFinishEmpty(deviceSlot,fence,semaphoreReservation)
    If rc = #VK_SUCCESS : avkSecondaryFinish(commandSlot) : EndIf
    If rc = #VK_SUCCESS And (avkCmdBeginFlags[commandSlot] & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT) <> 0 : avkCmdState[commandSlot] = #ANVIL_VK_CB_INVALID : EndIf
    ProcedureReturn rc
  EndIf
  scratchBytes = avkBackendComputeScratchBytes()
  If scratchBytes <> 4096
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "the selected backend cannot execute this compute graph.")
  EndIf
  lease = avkBackendGpuLeaseRequired()
  If lease <> 0
    If avkBackendGpuLeaseAcquire(#ANVIL_VK_GPU_LEASE_QUEUE) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "another GPU owner holds the shared lease; compute was not submitted.")
    EndIf
  EndIf
  rc = avkHeapBind()
  If rc <> #VK_SUCCESS
    If lease <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
    ProcedureReturn rc
  EndIf
  scratch = avkBatchScratch
  If scratch=0 : scratch=avkInternalAlloc(scratchBytes) : EndIf
  If scratch = 0
    If lease <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY, "compute could not reserve its private GPU scratch page.")
  EndIf
  If (avkInternalBase(scratch) % 4096) <> 0
    avkFreeSubmitScratch(scratch)
    If lease <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY, "compute scratch is not page aligned.")
  EndIf
  f = 0
  If fence <> #VK_NULL_HANDLE
    f = avkFenceAcquire(deviceSlot, fence)
    If f <= 0
      avkFreeSubmitScratch(scratch)
      If lease <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      ProcedureReturn f
    EndIf
  EndIf
  If semaphoreReservation <> #VK_NULL_HANDLE
    rc = avkSemaphoreCommit(semaphoreReservation)
    If rc <> #VK_SUCCESS
      If f > 0 : avkFenceRelease(f) : EndIf
      avkFreeSubmitScratch(scratch)
      If lease <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      ProcedureReturn rc
    EndIf
  EndIf
  avkFlightActive = 1 : avkFlightCb = commandSlot : avkFlightFence = f
  avkFlightSemaphoreReservation = semaphoreReservation
  avkFlightGpuLeaseHeld = lease : avkFlightBackendAttempted = 0 : avkFlightQuarantined = 0
  avkFlightComputeScratch = scratch
  avkFlightSyncRefs(commandSlot,deviceSlot,1)
  avkComputeFlightRefs(commandSlot,1)
  avkCopyBufferRetain(commandSlot)
  avkCmdState[commandSlot] = #ANVIL_VK_CB_PENDING
  If avkBatchCount=0 And avkQueuePromoting=0 : avkSubmitCount = avkSubmitCount + 1 : EndIf
  avkFlightNextOp=avkCbOpHead[commandSlot]
  ProcedureReturn avkFlightAdvance()
EndProcedure

; Submit one primary command buffer, optionally signalling one fence and
; carrying one already-reserved binary-semaphore transaction. The reservation
; is committed only after all resource/fence preflight succeeds, and is owned
; by the flight until immediate or polled completion.
Procedure.i AnvilVkQueueSubmitOne(queue.i, commandBuffer.i, fence.i, semaphoreReservation.i)
  Define q.i
  Define c.i
  Define d.i
  Define k.i
  Define s.i
  Define f.i
  Define o.i
  Define job.i
  Define clears.i, depthClears.i
  Define orderedTransferCap.i = avkBackendCaps() & #ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS
  Define orderedDepthClears.i, orderedDepthCopies.i, orderedPackedCopies.i, mipWrites.i
  Define packedReadbacks.i, readbackBeforePass.i, colorBlitBeforePass.i, renderOpSeen.i
  Define copies.i
  Define copyOp.i
  Define copyGroup.i
  Define copyGroups.i
  Define imageCopies.i
  Define imageCopyOp.i
  Define imageCopyGroup.i
  Define imageCopyGroups.i
  Define srcRef.i, dstRef.i, blits.i, blitScratch.i, blitBytes.i, blitCopy.AnvilVkBackendImageCopy
  Define tiledRectCount.i
  Define tiledEdgeTailCount.i
  Define tiledMicroCount.i
  Define tiledLinearMicroCount.i
  Define linearTiledMicroCount.i
  Define linearTiledRectCount.i
  Define partialBufferTiledCount.i
  Define partialBufferTiledTiles.i
  Define microBufferTiledCount.i
  Define gridBufferTiledCount.i
  Define readbacks.i
  Define microReadbackCount.i
  Define readbackGroup.i
  Define readbackGroups.i
  Define sourceImageSlot.i
  Define destinationImageSlot.i
  Define copyBytes.i
  Define copyRows.i
  Define sourcePitch.i
  Define sourceSpan.i
  Define sourceBufferBytes.i
  Define sourceBufferBase.i
  Define destinationBufferBase.i
  Define destinationBufferBytes.i
  Define destinationPitch.i
  Define sourceRow.i
  Define destinationRow.i
  Define sourceRowBase.i
  Define destinationRowBase.i
  Define other.i
  Define otherSourceBase.i
  Define otherDestinationBase.i
  Define otherBytes.i
  Define otherRows.i
  Define bufferCopies.i
  Define privateComputeBarrier.i
  Define target.i
  Define sourceBase.i
  Define destinationBase.i
  Define copyAlign.i
  Define copy.AnvilVkBackendImageCopy
  Define tiledCopy.AnvilVkBackendTiledImageCopy
  Define tiledRect.AnvilVkBackendTiledRectCopy
  Define linearTiledRect.AnvilVkBackendLinearTiledRectCopy
  Define tiledRead.AnvilVkBackendTiledReadback
  Define leaseRequired.i
  q = avkQueueSlot(queue)
  If q = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  d = avkQueueDev[q]
  If avkBatchLostDevice[d]=avkToken(#ANVIL_VK_TYPE_DEVICE,d,avkDevGen[d]) : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If avkFlightActive <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit was called while an earlier submission on this queue has not completed (Anvil code -20004, queue busy); this slice runs one submission at a time. Wait on the earlier submission's fence, or call vkDeviceWaitIdle, before submitting again.")
  EndIf
  If avkBackendGpuLeaseRequired() <> 0 And avkBackendGpuLeaseState() < 0
    ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "vkQueueSubmit found the shared GPU lease quarantined after uncertain external completion (VkResult -4, VK_ERROR_DEVICE_LOST). Check the external producer before submitting or signalling synchronization.")
  EndIf
  ; A previous draw submission may have closed its private list and then
  ; refused a signalled fence or semaphore transaction before a flight owned
  ; that closure. Never let a later transfer/barrier submission inherit it.
  avkDrawListDiscard()
  If commandBuffer = #VK_NULL_HANDLE : ProcedureReturn avkQueueFinishEmpty(d,fence,semaphoreReservation) : EndIf
  c = avkCmdSlot(commandBuffer)
  If c = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkPoolDev[avkCmdPool[c]] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkQueueSubmit was given a command buffer from a different VkDevice than the queue (Anvil code -20003, wrong parent); submit a command buffer to a queue of the device that allocated it.")
  EndIf
  If avkCmdLevel[c] <> #VK_COMMAND_BUFFER_LEVEL_PRIMARY
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit was given a secondary command buffer (Anvil code -20004, wrong command buffer level); only primary command buffers may be submitted, use vkCmdExecuteCommands to record secondary work into a primary.")
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_EXECUTABLE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit was given a command buffer that is not in the executable state (Anvil code -20004, wrong command buffer state); record it and call vkEndCommandBuffer before submitting it.")
  EndIf
  If avkFlightSyncRefs(c,d,0)<>#VK_SUCCESS : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE,"A recorded attachment view, event, query pool or query result buffer is unavailable.") : EndIf
  If avkCbComputeRecorded[c] <> 0
    ProcedureReturn avkQueueSubmitRecordedCompute(d, c, fence, semaphoreReservation)
  EndIf
  ; Every image the recording assumed something about must actually be
  ; in that layout now. This is the join between what was recorded and
  ; what the device holds, and it is checked before anything is claimed.
  k = 0
  While k < avkCbRefCount[c]
    ; The slot is only a recorded acceleration hint. Resolve the original
    ; generation-tagged handle again before looking at any slot-owned state.
    ; Otherwise destroying an image after recording and creating another in
    ; the same slot would silently redirect the old command to the replacement.
    s = avkImgSlot(avkRefImage[avkRefIndex(c, k)])
    If s = 0 Or s <> avkRefSlot[avkRefIndex(c, k)] Or avkImgBound[s] = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit was given a command buffer that references an image which has since been destroyed, replaced or unbound (Anvil code -20004, stale resource reference); re-record the command buffer against the current live image generation.")
    EndIf
    If avkRefEntry[avkRefIndex(c, k)] <> #ANVIL_VK_LAYOUT_ANY
      If avkQueueMipLayout(s,avkRefLayer[avkRefIndex(c,k)],avkRefMip[avkRefIndex(c,k)]) <> avkRefEntry[avkRefIndex(c, k)]
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit was given a command buffer that expects one of its images to already be in a layout the image is not in (Anvil code -20004, layout mismatch at submit); either transition the image with a barrier whose oldLayout is VK_IMAGE_LAYOUT_UNDEFINED, or submit the command buffer that leaves it in the expected layout first.")
      EndIf
    EndIf
    k = k + 1
  Wend
  clears = 0
  copies = 0
  copyOp = 0
  copyGroup = 0
  copyGroups = 0
  imageCopies = 0
  imageCopyOp = 0
  imageCopyGroup = 0
  imageCopyGroups = 0
  tiledRectCount = 0
  tiledEdgeTailCount = 0
  linearTiledRectCount = 0
  partialBufferTiledCount = 0
  tiledMicroCount = 0
  tiledLinearMicroCount = 0
  linearTiledMicroCount = 0
  partialBufferTiledTiles = 0
  microBufferTiledCount = 0
  gridBufferTiledCount = 0
  readbacks = 0
  microReadbackCount = 0
  readbackGroup = 0
  readbackGroups = 0
  bufferCopies = 0
  privateComputeBarrier = 0
  target = 0
  o = avkCbOpHead[c]
  While o <> 0
    If avkOpKind[o] = #ANVIL_VK_OP_CLEAR_DEPTH
      clears = clears + 1
      depthClears = depthClears + 1
      target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
      If orderedTransferCap : orderedDepthClears = orderedDepthClears + 1 : EndIf
      If avkPackedDepthFormat(avkImgFormat[target])
        If (avkBackendCaps() & #ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
        Define packedClear.AnvilVkBackendImageCopy
        avkOpPacked[o]\destinationBase=AnvilVkImageAddress(avkRefImage[avkRefIndex(c,avkOpRef[o])])
        packedClear\packed=@avkOpPacked[o]
        If avkBackendImageCopyValidate(@packedClear)<>#VK_SUCCESS : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"Packed clear destination is unavailable.") : EndIf
      ElseIf avkImgFormat[target] = #VK_FORMAT_D32_SFLOAT
        If avkImgBound[target] = 0 Or (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TRANSFER) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "The recorded D32 clear destination is unavailable.")
        EndIf
      ElseIf avkImgFormat[target] <> #VK_FORMAT_D16_UNORM Or avkImgBound[target] = 0 Or (avkBackendCaps() & #ANVIL_VK_CAP_D16_TRANSFER) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "The recorded D16 clear destination is unavailable.")
      EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_CLEAR_COLOR
      clears = clears + 1
      target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
      Define clearOffset.i, clearBase.i = avkRefAddress(avkRefIndex(c,avkOpRef[o]))
      For clearOffset = 0 To avkOpClearLayerCount[o]-1
        job = avkTargetSupported(clearBase + clearOffset * avkImgLayerStride[target], avkImgLayerBytes[target], avkImgW[target], avkImgH[target], avkTargetPitch(target), avkImgFormat[target], 0)
        If job <> #VK_SUCCESS : ProcedureReturn avkFault(job, "The backend cannot clear a recorded transfer destination.") : EndIf
      Next
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE
      copies = copies + 1
      If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_RECT_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
        partialBufferTiledCount = partialBufferTiledCount + 1
        If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG
          microBufferTiledCount = microBufferTiledCount + 1
          partialBufferTiledTiles = partialBufferTiledTiles + 1
        ElseIf avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
          gridBufferTiledCount = gridBufferTiledCount + 1
          If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG
            partialBufferTiledTiles = partialBufferTiledTiles + 4
          Else
            partialBufferTiledTiles = partialBufferTiledTiles + 16
          EndIf
        ElseIf avkOpSourcePitch[o] > #ANVIL_VK_TILED_RECT_MAX_UTILES * 16 Or avkOpRows[o] > #ANVIL_VK_TILED_RECT_MAX_UTILES * 4
          partialBufferTiledTiles = #ANVIL_VK_TILED_RECT_MAX_UTILES + 1
        ElseIf avkOpSourcePitch[o] >= 4 And avkOpRows[o] >= 1
          partialBufferTiledTiles = partialBufferTiledTiles + ((avkOpSourcePitch[o] - 4) / 16 + 1) * ((avkOpRows[o] - 1) / 4 + 1)
        EndIf
      EndIf
      copyOp = o
      target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
      If copyGroup = 0
        copyGroup = avkOpCopyGroup[o]
        copyGroups = 1
      ElseIf avkOpCopyGroup[o] <> copyGroup
        copyGroups = copyGroups + 1
      EndIf
    ElseIf avkOpKind[o]=#ANVIL_VK_OP_BLIT_IMAGE Or avkOpKind[o]=#ANVIL_VK_OP_RESOLVE_ATTACHMENT
      If avkOpKind[o]=#ANVIL_VK_OP_BLIT_IMAGE
        blits=blits+1
      EndIf
      srcref=avkRefIndex(c,avkOpRef[o]) : dstref=avkRefIndex(c,avkOpDstRef[o])
      avkBlitImageResolve(srcref,@avkOpBlit[o]\source)
      avkBlitImageResolve(dstref,@avkOpBlit[o]\destination)
      If avkOpKind[o]=#ANVIL_VK_OP_BLIT_IMAGE And renderOpSeen=0 And avkImageAspect(avkImgFormat[avkRefSlot[srcref]])=#VK_IMAGE_ASPECT_COLOR_BIT
        colorBlitBeforePass=1
      EndIf
      If avkOpBlit[o]\rawCopy : avkOpBlit[o]\destination\format=avkOpBlit[o]\source\format : EndIf
      blitCopy\blit=@avkOpBlit[o]
      If avkBackendImageCopyValidate(@blitCopy)<>0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The backend refused the blit image spans before submission.") : EndIf
      If blitBytes<avkOpBlit[o]\scratchBytes : blitBytes=avkOpBlit[o]\scratchBytes : EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE
      imageCopies = imageCopies + 1
      target = avkRefSlot[avkRefIndex(c, avkOpDstRef[o])]
      If orderedTransferCap And avkImgFormat[target] = #VK_FORMAT_D16_UNORM
        orderedDepthCopies = orderedDepthCopies + 1
      EndIf
      If avkOpRows[o] = 1 : tiledRectCount = tiledRectCount + 1 : EndIf
      If avkOpRows[o] = 6 : tiledEdgeTailCount = tiledEdgeTailCount + 1 : EndIf
      If avkOpRows[o] = 3 : tiledMicroCount = tiledMicroCount + 1 : EndIf
      If avkOpRows[o] = 4 : tiledLinearMicroCount = tiledLinearMicroCount + 1 : EndIf
      If avkOpRows[o] = 5 : linearTiledMicroCount = linearTiledMicroCount + 1 : EndIf
      If avkOpRows[o] = 2 : linearTiledRectCount = linearTiledRectCount + 1 : EndIf
      imageCopyOp = o
      If imageCopyGroup = 0
        imageCopyGroup = avkOpCopyGroup[o]
        imageCopyGroups = 1
      ElseIf avkOpCopyGroup[o] <> imageCopyGroup
        imageCopyGroups = imageCopyGroups + 1
      EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_DRAW_PASS Or avkOpKind[o] = #ANVIL_VK_OP_RENDER_CLEAR
      If readbacks+packedReadbacks>0 : readbackBeforePass=1 : EndIf
      renderOpSeen = 1
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER
      readbacks = readbacks + 1
      If renderOpSeen = 0 : readbackBeforePass = 1 : EndIf
      If avkOpRows[o] = 1 : microReadbackCount = microReadbackCount + 1 : EndIf
      If readbackGroup = 0
        readbackGroup = avkOpCopyGroup[o]
        readbackGroups = 1
      ElseIf avkOpCopyGroup[o] <> readbackGroup
        readbackGroups = readbackGroups + 1
      EndIf
    ElseIf avkOpKind[o]=#ANVIL_VK_OP_MIP_TRANSFER
      If avkMipTransferResolve(c,o)<>#VK_SUCCESS : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"Recorded mip transfer resources are unavailable.") : EndIf
      If avkOpMipTransfer[o]\kind=#ANVIL_VK_MIP_READBACK
        packedReadbacks=packedReadbacks+1
        bufferCopies=bufferCopies+1
        If renderOpSeen=0 : readbackBeforePass=1 : EndIf
      ElseIf avkOpMipTransfer[o]\kind=#ANVIL_VK_MIP_UPLOAD Or avkOpMipTransfer[o]\kind=#ANVIL_VK_MIP_CLEAR
        mipWrites=mipWrites+1
      EndIf
    ElseIf avkOpKind[o]=#ANVIL_VK_OP_PACKED_COPY
      If avkPackedResolve(c,o)<>#VK_SUCCESS : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"Packed transfer resources or ranges are unavailable.") : EndIf
      bufferCopies=bufferCopies+1
      If avkOpPacked[o]\kind=#ANVIL_VK_PACKED_READBACK
        packedReadbacks=packedReadbacks+1
        If renderOpSeen=0 : readbackBeforePass=1 : EndIf
      ElseIf orderedTransferCap And avkOpPacked[o]\kind = #ANVIL_VK_PACKED_IMAGE_COPY
        orderedPackedCopies = orderedPackedCopies + 1
      EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_BUFFER_BARRIER
      If avkBufferBarrierResolve(avkOpBuffer[o], d, avkOpBufferOffset[o], avkOpSourceBytes[o], 0) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a recorded buffer memory barrier now names a stale, unbound or wrong-device buffer or range (Anvil code -20004, stale barrier resource); no transfer was submitted.")
      EndIf
      If avkOpSourcePitch[o] <> 0 : privateComputeBarrier = privateComputeBarrier + 1 : EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_FILL_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_UPDATE_BUFFER
      bufferCopies = bufferCopies + 1
    EndIf
    o = avkOpNext[o]
  Wend
  If privateComputeBarrier <> 0 And (privateComputeBarrier <> avkCmdOps[c] Or avkCbDrawCount[c] <> 0 Or avkCbRpDone[c] <> 0 Or avkCbComputeRecorded[c] <> 0)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires the compute buffer dependencies to be separate from graphics and transfer work.")
  EndIf
  If tiledRectCount > 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit supports one partial optimal-to-optimal rectangle per command buffer (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledRectCount > 0 And (avkBackendCaps() & #ANVIL_VK_CAP_TILED_RECT_COPY) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires a backend that executes partial optimal-image copies (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledMicroCount > 0 And (tiledMicroCount <> 1 Or imageCopies <> 1 Or copies <> 0 Or readbacks <> 0 Or bufferCopies <> 0 Or clears <> 0 Or avkCbDrawCount[c] <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires one optimal-image micro copy as the only transfer or draw job in its command buffer (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledMicroCount > 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_TILED_RECT_COPY | #ANVIL_VK_CAP_TILED_MICRO_COPY)) <> (#ANVIL_VK_CAP_TILED_RECT_COPY | #ANVIL_VK_CAP_TILED_MICRO_COPY)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the dedicated optimal-image micro backend capability (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledEdgeTailCount > 0 And (tiledEdgeTailCount <> 1 Or imageCopies <> 1 Or copies <> 0 Or readbacks <> 0 Or bufferCopies <> 0 Or clears <> 0 Or avkCbDrawCount[c] <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires one optimal-image edge-tail copy as its only transfer or draw job (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledEdgeTailCount > 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_TILED_RECT_COPY | #ANVIL_VK_CAP_TILED_EDGE_TAIL_COPY)) <> (#ANVIL_VK_CAP_TILED_RECT_COPY | #ANVIL_VK_CAP_TILED_EDGE_TAIL_COPY)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the dedicated optimal-image edge-tail backend capability (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledLinearMicroCount > 0 And (tiledLinearMicroCount <> 1 Or imageCopies <> 1 Or copies <> 0 Or readbacks <> 0 Or bufferCopies <> 0 Or clears <> 0 Or avkCbDrawCount[c] <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires one optimal-to-linear micro copy as its only transfer or draw job (Anvil code -20005); nothing was submitted.")
  EndIf
  If tiledLinearMicroCount > 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_TILED_TO_LINEAR_MICRO_COPY)) <> (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_TILED_TO_LINEAR_MICRO_COPY)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the dedicated optimal-to-linear micro copy backend capability (Anvil code -20005); nothing was submitted.")
  EndIf
  If microReadbackCount > 0 And (microReadbackCount <> 1 Or readbacks <> 1 Or copies <> 0 Or imageCopies <> 0 Or bufferCopies <> 0 Or clears <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires one interior optimal-image micro readback as its only transfer job (Anvil code -20005); nothing was submitted.")
  EndIf
  If microReadbackCount > 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_TILED_MICRO_READBACK)) <> (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_TILED_MICRO_READBACK)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the dedicated optimal-image micro readback backend capability (Anvil code -20005); nothing was submitted.")
  EndIf
  If linearTiledRectCount > 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit supports one partial linear-to-optimal rectangle per command buffer (Anvil code -20005); nothing was submitted.")
  EndIf
  If linearTiledRectCount > 0 And (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TO_TILED_RECT_COPY) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires a backend that executes partial linear-to-optimal copies (Anvil code -20005); nothing was submitted.")
  EndIf
  If linearTiledMicroCount > 0 And (linearTiledMicroCount <> 1 Or imageCopies <> 1 Or copies <> 0 Or readbacks <> 0 Or bufferCopies <> 0 Or clears <> 0 Or avkCbDrawCount[c] <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires one linear-to-optimal micro copy as its only transfer or draw job (Anvil code -20005); nothing was submitted.")
  EndIf
  If linearTiledMicroCount > 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_LINEAR_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_LINEAR_TO_TILED_MICRO_COPY)) <> (#ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_LINEAR_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_LINEAR_TO_TILED_MICRO_COPY)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the dedicated linear-to-optimal micro copy backend capability (Anvil code -20005); nothing was submitted.")
  EndIf
  If partialBufferTiledCount > 2 Or partialBufferTiledTiles > #ANVIL_VK_TILED_RECT_MAX_UTILES
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit supports at most two partial optimal buffer uploads and 256 tiles per command buffer (Anvil code -20005); nothing was submitted.")
  EndIf
  If microBufferTiledCount > 0 And (microBufferTiledCount <> 1 Or copies <> 1 Or imageCopies <> 0 Or readbacks <> 0 Or bufferCopies <> 0 Or clears <> 0 Or avkCbDrawCount[c] <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires a one-utile micro upload to be the only transfer or draw job in its command buffer (Anvil code -20005); nothing was submitted.")
  EndIf
  If gridBufferTiledCount > 0 And (gridBufferTiledCount <> 1 Or copies <> 1 Or imageCopies <> 0 Or readbacks <> 0 Or bufferCopies <> 0 Or clears <> 0 Or avkCbDrawCount[c] <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires one UIF grid upload as its only transfer or draw job (Anvil code -20005); nothing was submitted.")
  EndIf
  If partialBufferTiledCount > 0
    o = avkCbOpHead[c]
    While o <> 0
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE And (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_RECT_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG)
        If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG
          If (avkBackendCaps() & (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_MICRO_COPY)) <> (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_MICRO_COPY)
            ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the one-utile micro upload backend capability (Anvil code -20005); nothing was submitted.")
          EndIf
        ElseIf avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
          If (avkBackendCaps() & (#ANVIL_VK_CAP_BUFFER_TRANSFER | #ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY)) <> (#ANVIL_VK_CAP_BUFFER_TRANSFER | #ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY) Or (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG And (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TO_TILED_GRID_COPY) = 0) Or (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG And (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TO_TILED_GRID_4X4_COPY) = 0)
            ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires the dedicated UIF grid upload backend capability (Anvil code -20005); nothing was submitted.")
          EndIf
        ElseIf (avkOpSourcePitch[o] % 16) <> 0 Or (avkOpRows[o] % 4) <> 0
          If (avkBackendCaps() & (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_TAIL_COPY)) <> (#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY | #ANVIL_VK_CAP_BUFFER_TO_TILED_TAIL_COPY)
            ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires an edge-tail buffer-to-tiled backend for short optimal uploads (Anvil code -20005); nothing was submitted.")
          EndIf
        ElseIf (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires a buffer-to-tiled backend for complete-tile optimal uploads (Anvil code -20005); nothing was submitted.")
        EndIf
      EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  If bufferCopies > 0 And (avkBackendCaps() & #ANVIL_VK_CAP_BUFFER_TRANSFER) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit found recorded buffer transfers but the backend no longer supports them (Anvil code -20005, unsupported transfer); restore a transfer-capable backend before submitting.")
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER) = 0
    o = avkCbOpHead[c]
    While o <> 0
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER
        ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires an image-readback backend for this recorded command (Anvil code -20005, unsupported transfer); use a device with linear transfer support.")
      ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE
        target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
        If avkImageStorageTiling(target) = #VK_IMAGE_TILING_LINEAR
          ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires a linear-image upload backend for this recorded command (Anvil code -20005, unsupported transfer); use a device with linear transfer support.")
        EndIf
      ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE
        target = avkRefSlot[avkRefIndex(c, avkOpDstRef[o])]
        If avkImageStorageTiling(target) = #VK_IMAGE_TILING_LINEAR
          ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkQueueSubmit requires a linear-image copy backend for this recorded command (Anvil code -20005, unsupported transfer); use a device with linear transfer support.")
        EndIf
      EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  If blits And (avkCbDrawCount[c] Or avkCbRpDone[c]) And (colorBlitBeforePass Or orderedTransferCap=0)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"A mixed image blit must follow the render pass on a backend with ordered render transfers.")
  EndIf
  If copies + mipWrites > 0 And (clears > 0 Or avkCbRpDone[c] <> 0) And orderedTransferCap=0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "The backend cannot order buffer-to-image uploads with a clear or render pass.")
  EndIf
  If imageCopies > orderedDepthCopies And (clears > 0 Or avkCbDrawCount[c] > 0 Or avkCbRpDone[c] <> 0)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires image transfers outside clear and render jobs (VkResult -8); no partial command stream was submitted.")
  EndIf
  If readbacks + packedReadbacks > 0 And avkCbRpDone[c] <> 0
    ; Draw preparation can read indirect and index data on the CPU. A
    ; readback that produces those data must have finished before preparation.
    If readbackBeforePass Or (avkBackendCaps() & #ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS) = 0
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires mixed image readbacks to follow the render pass on a backend with ordered render transfers.")
    EndIf
  EndIf
  ; Depth image transfers can execute in the ordered flight before draws.
  ; Draw preflight still requires any earlier index and indirect data transfers to finish.
  If avkCbDrawCount[c] > 0 And (depthClears > orderedDepthClears Or bufferCopies > packedReadbacks + orderedPackedCopies)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires depth-image clears and buffer transfers outside a command buffer with draws.")
  EndIf
  If avkCbDrawCount[c] > 0 And clears > 0 And (avkBackendCaps() & #ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS) = 0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "The backend cannot validate draws before an ordered color clear.")
  EndIf
  If clears > 0 And bufferCopies > orderedPackedCopies And (bufferCopies > packedReadbacks + orderedPackedCopies Or avkCbRpDone[c] = 0)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot mix a buffer transfer or fill with a clear in one backend job (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); submit these jobs separately.")
  EndIf
  If avkCbRpDone[c] <> 0 And avkCbDrawCount[c] = 0
    If imageCopies > orderedDepthCopies Or bufferCopies > packedReadbacks + orderedPackedCopies
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot mix a render-pass clear with a separate transfer in one backend job (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); submit the jobs in separate command buffers.")
    EndIf
  EndIf
  ; Resolve every generation-tagged draw dependency before the submission
  ; changes command/fence/resource state. A stale object is an application
  ; state error, not a device loss discovered after the flight has begun.
  If avkCbRpDone[c]
    Define validateRender.i=Bool(copies+mipWrites+clears+orderedDepthCopies+orderedPackedCopies>0 Or (avkCbRpDone[c]>1 And orderedTransferCap))
    job=avkRenderOpsPreflight(c,validateRender)
    If job<>#VK_SUCCESS : avkDrawListDiscard() : ProcedureReturn job : EndIf
  EndIf
  If copies > 0
    o = avkCbOpHead[c]
    While o <> 0
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE
        copyOp = o
        target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
        If target < 1 Or avkImgBound[target] = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale or unbound buffer-to-image destination (Anvil code -20004); nothing was submitted.")
        EndIf
        copyAlign = avkImageCopyAlignment(target)
        If copyAlign < 1 Or (copyAlign & (copyAlign - 1)) <> 0 Or (avkOpBufferOffset[o] % copyAlign) <> 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a recorded copy no longer satisfies the active backend's image-copy source alignment (Anvil code -20004); re-record against the current target contract.")
        EndIf
        If avkCopyBufferResolve(avkOpBuffer[o], d, avkOpBufferOffset[o], avkOpSourceBytes[o], @sourceBase, avkImageCopyAlignment(target)) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a vkCmdCopyBufferToImage source buffer is no longer live, bound, owned, aligned or large enough (Anvil code -20004, stale source resource); re-record against a valid transfer-source buffer.")
        EndIf
        If avkImageStorageTiling(target) = #VK_IMAGE_TILING_OPTIMAL
          If avkImgBackendLayout[target] = 0
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an incomplete optimal-image TFU transaction (Anvil code -20004); nothing was submitted.")
          EndIf
          If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_RECT_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
            copyBytes = avkOpSourcePitch[o] : copyRows = avkOpRows[o]
            sourcePitch = avkOpBufferPitch[o] : sourceSpan = avkOpSourceBytes[o]
            If copyBytes < 4 Or (copyBytes % 4) <> 0 Or copyRows < 1 Or sourcePitch < copyBytes Or (sourcePitch % 4) <> 0 Or sourceSpan <> (copyRows - 1) * sourcePitch + copyBytes
              ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial buffer-to-optimal row span (Anvil code -20004); nothing was submitted.")
            EndIf
            If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG
              If copyBytes > 16 Or copyRows > 4 Or sourcePitch - copyBytes > 32767 Or avkOpImageX[o] < 0 Or avkOpImageY[o] < 0 Or avkOpImageX[o] > avkImgW[target] - copyBytes / 4 Or avkOpImageY[o] > avkImgH[target] - copyRows Or (avkOpImageX[o] % 4) + copyBytes / 4 > 4 Or (avkOpImageY[o] % 4) + copyRows > 4
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a micro upload crossing a UIF utile or exceeding its DMA stride (Anvil code -20004); nothing was submitted.")
              EndIf
            ElseIf avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
              If avkOpImageX[o] < 0 Or avkOpImageY[o] < 0 Or avkOpImageX[o] > avkImgW[target] - copyBytes / 4 Or avkOpImageY[o] > avkImgH[target] - copyRows Or (avkOpImageX[o] + copyBytes / 4 - 1) / 4 - avkOpImageX[o] / 4 > 3 Or (avkOpImageY[o] + copyRows - 1) / 4 - avkOpImageY[o] / 4 > 3 Or (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG And ((avkOpImageX[o] + copyBytes / 4 - 1) / 4 - avkOpImageX[o] / 4 > 1 Or (avkOpImageY[o] + copyRows - 1) / 4 - avkOpImageY[o] / 4 > 1)) Or (avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG And (avkOpImageX[o] + copyBytes / 4 - 1) / 4 - avkOpImageX[o] / 4 <= 1 And (avkOpImageY[o] + copyRows - 1) / 4 - avkOpImageY[o] / 4 <= 1)
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid or oversized interior UIF grid upload (Anvil code -20004); nothing was submitted.")
              EndIf
            Else
              If sourcePitch - 16 > 32767 Or ((copyBytes % 16) <> 0 And sourcePitch - (copyBytes % 16) > 32767) Or avkOpImageX[o] < 0 Or avkOpImageY[o] < 0 Or (avkOpImageX[o] % 4) <> 0 Or (avkOpImageY[o] % 4) <> 0 Or avkOpImageX[o] > avkImgW[target] - copyBytes / 4 Or avkOpImageY[o] > avkImgH[target] - copyRows Or ((copyBytes - 4) / 16 + 1) * ((copyRows - 1) / 4 + 1) > #ANVIL_VK_TILED_RECT_MAX_UTILES Or ((copyBytes % 16) <> 0 And avkOpImageX[o] <> avkImgW[target] - copyBytes / 4) Or ((copyRows % 4) <> 0 And avkOpImageY[o] <> avkImgH[target] - copyRows)
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial buffer-to-optimal tile rectangle (Anvil code -20004); nothing was submitted.")
              EndIf
            EndIf
            destinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[o]))
            sourceBufferBytes = AnvilVkBufferSize(avkOpBuffer[o]) : sourceBufferBase = AnvilVkBufferAddress(avkOpBuffer[o])
            If sourceBufferBytes < 1 Or sourceBufferBase = 0 Or avkImageRowsOverlap(sourceBufferBase, sourceBufferBytes, sourceBufferBytes, 1, destinationBase, avkImgLayerBytes[target], avkImgLayerBytes[target], 1) <> 0
              ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping partial source-buffer and optimal-image allocations (Anvil code -20001); nothing was submitted.")
            EndIf
            linearTiledRect\windowBase = avkHeapBase : linearTiledRect\windowBytes = avkHeapBytes
            linearTiledRect\sourceBase = sourceBase : linearTiledRect\sourceBytes = sourceSpan : linearTiledRect\sourcePitch = sourcePitch
            linearTiledRect\sourceViewWidth = copyBytes / 4 : linearTiledRect\sourceViewHeight = copyRows
            linearTiledRect\destinationBase = destinationBase : linearTiledRect\destinationBytes = avkImgLayerBytes[target]
            linearTiledRect\width = avkImgW[target] : linearTiledRect\height = avkImgH[target]
            linearTiledRect\destinationLayout = avkImgBackendLayout[target]
            linearTiledRect\paddedWidth = avkImgPaddedW[target] : linearTiledRect\paddedHeight = avkImgPaddedH[target]
            linearTiledRect\sourceX = 0 : linearTiledRect\sourceY = 0
            linearTiledRect\destinationX = avkOpImageX[o] : linearTiledRect\destinationY = avkOpImageY[o]
            linearTiledRect\regionWidth = copyBytes / 4 : linearTiledRect\regionHeight = copyRows
            If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG
              If avkBackendLinearTiledMicroCopyValidate(@linearTiledRect) <> 0
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid one-utile micro DMA copy (Anvil code -20004); nothing was submitted.")
              EndIf
            ElseIf avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
              If avkBackendLinearTiledGridCopyValidate(@linearTiledRect) <> 0
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid per-tile UIF grid DMA copy (Anvil code -20004); nothing was submitted.")
              EndIf
            Else
              If avkBackendLinearTiledRectCopyValidate(@linearTiledRect) <> 0
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial buffer-to-optimal DMA scatter (Anvil code -20004); nothing was submitted.")
              EndIf
            EndIf
            other = avkOpNext[o]
            While other <> 0
              If avkOpKind[other] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE And avkOpDstOffset[other] = #ANVIL_VK_BUFFER_TILED_RECT_TAG
                If avkRefSlot[avkRefIndex(c, avkOpRef[other])] <> target
                  ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found partial optimal uploads targeting different images (Anvil code -20004); nothing was submitted.")
                EndIf
                otherBytes = avkOpSourcePitch[other] : otherRows = avkOpRows[other]
                If otherBytes < 4 Or (otherBytes % 4) <> 0 Or otherRows < 1 Or (avkOpImageX[o] < avkOpImageX[other] + otherBytes / 4 And avkOpImageX[other] < avkOpImageX[o] + copyBytes / 4 And avkOpImageY[o] < avkOpImageY[other] + otherRows And avkOpImageY[other] < avkOpImageY[o] + copyRows)
                  ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found overlapping or malformed ordered partial optimal destinations (Anvil code -20004); nothing was submitted.")
                EndIf
                If avkCopyBufferResolve(avkOpBuffer[other], d, avkOpBufferOffset[other], avkOpSourceBytes[other], @otherSourceBase, avkImageCopyAlignment(target)) = 0
                  ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale later partial upload source (Anvil code -20004); nothing was submitted.")
                EndIf
                If avkImageRowsOverlap(sourceBase, sourceSpan, sourceSpan, 1, otherSourceBase, avkOpSourceBytes[other], avkOpSourceBytes[other], 1) <> 0
                  ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping ordered partial source spans (Anvil code -20001); nothing was submitted.")
                EndIf
              EndIf
              other = avkOpNext[other]
            Wend
          Else
          If copies + imageCopies + bufferCopies + readbacks > 1 And avkBackendImageCopyBatchReady() = 0
            ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot order multiple optimal-image copies while the backend holds a pending transfer (VkResult -8); nothing was submitted.")
          EndIf
          copy\windowBase = avkHeapBase : copy\windowBytes = avkHeapBytes
          copy\sourceBase = sourceBase : copy\sourceBytes = avkOpSourceBytes[o]
          copy\sourcePitch = avkOpBufferPitch[o]
          copy\destinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[o]))
          copy\destinationBytes = avkImgLayerBytes[target]
          copy\width = avkImgW[target] : copy\height = avkImgH[target]
          copy\destinationLayout = avkImgBackendLayout[target]
          copy\paddedWidth = avkImgPaddedW[target] : copy\paddedHeight = avkImgPaddedH[target]
          copy\timeoutUs = 250000
          If avkBackendImageCopyValidate(@copy) <> 0
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-image TFU source, destination or layout (Anvil code -20004); nothing was submitted.")
          EndIf
          EndIf
        ElseIf avkImageStorageTiling(target) = #VK_IMAGE_TILING_LINEAR
          copyBytes = avkOpSourcePitch[o]
          sourcePitch = avkOpBufferPitch[o]
          copyRows = avkOpRows[o]
          If copyBytes < 1 Or sourcePitch < copyBytes Or copyRows < 1 Or (copyRows - 1) * sourcePitch + copyBytes <> avkOpSourceBytes[o]
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid linear buffer-to-image row shape (Anvil code -20004); nothing was submitted.")
          EndIf
          destinationPitch = avkImgPitch[target]
          If copyBytes > destinationPitch Or avkOpDstOffset[o] < 0 Or avkOpDstOffset[o] + (copyRows - 1) * destinationPitch + copyBytes > avkImgLayerBytes[target]
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid linear buffer-to-image destination row span (Anvil code -20004); nothing was submitted.")
          EndIf
          destinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[o])) + avkOpDstOffset[o]
          If avkImageRowsOverlap(sourceBase, sourcePitch, copyBytes, copyRows, destinationBase, destinationPitch, copyBytes, copyRows) <> 0
            ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping buffer-to-image source and destination memory (Anvil code -20001); nothing was submitted.")
          EndIf
          other = avkOpNext[o]
          While other <> 0
            If avkOpKind[other] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE And avkOpCopyGroup[other] = avkOpCopyGroup[o]
              otherBytes = avkOpSourcePitch[other]
              otherRows = avkOpRows[other]
              If otherBytes < 1 Or otherRows < 1 Or avkCopyBufferResolve(avkOpBuffer[other], d, avkOpBufferOffset[other], avkOpSourceBytes[other], @otherSourceBase, avkImageCopyAlignment(target)) = 0
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale source in the buffer-to-image array (Anvil code -20004); nothing was submitted.")
              EndIf
              otherDestinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[other])) + avkOpDstOffset[other]
              If avkImageRowsOverlap(sourceBase, sourcePitch, copyBytes, copyRows, otherDestinationBase, destinationPitch, otherBytes, otherRows) <> 0 Or avkImageRowsOverlap(otherSourceBase, avkOpBufferPitch[other], otherBytes, otherRows, destinationBase, destinationPitch, copyBytes, copyRows) <> 0 Or avkImageRowsOverlap(destinationBase, destinationPitch, copyBytes, copyRows, otherDestinationBase, destinationPitch, otherBytes, otherRows) <> 0
                ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping source and destination memory or two destinations in one buffer-to-image array (Anvil code -20001); no DMA was started.")
              EndIf
            EndIf
            other = avkOpNext[other]
          Wend
        Else
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an unsupported buffer-to-image destination tiling (Anvil code -20004); nothing was submitted.")
        EndIf
      EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  o = avkCbOpHead[c]
  While o <> 0
  If avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE
    imageCopyOp = o
    sourceImageSlot = avkRefSlot[avkRefIndex(c, avkOpRef[imageCopyOp])]
    destinationImageSlot = avkRefSlot[avkRefIndex(c, avkOpDstRef[imageCopyOp])]
    If sourceImageSlot < 1 Or destinationImageSlot < 1 Or avkImgBound[sourceImageSlot] = 0 Or avkImgBound[destinationImageSlot] = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale or incompatible image-copy resource (Anvil code -20004); nothing was submitted.")
    EndIf
    If avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(destinationImageSlot) = #VK_IMAGE_TILING_OPTIMAL
      If avkOpRows[imageCopyOp] = 1 Or avkOpRows[imageCopyOp] = 3 Or avkOpRows[imageCopyOp] = 6
        copyBytes = avkOpSourceBytes[imageCopyOp]
        copyRows = avkOpSourcePitch[imageCopyOp]
        If copyBytes < 4 Or (copyBytes % 4) <> 0 Or copyRows < 1 Or avkOpImageX[imageCopyOp] < 0 Or avkOpImageY[imageCopyOp] < 0 Or avkOpBufferOffset[imageCopyOp] < 0 Or avkOpBufferPitch[imageCopyOp] < 0 Or avkOpImageX[imageCopyOp] > avkImgW[sourceImageSlot] - copyBytes / 4 Or avkOpImageY[imageCopyOp] > avkImgH[sourceImageSlot] - copyRows Or avkOpBufferOffset[imageCopyOp] > avkImgW[destinationImageSlot] - copyBytes / 4 Or avkOpBufferPitch[imageCopyOp] > avkImgH[destinationImageSlot] - copyRows
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial optimal-image rectangle (Anvil code -20004); nothing was submitted.")
        EndIf
        If avkOpRows[imageCopyOp] = 3
          If copyBytes > 16 Or copyRows > 4 Or (avkOpImageX[imageCopyOp] % 4) + copyBytes / 4 > 4 Or (avkOpImageY[imageCopyOp] % 4) + copyRows > 4 Or (avkOpBufferOffset[imageCopyOp] % 4) + copyBytes / 4 > 4 Or (avkOpBufferPitch[imageCopyOp] % 4) + copyRows > 4
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a micro copy crossing a source or destination UIF utile (Anvil code -20004); nothing was submitted.")
          EndIf
        ElseIf avkOpRows[imageCopyOp] = 6
          If (copyBytes % 16) = 0 And (copyRows % 4) = 0 Or (avkOpImageX[imageCopyOp] % 4) <> 0 Or (avkOpImageY[imageCopyOp] % 4) <> 0 Or (avkOpBufferOffset[imageCopyOp] % 4) <> 0 Or (avkOpBufferPitch[imageCopyOp] % 4) <> 0 Or ((copyBytes - 4) / 16 + 1) * ((copyRows - 1) / 4 + 1) > #ANVIL_VK_TILED_RECT_MAX_UTILES Or ((copyBytes % 16) <> 0 And (avkOpImageX[imageCopyOp] <> avkImgW[sourceImageSlot] - copyBytes / 4 Or avkOpBufferOffset[imageCopyOp] <> avkImgW[destinationImageSlot] - copyBytes / 4)) Or ((copyRows % 4) <> 0 And (avkOpImageY[imageCopyOp] <> avkImgH[sourceImageSlot] - copyRows Or avkOpBufferPitch[imageCopyOp] <> avkImgH[destinationImageSlot] - copyRows))
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found invalid short optimal-image edge tiles (Anvil code -20004); nothing was submitted.")
          EndIf
        ElseIf copyBytes < 16 Or (copyBytes % 16) <> 0 Or copyRows < 4 Or (copyRows % 4) <> 0 Or (avkOpImageX[imageCopyOp] % 4) <> 0 Or (avkOpImageY[imageCopyOp] % 4) <> 0 Or (avkOpBufferOffset[imageCopyOp] % 4) <> 0 Or (avkOpBufferPitch[imageCopyOp] % 4) <> 0 Or ((copyBytes / 16) * (copyRows / 4)) > #ANVIL_VK_TILED_RECT_MAX_UTILES
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found unaligned or excessive partial optimal-image tiles (Anvil code -20004); nothing was submitted.")
        EndIf
        sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
        destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
        If avkImageRowsOverlap(sourceBase, avkImgSize[sourceImageSlot], avkImgSize[sourceImageSlot], 1, destinationBase, avkImgSize[destinationImageSlot], avkImgSize[destinationImageSlot], 1) <> 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping optimal-image allocations (Anvil code -20001); nothing was submitted.")
        EndIf
        tiledRect\windowBase = avkHeapBase : tiledRect\windowBytes = avkHeapBytes
        tiledRect\sourceBase = sourceBase : tiledRect\sourceBytes = avkImgSize[sourceImageSlot]
        tiledRect\destinationBase = destinationBase : tiledRect\destinationBytes = avkImgSize[destinationImageSlot]
        tiledRect\width = avkImgW[sourceImageSlot] : tiledRect\height = avkImgH[sourceImageSlot]
        tiledRect\sourceLayout = avkImgBackendLayout[sourceImageSlot] : tiledRect\destinationLayout = avkImgBackendLayout[destinationImageSlot]
        tiledRect\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledRect\paddedHeight = avkImgPaddedH[sourceImageSlot]
        tiledRect\sourceX = avkOpImageX[imageCopyOp] : tiledRect\sourceY = avkOpImageY[imageCopyOp]
        tiledRect\destinationX = avkOpBufferOffset[imageCopyOp] : tiledRect\destinationY = avkOpBufferPitch[imageCopyOp]
        tiledRect\regionWidth = copyBytes / 4 : tiledRect\regionHeight = copyRows
        If avkImgW[sourceImageSlot] <> avkImgW[destinationImageSlot] Or avkImgH[sourceImageSlot] <> avkImgH[destinationImageSlot] Or avkImgPaddedW[sourceImageSlot] <> avkImgPaddedW[destinationImageSlot] Or avkImgPaddedH[sourceImageSlot] <> avkImgPaddedH[destinationImageSlot]
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial optimal-image DMA copy or changed image layout (Anvil code -20004); nothing was submitted.")
        EndIf
        If avkOpRows[imageCopyOp] = 3
          If avkBackendTiledMicroCopyValidate(@tiledRect) <> 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid one-utile optimal-image DMA copy (Anvil code -20004); nothing was submitted.") : EndIf
        ElseIf avkOpRows[imageCopyOp] = 6
          If avkBackendTiledEdgeTailCopyValidate(@tiledRect) <> 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found invalid optimal-image edge-tail DMA preflight (Anvil code -20004); nothing was submitted.") : EndIf
        Else
          If avkBackendTiledRectCopyValidate(@tiledRect) <> 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial optimal-image DMA copy (Anvil code -20004); nothing was submitted.") : EndIf
        EndIf
      Else
      If copies + imageCopies + bufferCopies + readbacks > 1 And avkBackendImageCopyBatchReady() = 0
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot order optimal-image copies while the backend holds a pending transfer (VkResult -8); nothing was submitted.")
      EndIf
      tiledCopy\windowBase = avkHeapBase : tiledCopy\windowBytes = avkHeapBytes
      tiledCopy\sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
      tiledCopy\sourceBytes = avkImgSize[sourceImageSlot]
      tiledCopy\destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
      tiledCopy\destinationBytes = avkImgSize[destinationImageSlot]
      tiledCopy\width = avkImgW[sourceImageSlot] : tiledCopy\height = avkImgH[sourceImageSlot]
      tiledCopy\sourceLayout = avkImgBackendLayout[sourceImageSlot] : tiledCopy\destinationLayout = avkImgBackendLayout[destinationImageSlot]
      tiledCopy\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledCopy\paddedHeight = avkImgPaddedH[sourceImageSlot]
      tiledCopy\timeoutUs = 250000
      If avkImgW[sourceImageSlot] <> avkImgW[destinationImageSlot] Or avkImgH[sourceImageSlot] <> avkImgH[destinationImageSlot] Or avkImgPaddedW[sourceImageSlot] <> avkImgPaddedW[destinationImageSlot] Or avkImgPaddedH[sourceImageSlot] <> avkImgPaddedH[destinationImageSlot] Or avkBackendTiledImageCopyValidate(@tiledCopy) <> 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-image TFU copy or changed resource layout (Anvil code -20004); nothing was submitted.")
      EndIf
      EndIf
    ElseIf avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(destinationImageSlot) = #VK_IMAGE_TILING_LINEAR
      copyBytes = avkOpSourceBytes[imageCopyOp]
      copyRows = avkOpSourcePitch[imageCopyOp]
      destinationPitch = avkImgPitch[destinationImageSlot]
      If copyBytes < 4 Or (copyBytes % 4) <> 0 Or copyRows < 1 Or avkOpImageX[imageCopyOp] < 0 Or avkOpImageY[imageCopyOp] < 0 Or avkOpBufferOffset[imageCopyOp] < 0 Or avkOpBufferPitch[imageCopyOp] < 0 Or avkOpImageX[imageCopyOp] > avkImgW[sourceImageSlot] - copyBytes / 4 Or avkOpImageY[imageCopyOp] > avkImgH[sourceImageSlot] - copyRows Or avkOpBufferOffset[imageCopyOp] > avkImgW[destinationImageSlot] - copyBytes / 4 Or avkOpBufferPitch[imageCopyOp] > avkImgH[destinationImageSlot] - copyRows
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-to-linear image-copy rectangle (Anvil code -20004); nothing was submitted.")
      EndIf
      If avkOpDstOffset[imageCopyOp] <> avkOpBufferPitch[imageCopyOp] * destinationPitch + avkOpBufferOffset[imageCopyOp] * #ANVIL_VK_BGRA8_TEXEL_BYTES
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an altered optimal-to-linear destination offset (Anvil code -20004); nothing was submitted.")
      EndIf
      If avkOpRows[imageCopyOp] = 4
        If copyBytes > 16 Or copyRows > 4 Or (avkOpImageX[imageCopyOp] % 4) + copyBytes / 4 > 4 Or (avkOpImageY[imageCopyOp] % 4) + copyRows > 4 Or destinationPitch - copyBytes > 32767
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an optimal-to-linear micro copy crossing a UIF utile or DMA stride (Anvil code -20004); nothing was submitted.")
        EndIf
      ElseIf (avkOpImageX[imageCopyOp] % 4) <> 0 Or (avkOpImageY[imageCopyOp] % 4) <> 0 Or ((copyBytes % 16) <> 0 And avkOpImageX[imageCopyOp] <> avkImgW[sourceImageSlot] - copyBytes / 4) Or ((copyRows % 4) <> 0 And avkOpImageY[imageCopyOp] <> avkImgH[sourceImageSlot] - copyRows)
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an unaligned optimal-to-linear image-copy rectangle (Anvil code -20004); nothing was submitted.")
      EndIf
      If copyBytes > destinationPitch Or avkOpDstOffset[imageCopyOp] + (copyRows - 1) * destinationPitch + copyBytes > avkImgSize[destinationImageSlot]
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found optimal-to-linear destination rows outside the image allocation (Anvil code -20004); nothing was submitted.")
      EndIf
      sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
      destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
      If avkImageRowsOverlap(sourceBase, avkImgSize[sourceImageSlot], avkImgSize[sourceImageSlot], 1, destinationBase, avkImgSize[destinationImageSlot], avkImgSize[destinationImageSlot], 1) <> 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping optimal-to-linear image allocations (Anvil code -20001); nothing was submitted.")
      EndIf
      tiledRead\windowBase = avkHeapBase : tiledRead\windowBytes = avkHeapBytes
      tiledRead\sourceBase = sourceBase
      tiledRead\sourceBytes = avkImgSize[sourceImageSlot]
      tiledRead\destinationBase = destinationBase + avkOpDstOffset[imageCopyOp]
      tiledRead\destinationBytes = (copyRows - 1) * destinationPitch + copyBytes
      tiledRead\destinationPitch = destinationPitch
      tiledRead\width = avkImgW[sourceImageSlot] : tiledRead\height = avkImgH[sourceImageSlot]
      tiledRead\sourceLayout = avkImgBackendLayout[sourceImageSlot]
      tiledRead\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledRead\paddedHeight = avkImgPaddedH[sourceImageSlot]
      tiledRead\sourceX = avkOpImageX[imageCopyOp] : tiledRead\sourceY = avkOpImageY[imageCopyOp]
      tiledRead\regionWidth = copyBytes / #ANVIL_VK_BGRA8_TEXEL_BYTES : tiledRead\regionHeight = copyRows
      If avkImgW[sourceImageSlot] <> avkImgW[destinationImageSlot] Or avkImgH[sourceImageSlot] <> avkImgH[destinationImageSlot]
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-to-linear DMA readback or changed image layout (Anvil code -20004); nothing was submitted.")
      EndIf
      If avkOpRows[imageCopyOp] = 4
        If avkBackendTiledMicroReadbackValidate(@tiledRead) <> 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-to-linear one-utile DMA copy (Anvil code -20004); nothing was submitted.") : EndIf
      Else
        If avkBackendTiledReadbackValidate(@tiledRead) <> 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-to-linear DMA readback (Anvil code -20004); nothing was submitted.") : EndIf
      EndIf
    ElseIf avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_LINEAR And avkImageStorageTiling(destinationImageSlot) = #VK_IMAGE_TILING_OPTIMAL
      If avkOpRows[imageCopyOp] = 2 Or avkOpRows[imageCopyOp] = 5
        copyBytes = avkOpSourceBytes[imageCopyOp] : copyRows = avkOpSourcePitch[imageCopyOp]
        sourcePitch = avkImgPitch[sourceImageSlot]
        If copyBytes < 4 Or (copyBytes % 4) <> 0 Or copyRows < 1 Or avkOpImageX[imageCopyOp] < 0 Or avkOpImageY[imageCopyOp] < 0 Or avkOpBufferOffset[imageCopyOp] < 0 Or avkOpBufferPitch[imageCopyOp] < 0 Or avkOpImageX[imageCopyOp] > avkImgW[sourceImageSlot] - copyBytes / 4 Or avkOpImageY[imageCopyOp] > avkImgH[sourceImageSlot] - copyRows Or avkOpBufferOffset[imageCopyOp] > avkImgW[destinationImageSlot] - copyBytes / 4 Or avkOpBufferPitch[imageCopyOp] > avkImgH[destinationImageSlot] - copyRows
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid partial linear-to-optimal rectangle (Anvil code -20004); nothing was submitted.")
        EndIf
        If sourcePitch < avkImgW[sourceImageSlot] * 4 Or (sourcePitch % 4) <> 0 Or avkImgSize[sourceImageSlot] < sourcePitch * avkImgH[sourceImageSlot] Or avkOpImageY[imageCopyOp] * sourcePitch + avkOpImageX[imageCopyOp] * 4 + (copyRows - 1) * sourcePitch + copyBytes > avkImgSize[sourceImageSlot]
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found changed linear source pitch or rows outside its allocation (Anvil code -20004); nothing was submitted.")
        EndIf
        If avkOpRows[imageCopyOp] = 5
          If copyBytes > 16 Or copyRows > 4 Or (avkOpBufferOffset[imageCopyOp] % 4) + copyBytes / 4 > 4 Or (avkOpBufferPitch[imageCopyOp] % 4) + copyRows > 4 Or sourcePitch - copyBytes > 32767
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a linear-to-optimal micro copy crossing a UIF utile or DMA stride (Anvil code -20004); nothing was submitted.")
          EndIf
        ElseIf copyBytes < 16 Or (copyBytes % 16) <> 0 Or copyRows < 4 Or (copyRows % 4) <> 0 Or (avkOpBufferOffset[imageCopyOp] % 4) <> 0 Or (avkOpBufferPitch[imageCopyOp] % 4) <> 0 Or (copyBytes / 16) * (copyRows / 4) > #ANVIL_VK_TILED_RECT_MAX_UTILES Or sourcePitch - 16 > 32767
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found unaligned or excessive linear-to-optimal tiles or a changed source pitch (Anvil code -20004); nothing was submitted.")
        EndIf
        sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
        destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
        If avkImageRowsOverlap(sourceBase, avkImgSize[sourceImageSlot], avkImgSize[sourceImageSlot], 1, destinationBase, avkImgSize[destinationImageSlot], avkImgSize[destinationImageSlot], 1) <> 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping linear-to-optimal image allocations (Anvil code -20001); nothing was submitted.")
        EndIf
        linearTiledRect\windowBase = avkHeapBase : linearTiledRect\windowBytes = avkHeapBytes
        linearTiledRect\sourceBase = sourceBase : linearTiledRect\sourceBytes = avkImgSize[sourceImageSlot] : linearTiledRect\sourcePitch = sourcePitch
        linearTiledRect\sourceViewWidth = avkImgW[sourceImageSlot] : linearTiledRect\sourceViewHeight = avkImgH[sourceImageSlot]
        linearTiledRect\destinationBase = destinationBase : linearTiledRect\destinationBytes = avkImgSize[destinationImageSlot]
        linearTiledRect\width = avkImgW[sourceImageSlot] : linearTiledRect\height = avkImgH[sourceImageSlot]
        linearTiledRect\destinationLayout = avkImgBackendLayout[destinationImageSlot]
        linearTiledRect\paddedWidth = avkImgPaddedW[destinationImageSlot] : linearTiledRect\paddedHeight = avkImgPaddedH[destinationImageSlot]
        linearTiledRect\sourceX = avkOpImageX[imageCopyOp] : linearTiledRect\sourceY = avkOpImageY[imageCopyOp]
        linearTiledRect\destinationX = avkOpBufferOffset[imageCopyOp] : linearTiledRect\destinationY = avkOpBufferPitch[imageCopyOp]
        linearTiledRect\regionWidth = copyBytes / 4 : linearTiledRect\regionHeight = copyRows
        If avkImgW[sourceImageSlot] <> avkImgW[destinationImageSlot] Or avkImgH[sourceImageSlot] <> avkImgH[destinationImageSlot]
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found changed linear-to-optimal image extents (Anvil code -20004); nothing was submitted.")
        EndIf
        If avkOpRows[imageCopyOp] = 5
          If avkBackendLinearTiledMicroCopyValidate(@linearTiledRect) <> 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid linear-to-optimal one-utile DMA copy (Anvil code -20004); nothing was submitted.") : EndIf
        ElseIf avkBackendLinearTiledRectCopyValidate(@linearTiledRect) <> 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid linear-to-optimal DMA scatter or changed image layout (Anvil code -20004); nothing was submitted.")
        EndIf
      Else
      If copies + imageCopies + bufferCopies + readbacks > 1 And avkBackendImageCopyBatchReady() = 0
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot order linear-to-optimal image copies while the backend holds a pending transfer (VkResult -8); nothing was submitted.")
      EndIf
      copy\windowBase = avkHeapBase : copy\windowBytes = avkHeapBytes
      copy\sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
      copy\sourceBytes = avkImgSize[sourceImageSlot]
      copy\sourcePitch = avkImgPitch[sourceImageSlot]
      copy\destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
      copy\destinationBytes = avkImgSize[destinationImageSlot]
      copy\width = avkImgW[sourceImageSlot] : copy\height = avkImgH[sourceImageSlot]
      copy\destinationLayout = avkImgBackendLayout[destinationImageSlot]
      copy\paddedWidth = avkImgPaddedW[destinationImageSlot] : copy\paddedHeight = avkImgPaddedH[destinationImageSlot]
      copy\timeoutUs = 250000
      If avkImgW[sourceImageSlot] <> avkImgW[destinationImageSlot] Or avkImgH[sourceImageSlot] <> avkImgH[destinationImageSlot] Or avkBackendImageCopyValidate(@copy) <> 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid linear-to-optimal TFU source, destination or layout (Anvil code -20004); nothing was submitted.")
      EndIf
      EndIf
    ElseIf avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_LINEAR And avkImageStorageTiling(destinationImageSlot) = #VK_IMAGE_TILING_LINEAR
    sourcePitch = avkImgPitch[sourceImageSlot]
    destinationPitch = avkImgPitch[destinationImageSlot]
    copyBytes = avkOpSourceBytes[imageCopyOp]
    copyRows = avkOpSourcePitch[imageCopyOp]
    If copyBytes < 1 Or copyRows < 1 Or copyBytes > sourcePitch Or copyBytes > destinationPitch Or avkOpBufferOffset[imageCopyOp] < 0 Or avkOpDstOffset[imageCopyOp] < 0 Or avkOpBufferOffset[imageCopyOp] + (copyRows - 1) * sourcePitch + copyBytes > avkImgSize[sourceImageSlot] Or avkOpDstOffset[imageCopyOp] + (copyRows - 1) * destinationPitch + copyBytes > avkImgSize[destinationImageSlot]
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid image-copy rectangle or changed image pitch (Anvil code -20004); nothing was submitted.")
    EndIf
    sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot] + avkOpBufferOffset[imageCopyOp]
    destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot] + avkOpDstOffset[imageCopyOp]
    ; The accessed source and destination row intervals must be disjoint,
    ; including when two distinct VkImage handles alias one allocation.
    sourceRow = 0 : destinationRow = 0
    While sourceRow < copyRows And destinationRow < copyRows
      sourceRowBase = sourceBase + sourceRow * sourcePitch
      destinationRowBase = destinationBase + destinationRow * destinationPitch
      If sourceRowBase < destinationRowBase + copyBytes And destinationRowBase < sourceRowBase + copyBytes
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping image-copy source and destination texels (Anvil code -20001); nothing was submitted.")
      EndIf
      If sourceRowBase + copyBytes <= destinationRowBase
        sourceRow = sourceRow + 1
      Else
        destinationRow = destinationRow + 1
      EndIf
    Wend
    other = avkOpNext[o]
    While other <> 0
      If avkOpKind[other] = #ANVIL_VK_OP_COPY_IMAGE And avkOpCopyGroup[other] = avkOpCopyGroup[o]
        otherSourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot] + avkOpBufferOffset[other]
        otherDestinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot] + avkOpDstOffset[other]
        otherBytes = avkOpSourceBytes[other]
        otherRows = avkOpSourcePitch[other]
        If avkImageRowsOverlap(sourceBase, sourcePitch, copyBytes, copyRows, otherDestinationBase, destinationPitch, otherBytes, otherRows) <> 0 Or avkImageRowsOverlap(destinationBase, destinationPitch, copyBytes, copyRows, otherSourceBase, sourcePitch, otherBytes, otherRows) <> 0 Or avkImageRowsOverlap(destinationBase, destinationPitch, copyBytes, copyRows, otherDestinationBase, destinationPitch, otherBytes, otherRows) <> 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping accessed texels across one vkCmdCopyImage region array (Anvil code -20001); no DMA was started.")
        EndIf
      EndIf
      other = avkOpNext[other]
    Wend
    Else
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found mismatched image-copy tiling (Anvil code -20004); nothing was submitted.")
    EndIf
  EndIf
  o = avkOpNext[o]
  Wend
  If readbacks > 0
    o = avkCbOpHead[c]
    While o <> 0
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER
        sourceImageSlot = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
        copyBytes = avkOpSourceBytes[o]
        copyRows = avkOpSourcePitch[o]
        If sourceImageSlot < 1 Or avkImgBound[sourceImageSlot] = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale image-to-buffer source (Anvil code -20004); nothing was submitted.")
        EndIf
        If avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_OPTIMAL
          destinationPitch = avkOpBufferPitch[o]
          If copyBytes < 4 Or (copyBytes % 4) <> 0 Or copyRows < 1 Or destinationPitch < copyBytes Or avkOpImageX[o] < 0 Or avkOpImageY[o] < 0 Or avkOpImageX[o] > avkImgW[sourceImageSlot] - copyBytes / 4 Or avkOpImageY[o] > avkImgH[sourceImageSlot] - copyRows
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-image readback rectangle (Anvil code -20004); nothing was submitted.")
          EndIf
          If avkOpRows[o] = 1
            If copyBytes > 16 Or copyRows > 4 Or (avkOpImageX[o] % 4) + copyBytes / 4 > 4 Or (avkOpImageY[o] % 4) + copyRows > 4 Or destinationPitch - copyBytes > 32767
              ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an interior readback crossing a UIF utile or DMA stride (Anvil code -20004); nothing was submitted.")
            EndIf
          ElseIf (avkOpImageX[o] % 4) <> 0 Or (avkOpImageY[o] % 4) <> 0 Or ((copyBytes % 16) <> 0 And avkOpImageX[o] <> avkImgW[sourceImageSlot] - copyBytes / 4) Or ((copyRows % 4) <> 0 And avkOpImageY[o] <> avkImgH[sourceImageSlot] - copyRows)
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an unaligned optimal-image readback rectangle (Anvil code -20004); nothing was submitted.")
          EndIf
          If avkTransferBufferResolve(avkOpBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpBufferOffset[o], (copyRows - 1) * destinationPitch + copyBytes, @destinationBase) = 0
            ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale optimal-image readback buffer (Anvil code -20004); nothing was submitted.")
          EndIf
          tiledRead\windowBase = avkHeapBase : tiledRead\windowBytes = avkHeapBytes
          tiledRead\sourceBase = avkRefAddress(avkRefIndex(c,avkOpRef[o]))
          tiledRead\sourceBytes = avkImgLayerBytes[sourceImageSlot]
          tiledRead\destinationBase = destinationBase
          tiledRead\destinationBytes = (copyRows - 1) * destinationPitch + copyBytes
          tiledRead\destinationPitch = destinationPitch
          tiledRead\width = avkImgW[sourceImageSlot] : tiledRead\height = avkImgH[sourceImageSlot]
          tiledRead\sourceLayout = avkImgBackendLayout[sourceImageSlot]
          tiledRead\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledRead\paddedHeight = avkImgPaddedH[sourceImageSlot]
          tiledRead\sourceX = avkOpImageX[o] : tiledRead\sourceY = avkOpImageY[o]
          tiledRead\regionWidth = copyBytes / 4 : tiledRead\regionHeight = copyRows
          If avkOpRows[o] = 1
            destinationBufferBase = AnvilVkBufferAddress(avkOpBuffer[o]) : destinationBufferBytes = AnvilVkBufferSize(avkOpBuffer[o])
            If destinationBufferBase <= 0 Or destinationBufferBytes < tiledRead\destinationBytes Or tiledRead\sourceBase < destinationBufferBase + destinationBufferBytes And destinationBufferBase < tiledRead\sourceBase + tiledRead\sourceBytes
              ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping full image and buffer ranges for an interior readback (Anvil code -20001); nothing was submitted.")
            EndIf
            If avkBackendTiledMicroReadbackValidate(@tiledRead) <> 0
              ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid one-utile optimal-image DMA readback (Anvil code -20004); nothing was submitted.")
            EndIf
          Else
            If avkBackendTiledReadbackValidate(@tiledRead) <> 0
              ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid optimal-image DMA readback (Anvil code -20004); nothing was submitted.")
            EndIf
          EndIf
          o = avkOpNext[o]
          Continue
        EndIf
        If avkImageStorageTiling(sourceImageSlot) <> #VK_IMAGE_TILING_LINEAR
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an unsupported image-to-buffer tiling (Anvil code -20004); nothing was submitted.")
        EndIf
        sourcePitch = avkImgPitch[sourceImageSlot]
        destinationPitch = avkOpBufferPitch[o]
        If copyBytes < 1 Or copyRows < 1 Or copyBytes > sourcePitch Or destinationPitch < copyBytes Or avkOpDstOffset[o] < 0 Or avkOpDstOffset[o] + (copyRows - 1) * sourcePitch + copyBytes > avkImgLayerBytes[sourceImageSlot]
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid image-to-buffer rectangle or changed image pitch (Anvil code -20004); nothing was submitted.")
        EndIf
        If avkTransferBufferResolve(avkOpBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpBufferOffset[o], (copyRows - 1) * destinationPitch + copyBytes, @destinationBase) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale or undersized image-to-buffer destination (Anvil code -20004); nothing was submitted.")
        EndIf
        sourceBase = avkRefAddress(avkRefIndex(c,avkOpRef[o])) + avkOpDstOffset[o]
        If avkImageRowsOverlap(sourceBase, sourcePitch, copyBytes, copyRows, destinationBase, destinationPitch, copyBytes, copyRows) <> 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping image-to-buffer source and destination memory (Anvil code -20001); nothing was submitted.")
        EndIf
        other = avkOpNext[o]
        While other <> 0
          If avkOpKind[other] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER And avkOpCopyGroup[other] = avkOpCopyGroup[o]
            otherBytes = avkOpSourceBytes[other]
            otherRows = avkOpSourcePitch[other]
            otherSourceBase = avkRefAddress(avkRefIndex(c,avkOpRef[other])) + avkOpDstOffset[other]
            If avkTransferBufferResolve(avkOpBuffer[other], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpBufferOffset[other], (otherRows - 1) * avkOpBufferPitch[other] + otherBytes, @otherDestinationBase) = 0
              ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a stale image-to-buffer destination in the readback array (Anvil code -20004); nothing was submitted.")
            EndIf
            If avkImageRowsOverlap(sourceBase, sourcePitch, copyBytes, copyRows, otherDestinationBase, avkOpBufferPitch[other], otherBytes, otherRows) <> 0 Or avkImageRowsOverlap(otherSourceBase, sourcePitch, otherBytes, otherRows, destinationBase, destinationPitch, copyBytes, copyRows) <> 0 Or avkImageRowsOverlap(destinationBase, destinationPitch, copyBytes, copyRows, otherDestinationBase, avkOpBufferPitch[other], otherBytes, otherRows) <> 0
              ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping source and destination memory or two destinations in one readback array (Anvil code -20001); no DMA was started.")
            EndIf
          EndIf
          other = avkOpNext[other]
        Wend
      EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  If bufferCopies > 0
    o = avkCbOpHead[c]
    While o <> 0
      If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER
        If avkTransferBufferResolve(avkOpBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_SRC_BIT, avkOpBufferOffset[o], avkOpSourceBytes[o], @sourceBase) = 0 Or avkTransferBufferResolve(avkOpDstBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpDstOffset[o], avkOpSourceBytes[o], @destinationBase) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a recorded buffer copy now names a stale, unbound or wrong-device buffer or range (Anvil code -20004, stale resource); no copy was submitted.")
        EndIf
        If sourceBase < destinationBase + avkOpSourceBytes[o] And destinationBase < sourceBase + avkOpSourceBytes[o]
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found overlapping source and destination memory for vkCmdCopyBuffer (Anvil code -20001, overlapping copy); no copy was submitted.")
        EndIf
      ElseIf avkOpKind[o] = #ANVIL_VK_OP_FILL_BUFFER
        If avkTransferBufferResolve(avkOpBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpBufferOffset[o], avkOpSourceBytes[o], @destinationBase) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a recorded buffer fill now names a stale, unbound or wrong-device destination (Anvil code -20004, stale resource); no transfer was submitted.")
        EndIf
      ElseIf avkOpKind[o] = #ANVIL_VK_OP_UPDATE_BUFFER
        If avkTransferBufferResolve(avkOpBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpBufferOffset[o], avkOpSourceBytes[o], @destinationBase) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a recorded buffer update now names a stale, unbound or wrong-device destination (Anvil code -20004, stale resource); no transfer was submitted.")
        EndIf
      EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  If avkBatchChecking
    If avkBatchScratchBytes<blitBytes : avkBatchScratchBytes=blitBytes : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  leaseRequired = avkBackendGpuLeaseRequired()
  If leaseRequired <> 0
    If avkBackendGpuLeaseAcquire(#ANVIL_VK_GPU_LEASE_QUEUE) = 0
      avkDrawListDiscard()
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "another GPU owner holds the shared lease; queue work was not submitted.")
    EndIf
  EndIf
  If blitBytes>0
    blitScratch=avkBatchScratch
    If blitScratch=0 : blitScratch=avkInternalAlloc(blitBytes) : EndIf
    If blitScratch=0
      If leaseRequired : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY,"The image blit could not reserve GPU scratch.")
    EndIf
  EndIf
  f = 0
  If fence <> #VK_NULL_HANDLE
    f = avkFenceAcquire(d, fence)
    If f <= 0
      If blitScratch : avkFreeSubmitScratch(blitScratch) : EndIf
      If leaseRequired <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      avkDrawListDiscard()
      ProcedureReturn f
    EndIf
  EndIf
  If semaphoreReservation <> #VK_NULL_HANDLE
    job = avkSemaphoreCommit(semaphoreReservation)
    If job <> #VK_SUCCESS
      If blitScratch : avkFreeSubmitScratch(blitScratch) : EndIf
      If leaseRequired <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      If f > 0 : avkFenceRelease(f) : EndIf
      avkDrawListDiscard()
      ProcedureReturn job
    EndIf
  EndIf
  avkFlightComputeScratch = blitScratch
  avkFlightActive = 1
  avkFlightCb = c
  avkFlightClearLayerOffset=0
  avkFlightRenderOp=0 : avkFlightLayer=0 : avkFlightLayerDrawIndex=0 : avkFlightLayerStarted=0
  avkFlightFence = f
  avkFlightSemaphoreReservation = semaphoreReservation
  avkFlightGpuLeaseHeld = leaseRequired : avkFlightBackendAttempted = 0 : avkFlightQuarantined = 0
  avkCmdState[c] = #ANVIL_VK_CB_PENDING
  avkFlightRetain(c)
  avkDrawListRetain(c)
  avkRenderPassRefs(c,1)
  avkCopyBufferRetain(c)
  If avkBatchCount=0 And avkQueuePromoting=0 : avkSubmitCount = avkSubmitCount + 1 : EndIf
  avkFlightNextOp=avkCbOpHead[c]
  ProcedureReturn avkFlightAdvance()
EndProcedure

Procedure.i AnvilVkBackendNativeError()
  ProcedureReturn avkBackendLastNativeError()
EndProcedure

Procedure.i AnvilVkSubmitCount()
  ProcedureReturn avkSubmitCount
EndProcedure

Procedure.i AnvilVkCompleteCount()
  ProcedureReturn avkCompleteCount
EndProcedure

Procedure.i AnvilVkSubmissionOutstanding()
  ProcedureReturn Bool(avkFlightActive Or avkBatchCount Or avkQueuedCount)
EndProcedure

; Ask the backend once whether the outstanding job has finished, and
; settle the submission if it has. Returns 1 if nothing is outstanding.
Procedure.i avkPollOne()
  Define r.i
  If avkFlightActive = 0
    If avkBackendGpuLeaseRequired() <> 0 And avkBackendGpuLeaseState() < 0
      avkFault(#VK_ERROR_DEVICE_LOST, "an external GPU owner left the shared lease quarantined; check the producer's completion telemetry before using this device.")
      ProcedureReturn -1
    EndIf
    ProcedureReturn 1
  EndIf
  If avkFlightQuarantined <> 0
    avkFault(#VK_ERROR_DEVICE_LOST, "a GPU submission has uncertain completion; its resources and synchronization remain quarantined.")
    ProcedureReturn -1
  EndIf
  If avkFlightWaitingForEvents
    If avkFlightAdvance()<>#VK_SUCCESS : ProcedureReturn -1 : EndIf
    ProcedureReturn Bool(avkFlightActive=0)
  EndIf
  r = avkBackendPoll()
  If r < 0
    avkFlightBackendAttempted = 1
    avkFlightComplete(0)
    avkFault(#VK_ERROR_DEVICE_LOST, "the graphics device reported a fault while a submitted clear was running (VkResult -4, VK_ERROR_DEVICE_LOST); the flight may remain quarantined until completion is proven. AnvilVkBackendNativeError() carries the backend's own code.")
    ProcedureReturn -1
  EndIf
  If r = 0 : ProcedureReturn 0 : EndIf
  If avkFlightNextOp <> 0
    If avkFlightAdvance() <> #VK_SUCCESS : ProcedureReturn -1 : EndIf
    ProcedureReturn Bool(avkFlightActive = 0)
  EndIf
  avkFlightComplete(1)
  ProcedureReturn 1
EndProcedure

Procedure.i avkFlightPoll()
  Define rc.i=avkPollOne()
  If rc<0
    If avkBatchCount : avkBatchAbort(#VK_ERROR_DEVICE_LOST) : EndIf
    avkQueueDiscard()
    ProcedureReturn -1
  EndIf
  If avkBatchCount And avkFlightActive=0
    If avkBatchAdvance()<>#VK_SUCCESS : avkQueueDiscard() : ProcedureReturn -1 : EndIf
  EndIf
  If avkQueuedCount And avkBatchCount=0 And avkFlightActive=0
    If avkQueueAdvance()<>#VK_SUCCESS : ProcedureReturn -1 : EndIf
  EndIf
  ProcedureReturn Bool(avkFlightActive=0 And avkBatchCount=0 And avkQueuedCount=0)
EndProcedure

; A VkFence timeout is an unsigned 64-bit nanosecond value. Halving
; before division keeps the finite high-bit values representable as signed
; integers and avoids overflow when rounding up to the backend's microseconds.
Procedure.i avkFenceTimeoutUs(timeoutNs.i)
  Define half.i=(timeoutNs>>1) & $7FFFFFFFFFFFFFFF
  ProcedureReturn half/500 + Bool((half % 500) Or (timeoutNs & 1))
EndProcedure

; Internal renderers can opt into a stall timeout for a bounded submission.
; Public vkWaitForFences callers keep a fixed deadline.
Procedure.i avkWaitForFences(device.i, count.i, *handles, waitAll.i, timeoutNs.i, progressAddress.i)
  Define d.i
  Define s.i
  Define i.i
  Define timeoutUs.i
  Define t0.i
  Define polls.i
  Define signalled.i
  Define pollResult.i
  Define progress.i, completed.i
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If device=avkBatchLostDevice[d] : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If count < 1 Or *handles = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  i = 0
  While i < count
    s = avkFenceSlot(PeekI(*handles + (i * 8)))
    If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If avkFenceDev[s] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
    i = i + 1
  Wend
  timeoutUs=avkFenceTimeoutUs(timeoutNs)
  t0 = avkBackendTicksUs()
  If timeoutNs=0 Or timeoutNs=-1 : progressAddress=0 : EndIf
  If progressAddress <> 0 : progress = PeekI(progressAddress) : EndIf
  polls = 0
  While 1
    ; Count the fences that are signalled now, AFTER giving the device a
    ; chance to finish, so a zero timeout still observes work the backend
    ; has already completed.
    pollResult = avkFlightPoll()
    If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
    signalled = 0
    i = 0
    While i < count
      s = avkFenceSlot(PeekI(*handles + (i * 8)))
      If s <> 0 And avkFenceSignaled[s] <> 0 : signalled = signalled + 1 : EndIf
      i = i + 1
    Wend
    If waitAll <> 0
      If signalled >= count : ProcedureReturn #VK_SUCCESS : EndIf
    Else
      If signalled > 0 : ProcedureReturn #VK_SUCCESS : EndIf
    EndIf
    If timeoutNs = -1 And avkBackendTimedWaits=0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkWaitForFences was given UINT64_MAX for an unsignalled fence (Anvil code -20005, unlimited host wait not implemented); use a finite timeout and wait again, because the current object engine has no reentrant host thread that can safely satisfy an infinite wait.")
    EndIf
    polls = polls + 1
    If avkBackendTimedWaits=0 And polls >= #ANVIL_VK_WAIT_MAX_POLLS
      ProcedureReturn avkFault(#VK_TIMEOUT, "vkWaitForFences gave up after its bounded poll count without the fence being signalled (VkResult 2, VK_TIMEOUT); the wait is bounded twice so a backend whose clock never advances cannot hang the caller. Check that the device is still answering before waiting again.")
    EndIf
    If progressAddress <> 0
      completed = PeekI(progressAddress)
      If completed > progress
        progress = completed
        t0 = avkBackendTicksUs()
      EndIf
    EndIf
    If timeoutNs<>-1 And (avkBackendTicksUs()-t0)>=timeoutUs : ProcedureReturn #VK_TIMEOUT : EndIf
  Wend
EndProcedure

Procedure.i AnvilVkWaitForFences(device.i, count.i, *handles, waitAll.i, timeoutNs.i)
  ProcedureReturn avkWaitForFences(device, count, *handles, waitAll, timeoutNs, 0)
EndProcedure

Procedure.i AnvilVkDeviceWaitIdle(device.i)
  Define d.i
  Define polls.i
  Define pollResult.i
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If device=avkBatchLostDevice[d] : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If avkFlightActive = 0 And avkFlightPoll() < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  polls = 0
  While avkFlightActive Or avkBatchCount Or avkQueuedCount
    pollResult = avkFlightPoll()
    If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
    polls = polls + 1
    If avkBackendTimedWaits = 0 And polls >= #ANVIL_VK_WAIT_MAX_POLLS
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "vkDeviceWaitIdle gave up after its bounded poll count with a submission still outstanding (VkResult -4, VK_ERROR_DEVICE_LOST); the device is not reporting completion. Check the backend's fault state before using the device again.")
    EndIf
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkDeviceDestroy(device.i)
  Define d.i
  Define p.i
  Define q.i
  Define i.i
  Define rc.i
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyDevice requires a live device; no child or parent was changed.") : EndIf
  If avkFlightActive Or avkBatchCount Or avkQueuedCount
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyDevice was called with a submission still outstanding (Anvil code -20004, device busy); nothing was destroyed. Call vkDeviceWaitIdle before destroying a device.")
  EndIf
  If avkBackendGpuLeaseRequired() <> 0 And avkBackendGpuLeaseState() < 0
    ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "vkDestroyDevice found an external GPU lease quarantined after uncertain completion (VkResult -4, VK_ERROR_DEVICE_LOST). Check the external producer; device memory remains owned and was not torn down.")
  EndIf
  If avkDeviceHasQueryPools(d) : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"Destroy the device's live query pools first.") : EndIf
  If avkDevSamplerCount[d] <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyDevice still owns live samplers. Destroy them before destroying the device.")
  EndIf
  For i = 1 To #ANVIL_VK_MAX_BUFFER_VIEWS
    If avkBufferViews[i]\device = device
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyDevice still owns a live buffer view.")
    EndIf
  Next
  If *avkDeviceChildGuard <> 0
    rc = avkDeviceChildGuard(device)
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  EndIf
  ; Retire every generation-matched semaphore while the VkDevice handle is
  ; still live. A pending/reserved transaction aborts teardown atomically.
  rc = avkSemaphoreResetDevice(device)
  If rc <> #VK_SUCCESS
    ProcedureReturn avkFault(rc, "vkDestroyDevice found a binary semaphore reservation or submitted operation that is not quiescent (Anvil code -20004, semaphore in use); the device and all of its children were left alive. Wait for the queue to become idle before destroying the device.")
  EndIf
  p = 1
  While p <= #ANVIL_VK_MAX_COMMAND_POOLS
    If avkPoolLive[p] <> 0 And avkPoolDev[p] = d
      AnvilVkCommandPoolDestroy(device, avkToken(#ANVIL_VK_TYPE_COMMAND_POOL, p, avkPoolGen[p]))
    EndIf
    p = p + 1
  Wend
  i = 1
  While i <= #ANVIL_VK_MAX_IMAGES
    If avkImgLive[i] <> 0 And avkImgDev[i] = d : avkImgLive[i] = 0 : avkImgBound[i] = 0 : EndIf
    i = i + 1
  Wend
  i = 1
  While i <= #ANVIL_VK_MAX_MEMORY
    If avkMemLive[i] <> 0 And avkMemDev[i] = d : avkHeapRelease(i) : EndIf
    i = i + 1
  Wend
  i = 1
  While i <= #ANVIL_VK_MAX_FENCES
    If avkFenceLive[i] <> 0 And avkFenceDev[i] = d : avkFenceLive[i] = 0 : EndIf
    i = i + 1
  Wend
  i = 1
  While i <= #ANVIL_VK_MAX_EVENTS
    If avkEventLive[i] <> 0 And avkEventDev[i] = d : avkEventLive[i] = 0 : avkEventSet[i] = 0 : EndIf
    i = i + 1
  Wend
  i = 1
  While i <= #ANVIL_VK_MAX_PIPELINE_CACHES
    If avkCacheLive[i] <> 0 And avkCacheDev[i] = d : avkCacheLive[i] = 0 : EndIf
    i = i + 1
  Wend
  q = 1
  While q <= #ANVIL_VK_MAX_QUEUES
    If avkQueueLive[q] <> 0 And avkQueueDev[q] = d : avkQueueLive[q] = 0 : EndIf
    q = q + 1
  Wend
  avkDevLive[d] = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkInstanceDestroy(instance.i)
  Define s.i
  Define p.i
  Define d.i, rc.i
  s = avkInstSlot(instance)
  If s = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyInstance requires a live instance; no child or parent was changed.") : EndIf
  ; Vulkan requires explicit child-before-parent destruction. Preflight the
  ; entire family before mutating anything, rather than cascading past refusal.
  If *avkInstanceChildGuard <> 0
    rc = avkInstanceChildGuard(instance)
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  EndIf
  d = 1
  While d <= #ANVIL_VK_MAX_DEVICES
    If avkDevLive[d] <> 0
      p = avkDevPhys[d]
      If avkPhysLive[p] <> 0 And avkPhysInst[p] = s
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyInstance still owns a live device; destroy all devices before the instance. No child or parent was changed.")
      EndIf
    EndIf
    d = d + 1
  Wend
  p = 1
  While p <= #ANVIL_VK_MAX_PHYSICAL_DEVICES
    If avkPhysLive[p] <> 0 And avkPhysInst[p] = s : avkPhysLive[p] = 0 : EndIf
    p = p + 1
  Wend
  avkInstSurfaceEnabled[s] = 0
  avkInstLive[s] = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure
