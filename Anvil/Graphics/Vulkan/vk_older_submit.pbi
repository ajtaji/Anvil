; Submission of the older path (vk_sizes.pbi): what is checked before a command
; buffer runs, with its images, copies and render passes.
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

; Can everything a command buffer of the older path has recorded still run? The images
; are looked at again, with their layouts, and the backend is asked about every copy.
; *bytes gets the memory its blits and dispatches need.
Procedure.i avkOlderSubmitCheck(c.i, d.i, *bytes)
  Define k.i, s.i, o.i, job.i
  Define clears.i, depthClears.i
  Define orderedTransferCap.i = avkBackendCaps() & #ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS
  Define mipWrites.i, packedReadbacks.i
  Define copies.i
  Define copyOp.i
  Define copyGroup.i
  Define copyGroups.i
  Define imageCopies.i
  Define imageCopyOp.i
  Define imageCopyGroup.i
  Define imageCopyGroups.i
  Define srcRef.i, dstRef.i, blits.i, blitBytes.i, blitCopy.AnvilVkBackendImageCopy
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
  Define target.i, dispatchBytes.i
  Define sourceBase.i
  Define destinationBase.i
  Define copyAlign.i
  Define copy.AnvilVkBackendImageCopy
  Define tiledCopy.AnvilVkBackendTiledImageCopy
  Define tiledRect.AnvilVkBackendTiledRectCopy
  Define linearTiledRect.AnvilVkBackendLinearTiledRectCopy
  Define tiledRead.AnvilVkBackendTiledReadback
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
  target = 0
  o = avkCbOpHead[c]
  While o <> 0
    If avkOpKind[o] = #ANVIL_VK_OP_CLEAR_DEPTH
      clears = clears + 1
      depthClears = depthClears + 1
      target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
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
      If avkOpBlit[o]\rawCopy : avkOpBlit[o]\destination\format=avkOpBlit[o]\source\format : EndIf
      blitCopy\blit=@avkOpBlit[o]
      If avkBackendImageCopyValidate(@blitCopy)<>0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The backend refused the blit image spans before submission.") : EndIf
      If blitBytes<avkOpBlit[o]\scratchBytes : blitBytes=avkOpBlit[o]\scratchBytes : EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE
      imageCopies = imageCopies + 1
      target = avkRefSlot[avkRefIndex(c, avkOpDstRef[o])]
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
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER
      readbacks = readbacks + 1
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
      ElseIf avkOpMipTransfer[o]\kind=#ANVIL_VK_MIP_UPLOAD Or avkOpMipTransfer[o]\kind=#ANVIL_VK_MIP_CLEAR
        mipWrites=mipWrites+1
      EndIf
    ElseIf avkOpKind[o]=#ANVIL_VK_OP_PACKED_COPY
      If avkPackedResolve(c,o)<>#VK_SUCCESS : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"Packed transfer resources or ranges are unavailable.") : EndIf
      bufferCopies=bufferCopies+1
      If avkOpPacked[o]\kind=#ANVIL_VK_PACKED_READBACK
        packedReadbacks=packedReadbacks+1
      EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_BUFFER_BARRIER
      If avkBufferBarrierResolve(avkOpBuffer[o], d, avkOpBufferOffset[o], avkOpSourceBytes[o], 0) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found that a recorded buffer memory barrier now names a stale, unbound or wrong-device buffer or range (Anvil code -20004, stale barrier resource); no transfer was submitted.")
      EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_FILL_BUFFER Or avkOpKind[o] = #ANVIL_VK_OP_UPDATE_BUFFER
      bufferCopies = bufferCopies + 1
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_DISPATCH
      job = avkDispatchCheck(d, o, @dispatchBytes)
      If job <> #VK_SUCCESS : ProcedureReturn job : EndIf
      If blitBytes < dispatchBytes : blitBytes = dispatchBytes : EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_PASS
      job = avkPassCheck(d, o, @dispatchBytes)
      If job <> #VK_SUCCESS : ProcedureReturn job : EndIf
      If blitBytes < dispatchBytes : blitBytes = dispatchBytes : EndIf
    ElseIf avkOpKind[o] = #ANVIL_VK_OP_IMAGE_WORK
      job = avkWorkCheck(d, o, @dispatchBytes)
      If job <> #VK_SUCCESS : ProcedureReturn job : EndIf
      If blitBytes < dispatchBytes : blitBytes = dispatchBytes : EndIf
    EndIf
    o = avkOpNext[o]
  Wend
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
  If blits And (avkCbDrawCount[c] Or avkCbRpDone[c]) And orderedTransferCap=0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"Mixing image blits and render passes needs a backend with ordered render transfers.")
  EndIf
  If copies + mipWrites > 0 And (clears > 0 Or avkCbRpDone[c] <> 0) And orderedTransferCap=0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "The backend cannot order buffer-to-image uploads with a clear or render pass.")
  EndIf
  ; A backend with ordered render transfers runs each command after the one
  ; before it. Passes whose inputs an earlier command writes are closed late.
  If orderedTransferCap = 0 And imageCopies > 0 And (clears > 0 Or avkCbDrawCount[c] > 0 Or avkCbRpDone[c] <> 0)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires image transfers outside clear and render jobs (VkResult -8); no partial command stream was submitted.")
  EndIf
  If orderedTransferCap = 0 And readbacks + packedReadbacks > 0 And avkCbRpDone[c] <> 0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires a backend with ordered render transfers to mix image readbacks and render passes.")
  EndIf
  If orderedTransferCap = 0 And avkCbDrawCount[c] > 0 And (depthClears > 0 Or bufferCopies > packedReadbacks)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit requires depth-image clears and buffer transfers outside a command buffer with draws.")
  EndIf
  If avkCbDrawCount[c] > 0 And clears > 0 And (avkBackendCaps() & #ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS) = 0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "The backend cannot validate draws before an ordered color clear.")
  EndIf
  If orderedTransferCap = 0 And clears > 0 And bufferCopies > 0 And (bufferCopies > packedReadbacks Or avkCbRpDone[c] = 0)
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot mix a buffer transfer or fill with a clear in one backend job (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); submit these jobs separately.")
  EndIf
  If orderedTransferCap = 0 And avkCbRpDone[c] <> 0 And avkCbDrawCount[c] = 0
    If imageCopies > 0 Or bufferCopies > packedReadbacks
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit cannot mix a render-pass clear with a separate transfer in one backend job (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); submit the jobs in separate command buffers.")
    EndIf
  EndIf
  ; Resolve every generation-tagged draw dependency before the submission
  ; changes command/fence/resource state. A stale object is an application
  ; state error, not a device loss discovered after the flight has begun.
  If avkCbRpDone[c]
    Define validateRender.i=Bool(copies+mipWrites+clears+imageCopies+bufferCopies+readbacks+blits>0 Or (avkCbRpDone[c]>1 And orderedTransferCap))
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
      job = avkBufferWorkCheck(d, o) : If job <> #VK_SUCCESS : ProcedureReturn job : EndIf
      o = avkOpNext[o]
    Wend
  EndIf
  PokeI(*bytes, blitBytes)
  ProcedureReturn #VK_SUCCESS
EndProcedure

CompilerEndIf
