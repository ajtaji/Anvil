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
XIncludeFile "Anvil/Graphics/Vulkan/vk_host.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_sync.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_semaphore.pbi"

; Ops are drawn from ONE pool rather than reserved per command buffer, so
; running out of them is a real VK_ERROR_OUT_OF_HOST_MEMORY that a test
; can provoke, and so a hundred idle command buffers cost nothing.
#ANVIL_VK_MAX_UPDATE_BYTES = 65536
CompilerIf #ANVIL_VK_GENERAL = 0
  #ANVIL_VK_MAX_CB_REFS = #ANVIL_VK_MAX_COLOR_LAYERS + #ANVIL_VK_MAX_IMAGES
CompilerEndIf

; One shared pool holds every non-empty vkCmdDraw snapshot recorded by every
; command buffer. Native Neon has 4096 flat plus 2048 textured draw records.
; An immutable indexed outline uses two physical draws for one native draw.
; Thus 2 * 4096 flat + 2048 textured = 10240 bounded snapshots support the
; full combined native quota without per-command-buffer reservations.
XIncludeFile "Anvil/Graphics/Vulkan/vk_draw_limits.pbi"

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

#ANVIL_VK_OP_NONE = 0
#ANVIL_VK_OP_BARRIER = 1
CompilerIf #ANVIL_VK_GENERAL = 0
  #ANVIL_VK_OP_CLEAR_COLOR = 2
CompilerEndIf
#ANVIL_VK_OP_COPY_BUFFER_IMAGE = 3
#ANVIL_VK_OP_COPY_BUFFER = 4
#ANVIL_VK_OP_FILL_BUFFER = 5
#ANVIL_VK_OP_UPDATE_BUFFER = 6
#ANVIL_VK_OP_BUFFER_BARRIER = 7
#ANVIL_VK_OP_MEMORY_BARRIER = 8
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
#ANVIL_VK_OP_IMAGE_WORK = 27
; Of a general render pass (vk_graphics.pbi), one after the other in the stream.
#ANVIL_VK_OP_PASS = 28 : #ANVIL_VK_OP_NEXT = 29 : #ANVIL_VK_OP_DRAW = 30 : #ANVIL_VK_OP_CLEAR_RECT = 31 : #ANVIL_VK_OP_PASS_END = 32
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
Global Dim avkQueryOp.AnvilVkQueryCommand[#ANVIL_VK_RECORD_OPS+1]
; A sequence of adjacent event writes at one stage shares its handle table.
; The byte stream retains the order and value of every write.
#ANVIL_VK_EVENT_WRITES_PER_OP = 1024
Global Dim avkOpEventWrites.i[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpEventStage.l[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpEventAction.a[(#ANVIL_VK_HEAVY_OPS+1)*#ANVIL_VK_EVENT_WRITES_PER_OP]
Global Dim avkOpEventCount.a[#ANVIL_VK_MAX_OPS+1]
Global Dim avkOpEvent.i[(#ANVIL_VK_HEAVY_OPS+1)*#ANVIL_VK_EVENTS_PER_OP]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkOpPacked.AnvilVkBackendPackedCopy[#ANVIL_VK_HEAVY_OPS+1]
  Global Dim avkOpMipTransfer.AnvilVkBackendColorCopy[#ANVIL_VK_HEAVY_OPS+1]
  Global Dim avkOpBlit.AnvilVkBackendBlit[#ANVIL_VK_HEAVY_OPS+1]
  Global Dim avkOpResolveView.i[#ANVIL_VK_HEAVY_OPS+1]
CompilerEndIf

; "the tracker does not know yet" for a layout inside a recording.
#ANVIL_VK_LAYOUT_UNKNOWN = -2
; "this command buffer imposes no entry layout on that image".
#ANVIL_VK_LAYOUT_ANY = -1

Global Dim avkOpLive.a[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpNext.i[#ANVIL_VK_MAX_OPS + 1]
; The free ones, by the records they have: 2 all, 1 the middle ones, 0 none. Those
; given back are a list through avkOpNext; the rest were never used.
Global Dim avkOpFree.i[3]
Global Dim avkOpFresh.i[3]
Global Dim avkOpUsed.i[3]
Global Dim avkOpKind.i[#ANVIL_VK_MAX_OPS + 1]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkOpRef.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpDstRef.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpOldLayout.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpNewLayout.i[#ANVIL_VK_MAX_OPS + 1]
CompilerEndIf
Global Dim avkOpColor.i[#ANVIL_VK_MAX_OPS + 1]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkOpClearLayerCount.i[#ANVIL_VK_MAX_OPS + 1]
CompilerEndIf
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkOpImageX.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpImageY.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpSourcePitch.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpBufferPitch.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpRows.i[#ANVIL_VK_MAX_OPS + 1]
  Global Dim avkOpCopyGroup.i[#ANVIL_VK_MAX_OPS + 1]
CompilerEndIf
Global Dim avkOpBuffer.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpBufferOffset.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpDstBuffer.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpDstOffset.i[#ANVIL_VK_MAX_OPS + 1]
Global Dim avkOpSourceBytes.i[#ANVIL_VK_MAX_OPS + 1]
; The host block with an update's bytes, which the application may change at once.
Global Dim avkOpUpdate.i[#ANVIL_VK_MAX_OPS + 1]
; A copy or fill by the driver's own compute shader, in blocks of 1 << shift bytes.
Structure AnvilVkImageWork Align #PB_Structure_AlignC
  mode.i : shift.i : aspect.i                                        ; aspect: 1 the depth, 2 the stencil of a D24S8 texel
  source.i : target.i : buffer.i
  sourceLevel.i : targetLevel.i
  to.i[3] : from.i[3] : size.i[3]                                    ; column, row, layer or slice
  line.i[3]                                                          ; first byte in the buffer, blocks in a row, rows in a layer
  value.l[4]
EndStructure
Global Dim avkWork.AnvilVkImageWork[#ANVIL_VK_RECORD_OPS + 1]

Global Dim avkCbOpHead.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbOpTail.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbRefCount.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbFailCode.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbFailText.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Flattened [command buffer][reference] tables.
  Global Dim avkRefImage.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
  Global Dim avkRefLayer.w[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
  Global Dim avkRefMip.a[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
  Global Dim avkRefSlot.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
  Global Dim avkRefEntry.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
  Global Dim avkRefCur.i[#ANVIL_VK_MAX_COMMAND_BUFFERS * #ANVIL_VK_MAX_CB_REFS]
  Global Dim avkCbRenderRefCount.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  Global Dim avkCbPassDrawStart.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  Global Dim avkCbPassPreviousDraw.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
CompilerEndIf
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
#ANVIL_VK_MAX_DYNAMIC = 16                    ; dynamic offsets of one set
#ANVIL_VK_PUSH_WORDS = 32                     ; maxPushConstantsSize in words
Global Dim avkDispatch.AnvilVkRecordedCompute[#ANVIL_VK_RECORD_OPS+1]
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
; What is bound, for graphics (point 0) and compute (point 1). A set stays bound
; as long as the layouts used since agree on it and on every set before it, so it
; carries the schemas and push ranges of the layout it was bound with. The layout
; itself may be gone by then.
#ANVIL_VK_CB_SET_SLOTS = (#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * #ANVIL_VK_MAX_BOUND_SETS * 2
Global Dim avkCbDescSet.i[#ANVIL_VK_CB_SET_SLOTS]
Global Dim avkCbDescPushKey.i[#ANVIL_VK_CB_SET_SLOTS * 2]
Global Dim avkCbDescPrefix.i[#ANVIL_VK_CB_SET_SLOTS * #ANVIL_VK_MAX_BOUND_SETS]
Global Dim avkCbDescDynamic.l[#ANVIL_VK_CB_SET_SLOTS * #ANVIL_VK_MAX_DYNAMIC]

Procedure.i avkBoundSetSlot(c.i,point.i,setNumber.i)
  ProcedureReturn c + (setNumber + point * #ANVIL_VK_MAX_BOUND_SETS) * (#ANVIL_VK_MAX_COMMAND_BUFFERS + 1)
EndProcedure

; Push constants, 128 bytes for all stages together. Every word remembers the
; push ranges of the layout it was given with. The graphics path hands the first
; sixteen bytes to its fragment shaders.
#ANVIL_VK_PUSH_BYTES = 16
Global Dim avkCbPushMask.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbPushWord.i[(#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * #ANVIL_VK_PUSH_WORDS]
Global Dim avkCbPushKey.i[(#ANVIL_VK_MAX_COMMAND_BUFFERS + 1) * #ANVIL_VK_PUSH_WORDS * 2]
; Dynamic viewport geometry and depth are snapshotted together per draw.
Global Dim avkCbStencil.AnvilVkDynamicStencil[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbDepthBoundsMin.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkCbDepthBoundsMax.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkCbBiasSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  Global Dim avkCbBiasConstant.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  Global Dim avkCbBiasSlope.l[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
CompilerEndIf
Global Dim avkCbBlendSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkCbBlendConstants01.q[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  Global Dim avkCbBlendConstants23.q[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
CompilerEndIf
Global Dim avkCbLineWidthSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbViewportSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
; Dynamic scissor is command-buffer state, independent of the pipeline bind.
; A reset clears the supplied bit; each non-empty dynamic-scissor draw copies
; these four values into its immutable recorded-draw slot.
Global Dim avkCbScissorSet.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorX.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorY.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorW.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCbScissorH.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]

Declare.i avkPipeSlot(h.i)
CompilerIf #ANVIL_VK_GENERAL = 0
  Global avkRecordedDrawFreeCount.i = 0
  Declare.i AnvilVkPipelineBindingCount(pipe.i)
  Declare.i avkPipePublicBinding(pipe.i,binding.i)
  Declare.i avkRenderOpsPreflight(c.i,validateDraws.i)
  Declare.i avkResolveViewRef(view.i,deviceSlot.i,delta.i)
  Declare avkDrawListRetain(c.i)
  Declare avkDrawListRelease(c.i)
  Declare avkDrawListDiscard()
  Declare.i avkSubmitRenderSlice(op.i,*more)
  Declare.i avkCloseLatePass(c.i,op.i)
  Declare avkRenderPassRefs(c.i,delta.i)
  Declare.i avkCopyBufferResolve(buffer.i, deviceSlot.i, offset.i, bytes.i, *baseOut)
CompilerEndIf
Declare.i AnvilVkBufferSize(buffer.i)
Declare.i avkTransferBufferResolve(buffer.i, deviceSlot.i, usage.i, offset.i, bytes.i, *baseOut)
CompilerIf #ANVIL_VK_GENERAL = 0
  Declare.i avkBufferBarrierResolve(buffer.i, deviceSlot.i, offset.i, bytes.i, *actualBytes)
CompilerEndIf
Declare avkCopyBufferRetain(c.i)
Declare avkCopyBufferRelease(c.i)
Declare avkCbFail(c.i, code.i, text.i)
CompilerIf #ANVIL_VK_GENERAL = 0
  Declare.i avkCbRef(c.i,image.i,s.i)
  Declare.i avkCbLayerRef(c.i,image.i,s.i,layer.i)
  Declare.i avkCbMipRef(c.i,image.i,s.i,layer.i,level.i)
  Declare.i avkRefClaim(c.i, k.i, claim.i)
CompilerEndIf
Declare.i avkOpAppend(c.i, kind.i)
CompilerIf #ANVIL_VK_GENERAL = 0
  Declare.i avkImageRowsOverlap(a.i, aPitch.i, aBytes.i, aRows.i, b.i, bPitch.i, bBytes.i, bRows.i)
CompilerEndIf
; The single outstanding submission.
Global avkFlightActive.i = 0
Global avkFlightWaitingForEvents.i
CompilerIf #ANVIL_VK_GENERAL = 0
  Global avkFlightClearLayerOffset.i
  Global avkFlightRenderOp.i, avkFlightLayer.i, avkFlightLayerDrawIndex.i, avkFlightLayerStarted.i
CompilerEndIf
Global avkFlightNextOp.i
Global avkFlightCb.i = 0
Global avkFlightFence.i = 0
Global avkFlightSemaphoreReservation.i = 0
Global avkFlightGpuLeaseHeld.i = 0
Global avkFlightBackendAttempted.i = 0
Global avkFlightQuarantined.i = 0
Global avkDeviceStopped.i = 0          ; a lost device whose graphics unit has been stopped for good (AnvilVkDeviceAbandon)
Global avkBatchCount.i, avkBatchNext.i, avkBatchCurrent.i, avkBatchQueue.i
Global avkBatchFence.i, avkBatchSemaphores.i, avkBatchChecking.i, avkBatchCheckIndex.i
Global avkBatchScratchBytes.i, avkBatchScratch.i
Global Dim avkBatchLostDevice.i[#ANVIL_VK_MAX_DEVICES+1]
Global Dim avkBatchCommands.i[#ANVIL_VK_MAX_COMMAND_BUFFERS]
Global Dim avkBatchRemaining.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global avkQueuedCount.i
Declare.i avkQueueAdvance()
Declare avkQueueDiscard()
Declare.i avkBatchAdvance()
Declare.i avkBatchAbort(rc.i)

Procedure avkFreeSubmitScratch(s.i)
  If s And s<>avkBatchScratch : avkInternalFree(s) : EndIf
EndProcedure

Global avkFlightComputeScratch.i = 0
Global avkSubmitCount.i = 0
Global avkCompleteCount.i = 0

Declare avkComputeFlightRefs(c.i, delta.i)
Declare.i avkFlightDispatch(d.i, op.i)
Declare.i avkDispatchCheck(d.i, op.i, *bytes)
Declare.i avkFlightImageWork(d.i, op.i)
Declare.i avkWorkCheck(d.i, op.i, *bytes)
Declare avkWorkRefs(op.i, delta.i)
Declare.i avkFlightPass(d.i, op.i, *more)
Declare.i avkPassCheck(d.i, op.i, *bytes)
Declare avkGraphicsRefs(op.i, delta.i)
Declare.i avkFlightPicture(d.i, op.i)
Declare.i avkPictureCheck(d.i, op.i, *bytes)
Declare avkGraphicsOpFree(op.i)
Declare avkGraphicsOpCopy(into.i, from.i)
Declare avkGraphicsReset(c.i)
Declare avkCopyRecordedData(*dst,*src,bytes.i)

; Which records a kind of operation needs.
Procedure.i avkOpClass(kind.i)
  Select kind
    Case #ANVIL_VK_OP_EVENT_SET, #ANVIL_VK_OP_EVENT_RESET, #ANVIL_VK_OP_EVENT_WAIT, #ANVIL_VK_OP_PACKED_COPY, #ANVIL_VK_OP_CLEAR_DEPTH : ProcedureReturn 2
    Case #ANVIL_VK_OP_MIP_TRANSFER, #ANVIL_VK_OP_BLIT_IMAGE, #ANVIL_VK_OP_RESOLVE_ATTACHMENT, #ANVIL_VK_OP_RENDER_CLEAR, #ANVIL_VK_OP_DRAW_PASS : ProcedureReturn 2
    Case #ANVIL_VK_OP_DISPATCH, #ANVIL_VK_OP_IMAGE_WORK : ProcedureReturn 1
    Case #ANVIL_VK_OP_RESET_QUERIES, #ANVIL_VK_OP_TIMESTAMP, #ANVIL_VK_OP_COPY_QUERIES, #ANVIL_VK_OP_BEGIN_QUERY, #ANVIL_VK_OP_END_QUERY : ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure
Procedure.i avkOpCount(class.i)
  If class = 2 : ProcedureReturn #ANVIL_VK_HEAVY_OPS : EndIf
  If class : ProcedureReturn #ANVIL_VK_RECORD_OPS - #ANVIL_VK_HEAVY_OPS : EndIf
  ProcedureReturn #ANVIL_VK_MAX_OPS - #ANVIL_VK_RECORD_OPS
EndProcedure
; How many operations of a kind can still be recorded.
Procedure.i avkOpRoom(kind.i)
  Define k.i, n.i
  For k = avkOpClass(kind) To 2 : n = n + avkOpCount(k) - avkOpUsed[k] : Next
  ProcedureReturn n
EndProcedure
; How many more draws all command buffers together can hold.
Procedure.i AnvilVkDrawRoom()
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkOpRoom(#ANVIL_VK_OP_DRAW)
  CompilerElse
    ProcedureReturn avkRecordedDrawFreeCount
  CompilerEndIf
EndProcedure
; One with the records it needs, or more of them when those are used up.
Procedure.i avkOpTake(kind.i)
  Define first.i = avkOpClass(kind), o.i, k.i
  For k = first To 2
    o = avkOpFree[k]
    If o : avkOpFree[k] = avkOpNext[o]
    ElseIf avkOpFresh[k] < avkOpCount(k)
      avkOpFresh[k] = avkOpFresh[k] + 1 : o = avkOpFresh[k]
      If k = 1 : o = o + #ANVIL_VK_HEAVY_OPS : ElseIf k = 0 : o = o + #ANVIL_VK_RECORD_OPS : EndIf
    EndIf
    If o : avkOpUsed[k] = avkOpUsed[k] + 1 : ProcedureReturn o : EndIf
  Next
  ProcedureReturn 0
EndProcedure
Procedure avkOpsRelease(c.i)
  Define o.i
  Define n.i
  Define class.i
  o = avkCbOpHead[c]
  While o <> 0
    n = avkOpNext[o]
    avkOpLive[o] = 0
    If avkOpKind[o] = #ANVIL_VK_OP_PASS Or avkOpKind[o] = #ANVIL_VK_OP_DRAW : avkGraphicsOpFree(o) : EndIf
    If avkOpUpdate[o] : avkHostFree(avkOpUpdate[o]) : avkOpUpdate[o] = 0 : EndIf
    class = Bool(o <= #ANVIL_VK_HEAVY_OPS) + Bool(o <= #ANVIL_VK_RECORD_OPS)
    avkOpNext[o] = avkOpFree[class] : avkOpFree[class] = o : avkOpUsed[class] = avkOpUsed[class] - 1
    avkOpKind[o] = #ANVIL_VK_OP_NONE
    avkOpBuffer[o] = 0
    avkOpBufferOffset[o] = 0
    avkOpDstBuffer[o] = 0
    avkOpDstOffset[o] = 0
    avkOpSourceBytes[o] = 0
    CompilerIf #ANVIL_VK_GENERAL = 0
      avkOpImageX[o] = 0
      avkOpImageY[o] = 0
      avkOpSourcePitch[o] = 0
      avkOpBufferPitch[o] = 0
      avkOpRows[o] = 0
      avkOpCopyGroup[o] = 0
    CompilerEndIf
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
  freeOps = avkOpRoom(#ANVIL_VK_OP_COPY_BUFFER)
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
  i = avkHostAlloc(dataSize) : o = 0
  If i : o = avkOpAppend(c, #ANVIL_VK_OP_UPDATE_BUFFER) : EndIf
  If o = 0
    If i : avkHostFree(i) : EndIf
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool ran out of storage for vkCmdUpdateBuffer (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); reset command buffers that are no longer needed.")
    ProcedureReturn
  EndIf
  avkOpUpdate[o] = i
  avkCopyRecordedData(avkHostAddress(i), *pData, dataSize)
  avkOpBuffer[o] = dstBuffer
  avkOpBufferOffset[o] = dstOffset
  avkOpSourceBytes[o] = dataSize
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; One complete BGRA8 region uses TFU for an optimal destination. A bounded
  ; array of linear regions uses guarded DMA rows. The command captures handles
  ; and immutable region values here;
  ; the queue resolves and validates the live resources again before retaining
  ; them, as Vulkan lifetime belongs to submission rather than recording.
  Declare.i avkRefAddress(index.i)
CompilerEndIf

; Return a command buffer to the initial state: no ops, no references, no
; recorded failure. Every reset path goes through this one procedure, so
; a new piece of per-buffer state cannot be forgotten by one of them.
Procedure avkResetRecordingBindings(c.i)
  Define k.i
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGraphicsReset(c)
  CompilerEndIf
  avkCbPipe[c] = 0
  avkCbComputePipe[c] = 0
  k = 0
  While k < #ANVIL_VK_VERTEX_BINDING_SLOTS
    avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + k] = 0
    avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + k] = 0
    k = k + 1
  Wend
  avkCbIndexBuf[c] = 0
  avkCbIndexOffset[c] = 0
  avkCbIndexType[c] = 0
  For k=0 To #ANVIL_VK_MAX_BOUND_SETS*2-1
    avkCbDescSet[avkBoundSetSlot(c,0,k)]=0
  Next
  avkCbPushMask[c] = 0
  avkCbScissorSet[c] = 0
  avkCbStencil[c]\defined[0]=0 : avkCbStencil[c]\defined[1]=0
  avkCbDepthBoundsMin[c]=0 : avkCbDepthBoundsMax[c]=0
  CompilerIf #ANVIL_VK_GENERAL = 0
    avkCbBiasSet[c] = 0
  CompilerEndIf
  avkCbBlendSet[c] = 0
  avkCbLineWidthSet[c] = 0
  avkCbViewportSet[c] = 0
  avkCbScissorX[c] = 0
  avkCbScissorY[c] = 0
  avkCbScissorW[c] = 0
  avkCbScissorH[c] = 0
  For k=0 To #ANVIL_VK_PUSH_WORDS-1
    avkCbPushWord[c * #ANVIL_VK_PUSH_WORDS + k] = 0
    avkCbPushKey[(c * #ANVIL_VK_PUSH_WORDS + k) * 2] = -1
    avkCbPushKey[(c * #ANVIL_VK_PUSH_WORDS + k) * 2 + 1] = -1
  Next
EndProcedure

Procedure.i avkCbClear(c.i)
  CompilerIf #ANVIL_VK_GENERAL = 0
    If avkRecordedDrawRelease(c) = 0
      avkCmdState[c] = #ANVIL_VK_CB_INVALID
      avkFault(#VK_ERROR_INITIALIZATION_FAILED, "the command buffer's recorded-draw chain is inconsistent (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no draw slot was returned and the command buffer was invalidated. This is an internal ownership fault, not an application recording error.")
      ProcedureReturn 0
    EndIf
  CompilerEndIf
  avkSecondaryClearLinks(c)
  avkOpsRelease(c)
  CompilerIf #ANVIL_VK_GENERAL = 0
    Define k.i
    For k = 0 To #ANVIL_VK_MAX_CB_REFS - 1
      avkRefImage[avkRefIndex(c, k)] = 0
      avkRefSlot[avkRefIndex(c, k)] = 0
      avkRefEntry[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_ANY
      avkRefCur[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_UNKNOWN
    Next
    avkCbRefCount[c] = 0 : avkCbRenderRefCount[c] = 0
    avkCbPassDrawStart[c]=0 : avkCbPassPreviousDraw[c]=0
  CompilerEndIf
  avkCbFailCode[c] = #ANVIL_VK_OK
  avkCbFailText[c] = 0
  avkCmdBeginFlags[c] = 0
  avkCmdOps[c] = 0
  avkCmdState[c] = #ANVIL_VK_CB_INITIAL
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

Procedure.i avkOpAppend(c.i, kind.i)
  Define o.i = avkOpTake(kind)
  If o = 0 : ProcedureReturn 0 : EndIf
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

; ----------------------------------------------------------------------
;  COMMAND BUFFER LIFECYCLE
; ----------------------------------------------------------------------
; When every recording is taken: one that is of no use to anybody any more goes back. A command buffer for one
; submission that has run is not usable before it begins anew, and until then needs no recording. Not one whose
; failure vkEndCommandBuffer still has to report, nor one a submission, a batch or another recording refers to.
Procedure.i avkReclaimRecording()
  Define c.i
  For c=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkCmdLive[c] And avkCmdState[c]=#ANVIL_VK_CB_INVALID And avkCbFailCode[c]=#ANVIL_VK_OK And avkQueuedCommandRefs[c]=0 And avkBatchRemaining[c]=0 And avkSecondaryParents[c]=0 And c<>avkBatchCurrent And c<>avkFlightCb
      If avkCbClear(c) : avkReleaseCommandRecord(c) : ProcedureReturn 1 : EndIf
    EndIf
  Next
  ProcedureReturn 0
EndProcedure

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
  ; It means nothing for a primary command buffer.
  If avkHandleLevel[id] = #VK_COMMAND_BUFFER_LEVEL_PRIMARY : flags = flags & ~#VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT : EndIf
  c=avkAcquireCommandRecord(id)
  If c=0 And avkReclaimRecording() : c=avkAcquireCommandRecord(id) : EndIf
  If c=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  If avkCbClear(c) = 0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
  avkCmdBeginFlags[c] = flags
  avkCmdState[c] = #ANVIL_VK_CB_RECORDING
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkCommandBufferEnd(commandBuffer.i)
  Define c.i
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
  CompilerIf #ANVIL_VK_GENERAL = 0
    ; A reference whose layout was never established inside the recording
    ; leaves the image exactly as it found it.
    Define k.i = 0
    While k < avkCbRefCount[c]
      If avkRefCur[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_UNKNOWN
        avkRefEntry[avkRefIndex(c, k)] = #ANVIL_VK_LAYOUT_ANY
      EndIf
      k = k + 1
    Wend
  CompilerEndIf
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

XIncludeFile "Anvil/Graphics/Vulkan/vk_secondary.pbi"

Procedure.i avkStagesKnown(mask.i)
  If mask = 0 : ProcedureReturn 0 : EndIf
  If (mask & (~(#VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT | #VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT | #VK_PIPELINE_STAGE_TRANSFER_BIT | #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | #VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT | #VK_PIPELINE_STAGE_HOST_BIT | #VK_PIPELINE_STAGE_ALL_GRAPHICS_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT | #VK_PIPELINE_STAGE_VERTEX_INPUT_BIT | #VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | #VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT))) <> 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn 1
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

; ----------------------------------------------------------------------
;  SUBMISSION
; ----------------------------------------------------------------------

XIncludeFile "Anvil/Graphics/Vulkan/vk_query.pbi"

; Resolve full handles before admission and retain synchronization resources through completion.

Procedure.i avkFlightSyncRefs(c.i,d.i,delta.i)
  Define op.i=avkCbOpHead[c], i.i, slot.i
  While op
    CompilerIf #ANVIL_VK_GENERAL = 0
      If avkOpKind[op]=#ANVIL_VK_OP_RESOLVE_ATTACHMENT
        If avkResolveViewRef(avkOpResolveView[op],d,delta)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
      EndIf
    CompilerEndIf
    If avkIsQueryOp(avkOpKind[op])
      If avkQueryRefs(op,d,delta)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    EndIf
    If avkOpKind[op]>=#ANVIL_VK_OP_EVENT_SET And avkOpKind[op]<=#ANVIL_VK_OP_EVENT_WAIT
      For i=0 To avkOpEventCount[op]-1
        slot=avkEventSlot(avkOpEvent[op*#ANVIL_VK_EVENTS_PER_OP+i])
        If slot=0 Or avkEventDev[slot]<>d : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
        avkEventInFlight[slot]=avkEventInFlight[slot]+delta
      Next
    EndIf
    op=avkOpNext[op]
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkFlightRetain(c.i)
  avkFlightSyncRefs(c,avkPoolDev[avkCmdPool[c]],1)
  avkComputeFlightRefs(c, 1)
  CompilerIf #ANVIL_VK_GENERAL = 0
    avkOlderFlightRefs(c, 1)
  CompilerEndIf
EndProcedure

Procedure avkFlightReleaseRefs(c.i)
  avkFlightSyncRefs(c,avkPoolDev[avkCmdPool[c]],-1)
  CompilerIf #ANVIL_VK_GENERAL = 0
    avkDrawListRelease(c)
    avkRenderPassRefs(c,-1)
    avkOlderFlightRefs(c, -1)
  CompilerEndIf
  avkCopyBufferRelease(c)
  avkComputeFlightRefs(c, -1)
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
  CompilerIf #ANVIL_VK_GENERAL = 0
    If ok <> 0 : avkOlderFlightLayouts(c) : EndIf
  CompilerEndIf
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
; Whether a command of this flight other than a barrier has run or started.
; Only a flight that has done nothing can be taken back and offered again.
Global avkFlightRan.i

XIncludeFile "Anvil/Graphics/Vulkan/vk_submit_transfer.pbi"

Procedure.i avkFlightAdvance()
  Define op.i, job.i, slot.i, i.i, more.i
  avkFlightWaitingForEvents=0
  While avkFlightNextOp
    op=avkFlightNextOp : more=0
    Select avkOpKind[op]
      Case #ANVIL_VK_OP_DISPATCH
        job = avkFlightDispatch(avkPoolDev[avkCmdPool[avkFlightCb]], op)
        If job < 0 : ProcedureReturn job : EndIf
      Case #ANVIL_VK_OP_IMAGE_WORK
        job = avkFlightImageWork(avkPoolDev[avkCmdPool[avkFlightCb]], op)
        If job < 0 : ProcedureReturn job : EndIf
      Case #ANVIL_VK_OP_PASS
        job = avkFlightPass(avkPoolDev[avkCmdPool[avkFlightCb]], op, @more)
      Case #ANVIL_VK_OP_NEXT, #ANVIL_VK_OP_DRAW, #ANVIL_VK_OP_CLEAR_RECT, #ANVIL_VK_OP_PASS_END
        job = #ANVIL_VK_JOB_DONE                              ; the pass has done them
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
          slot=avkEventSlot(avkOpEvent[op*#ANVIL_VK_EVENTS_PER_OP+(action & $7F)])
          avkEventSet[slot]=action>>7
        Next
        job=#ANVIL_VK_JOB_DONE
      Case #ANVIL_VK_OP_EVENT_WAIT
        For i=0 To avkOpEventCount[op]-1
          slot=avkEventSlot(avkOpEvent[op*#ANVIL_VK_EVENTS_PER_OP+i])
          If avkEventSet[slot]=0
            avkFlightWaitingForEvents=1
            ProcedureReturn #VK_SUCCESS
          EndIf
        Next
        job=#ANVIL_VK_JOB_DONE
      Default
        CompilerIf #ANVIL_VK_GENERAL = 0
          If avkOpKind[op]=#ANVIL_VK_OP_CLEAR_DEPTH Or avkOpKind[op]=#ANVIL_VK_OP_CLEAR_COLOR Or avkOpKind[op]=#ANVIL_VK_OP_RENDER_CLEAR Or avkOpKind[op]=#ANVIL_VK_OP_DRAW_PASS
            slot=0 : job=avkOlderAdvance(op,@more,@slot) : If slot : ProcedureReturn job : EndIf
          Else
            job=avkFlightTransfer(avkFlightCb,avkPoolDev[avkCmdPool[avkFlightCb]],op) : If job<0 : ProcedureReturn job : EndIf
          EndIf
        CompilerElse
          job=avkFlightTransfer(avkFlightCb,avkPoolDev[avkCmdPool[avkFlightCb]],op) : If job<0 : ProcedureReturn job : EndIf
        CompilerEndIf
    EndSelect
    If more=0 : avkFlightNextOp=avkOpNext[op] : EndIf
    If avkOpKind[op]<>#ANVIL_VK_OP_BARRIER And avkOpKind[op]<>#ANVIL_VK_OP_BUFFER_BARRIER And avkOpKind[op]<>#ANVIL_VK_OP_MEMORY_BARRIER : avkFlightRan=1 : EndIf
    If job=#ANVIL_VK_JOB_PENDING : ProcedureReturn #VK_SUCCESS : EndIf
    If job<>#ANVIL_VK_JOB_DONE
      avkFlightBackendAttempted=1 : slot=Bool(avkFaultCode=#VK_ERROR_DEVICE_LOST) : avkFlightComplete(0)
      If slot : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf              ; the reason is told already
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

; Do the buffers of a recorded copy, fill or update still stand, and are they apart?
Procedure.i avkBufferWorkCheck(d.i, o.i)
  Define sourceBase.i, destinationBase.i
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
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Submit one primary command buffer, optionally signalling one fence and
; carrying one already-reserved binary-semaphore transaction. The reservation
; is committed only after all resource/fence preflight succeeds, and is owned
; by the flight until immediate or polled completion.
Procedure.i AnvilVkQueueSubmitOne(queue.i, commandBuffer.i, fence.i, semaphoreReservation.i)
  Define q.i
  Define c.i
  Define d.i
  Define f.i
  Define o.i
  Define job.i
  Define blitScratch.i, blitBytes.i, need.i, leaseRequired.i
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
  CompilerIf #ANVIL_VK_GENERAL = 0
    ; A previous draw submission may have closed its private list and then
    ; refused a signalled fence or semaphore transaction before a flight owned
    ; that closure. Never let a later transfer/barrier submission inherit it.
    avkDrawListDiscard()
  CompilerEndIf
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
  CompilerIf #ANVIL_VK_GENERAL = 1
    o = avkCbOpHead[c]
    While o
      job = #VK_SUCCESS : need = 0
      Select avkOpKind[o]
        Case #ANVIL_VK_OP_PASS : job = avkPassCheck(d, o, @need)
        Case #ANVIL_VK_OP_DISPATCH : job = avkDispatchCheck(d, o, @need)
        Case #ANVIL_VK_OP_IMAGE_WORK : job = avkWorkCheck(d, o, @need)
        Case #ANVIL_VK_OP_COPY_BUFFER, #ANVIL_VK_OP_FILL_BUFFER, #ANVIL_VK_OP_UPDATE_BUFFER : job = avkBufferWorkCheck(d, o)
      EndSelect
      If job <> #VK_SUCCESS : ProcedureReturn job : EndIf
      If blitBytes < need : blitBytes = need : EndIf
      o = avkOpNext[o]
    Wend
  CompilerElse
    job = avkOlderSubmitCheck(c, d, @blitBytes)
    If job <> #VK_SUCCESS : ProcedureReturn job : EndIf
  CompilerEndIf
  If avkBatchChecking
    If avkBatchScratchBytes<blitBytes : avkBatchScratchBytes=blitBytes : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  leaseRequired = avkBackendGpuLeaseRequired()
  If leaseRequired <> 0
    If avkBackendGpuLeaseAcquire(#ANVIL_VK_GPU_LEASE_QUEUE) = 0
      CompilerIf #ANVIL_VK_GENERAL = 0
        avkDrawListDiscard()
      CompilerEndIf
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "another GPU owner holds the shared lease; queue work was not submitted.")
    EndIf
  EndIf
  If blitBytes>0
    blitScratch=avkBatchScratch
    If blitScratch=0 : blitScratch=avkInternalAlloc(blitBytes) : EndIf
    If blitScratch=0
      If leaseRequired : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY,"The submission could not reserve memory for its blits or dispatches.")
    EndIf
  EndIf
  f = 0
  If fence <> #VK_NULL_HANDLE
    f = avkFenceAcquire(d, fence)
    If f <= 0
      If blitScratch : avkFreeSubmitScratch(blitScratch) : EndIf
      If leaseRequired <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      CompilerIf #ANVIL_VK_GENERAL = 0
        avkDrawListDiscard()
      CompilerEndIf
      ProcedureReturn f
    EndIf
  EndIf
  If semaphoreReservation <> #VK_NULL_HANDLE
    job = avkSemaphoreCommit(semaphoreReservation)
    If job <> #VK_SUCCESS
      If blitScratch : avkFreeSubmitScratch(blitScratch) : EndIf
      If leaseRequired <> 0 : avkBackendGpuLeaseRelease(#ANVIL_VK_GPU_LEASE_QUEUE) : EndIf
      If f > 0 : avkFenceRelease(f) : EndIf
      CompilerIf #ANVIL_VK_GENERAL = 0
        avkDrawListDiscard()
      CompilerEndIf
      ProcedureReturn job
    EndIf
  EndIf
  avkFlightComputeScratch = blitScratch
  avkFlightActive = 1
  avkFlightCb = c
  CompilerIf #ANVIL_VK_GENERAL = 0
    avkFlightClearLayerOffset=0
    avkFlightRenderOp=0 : avkFlightLayer=0 : avkFlightLayerDrawIndex=0 : avkFlightLayerStarted=0
  CompilerEndIf
  avkFlightFence = f
  avkFlightSemaphoreReservation = semaphoreReservation
  avkFlightGpuLeaseHeld = leaseRequired : avkFlightBackendAttempted = 0 : avkFlightQuarantined = 0 : avkFlightRan = 0
  avkCmdState[c] = #ANVIL_VK_CB_PENDING
  avkFlightRetain(c)
  CompilerIf #ANVIL_VK_GENERAL = 0
    avkDrawListRetain(c)
    avkRenderPassRefs(c,1)
  CompilerEndIf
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

; THE GRAPHICS UNIT HAS BEEN STOPPED UNDER THIS DEVICE, and nothing it was given goes on: the caller has seen to that, by a reset
; that cuts it off from the memory. What was on its way is over, not done: its command buffers are invalid and its fences signalled,
; and nothing holds on to the resources any more. The device stays lost, takes no more work, and can be taken down like one that is idle.
Procedure.i AnvilVkDeviceAbandon(device.i)
  Define d.i = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  avkFlightQuarantined = 0 : avkFlightBackendAttempted = 0
  avkFlightNextOp = 0
  avkFlightComplete(0)
  If avkFlightActive <> 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If avkBatchCount : avkBatchAbort(#VK_ERROR_DEVICE_LOST) : EndIf
  avkQueueDiscard()
  avkBatchLostDevice[d] = device : avkDeviceStopped = device
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkDeviceWaitIdle(device.i)
  Define d.i
  Define polls.i
  Define pollResult.i
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If device = avkDeviceStopped : ProcedureReturn #VK_SUCCESS : EndIf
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

XIncludeFile "Anvil/Graphics/Vulkan/vk_older_commands.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_packed_depth_transfer.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_mip_transfer.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_older_flight.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_older_submit.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_older_transfer.pbi"
