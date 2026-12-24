; Run one checked transfer of the older path (vk_sizes.pbi): a copy with an image, a blit
; or a resolve. The queue owns the resources until completion.
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

Procedure.i avkOlderTransfer(c.i,d.i,o.i)
  Define job.i
  Define blitCopy.AnvilVkBackendImageCopy
  Define sourceImageSlot.i
  Define destinationImageSlot.i
  Define copyBytes.i
  Define copyRows.i
  Define sourcePitch.i
  Define destinationPitch.i
  Define target.i
  Define sourceBase.i
  Define destinationBase.i
  Define copy.AnvilVkBackendImageCopy
  Define tiledCopy.AnvilVkBackendTiledImageCopy
  Define tiledRect.AnvilVkBackendTiledRectCopy
  Define linearTiledRect.AnvilVkBackendLinearTiledRectCopy
  Define tiledRead.AnvilVkBackendTiledReadback
  If avkOpKind[o]=#ANVIL_VK_OP_MIP_TRANSFER
    copy\colorCopy=@avkOpMipTransfer[o]
    job=avkBackendSubmitImageCopy(@copy)
    avkFlightBackendAttempted=1
    If job<>#ANVIL_VK_JOB_DONE
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"The mip transfer failed during execution.")
    EndIf
  ElseIf avkOpKind[o]=#ANVIL_VK_OP_PACKED_COPY
    Define packedCopy.AnvilVkBackendImageCopy
    packedCopy\packed=@avkOpPacked[o]
    job=avkBackendSubmitImageCopy(@packedCopy)
    avkFlightBackendAttempted=1
    If job<>#ANVIL_VK_JOB_DONE
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"Packed depth/stencil transfer failed.")
    EndIf
  ElseIf avkOpKind[o]=#ANVIL_VK_OP_BLIT_IMAGE Or avkOpKind[o]=#ANVIL_VK_OP_RESOLVE_ATTACHMENT
    avkOpBlit[o]\scratch=avkInternalBase(avkFlightComputeScratch)
    blitCopy\blit=@avkOpBlit[o]
    job=avkBackendSubmitImageCopy(@blitCopy)
    If job<>#ANVIL_VK_JOB_DONE
      avkFlightBackendAttempted=1 : avkFlightQuarantined=1 : avkBackendGpuLeaseQuarantine(#ANVIL_VK_GPU_LEASE_QUEUE)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"Image blit or resolve completion was uncertain. Its scratch and image references remain held.")
    EndIf
  ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE
    sourceImageSlot = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
    destinationImageSlot = avkRefSlot[avkRefIndex(c, avkOpDstRef[o])]
    If avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_OPTIMAL And avkImageStorageTiling(destinationImageSlot) = #VK_IMAGE_TILING_LINEAR
      copyBytes = avkOpSourceBytes[o]
      copyRows = avkOpSourcePitch[o]
      destinationPitch = avkImgPitch[destinationImageSlot]
      tiledRead\windowBase = avkHeapBase : tiledRead\windowBytes = avkHeapBytes
      tiledRead\sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
      tiledRead\sourceBytes = avkImgSize[sourceImageSlot]
      tiledRead\destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot] + avkOpDstOffset[o]
      tiledRead\destinationBytes = (copyRows - 1) * destinationPitch + copyBytes
      tiledRead\destinationPitch = destinationPitch
      tiledRead\width = avkImgW[sourceImageSlot] : tiledRead\height = avkImgH[sourceImageSlot]
      tiledRead\sourceLayout = avkImgBackendLayout[sourceImageSlot]
      tiledRead\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledRead\paddedHeight = avkImgPaddedH[sourceImageSlot]
      tiledRead\sourceX = avkOpImageX[o] : tiledRead\sourceY = avkOpImageY[o]
      tiledRead\regionWidth = copyBytes / #ANVIL_VK_BGRA8_TEXEL_BYTES : tiledRead\regionHeight = copyRows
      If avkOpRows[o] = 4
        job = avkBackendSubmitTiledMicroReadback(@tiledRead)
      Else
        job = avkBackendSubmitTiledReadback(@tiledRead)
      EndIf
      If job <> #ANVIL_VK_JOB_DONE
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while copying an optimal Vulkan image to linear memory (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
    ElseIf avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_OPTIMAL
      If avkOpRows[o] = 1 Or avkOpRows[o] = 3 Or avkOpRows[o] = 6
        tiledRect\windowBase = avkHeapBase : tiledRect\windowBytes = avkHeapBytes
        tiledRect\sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
        tiledRect\sourceBytes = avkImgSize[sourceImageSlot]
        tiledRect\destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
        tiledRect\destinationBytes = avkImgSize[destinationImageSlot]
        tiledRect\width = avkImgW[sourceImageSlot] : tiledRect\height = avkImgH[sourceImageSlot]
        tiledRect\sourceLayout = avkImgBackendLayout[sourceImageSlot] : tiledRect\destinationLayout = avkImgBackendLayout[destinationImageSlot]
        tiledRect\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledRect\paddedHeight = avkImgPaddedH[sourceImageSlot]
        tiledRect\sourceX = avkOpImageX[o] : tiledRect\sourceY = avkOpImageY[o]
        tiledRect\destinationX = avkOpBufferOffset[o] : tiledRect\destinationY = avkOpBufferPitch[o]
        tiledRect\regionWidth = avkOpSourceBytes[o] / 4 : tiledRect\regionHeight = avkOpSourcePitch[o]
        If avkOpRows[o] = 3
          job = avkBackendSubmitTiledMicroCopy(@tiledRect)
        ElseIf avkOpRows[o] = 6
          job = avkBackendSubmitTiledEdgeTailCopy(@tiledRect)
        Else
          job = avkBackendSubmitTiledRectCopy(@tiledRect)
        EndIf
        If job <> #ANVIL_VK_JOB_DONE
          avkFlightBackendAttempted = 1
          avkFlightComplete(0)
          ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the guarded DMA backend failed while copying partial optimal-image tiles (VkResult -4); the flight may remain quarantined until completion is proven.")
        EndIf
      Else
      tiledCopy\windowBase = avkHeapBase : tiledCopy\windowBytes = avkHeapBytes
      tiledCopy\sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
      tiledCopy\sourceBytes = avkImgSize[sourceImageSlot]
      tiledCopy\destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
      tiledCopy\destinationBytes = avkImgSize[destinationImageSlot]
      tiledCopy\width = avkImgW[sourceImageSlot] : tiledCopy\height = avkImgH[sourceImageSlot]
      tiledCopy\sourceLayout = avkImgBackendLayout[sourceImageSlot] : tiledCopy\destinationLayout = avkImgBackendLayout[destinationImageSlot]
      tiledCopy\paddedWidth = avkImgPaddedW[sourceImageSlot] : tiledCopy\paddedHeight = avkImgPaddedH[sourceImageSlot]
      tiledCopy\timeoutUs = 250000
      job = avkBackendSubmitTiledImageCopy(@tiledCopy)
      If job <> #ANVIL_VK_JOB_DONE
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the TFU backend failed while copying an optimal Vulkan image (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
      EndIf
    ElseIf avkImageStorageTiling(destinationImageSlot) = #VK_IMAGE_TILING_OPTIMAL
      If avkOpRows[o] = 2 Or avkOpRows[o] = 5
        linearTiledRect\windowBase = avkHeapBase : linearTiledRect\windowBytes = avkHeapBytes
        linearTiledRect\sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot]
        linearTiledRect\sourceBytes = avkImgSize[sourceImageSlot] : linearTiledRect\sourcePitch = avkImgPitch[sourceImageSlot]
        linearTiledRect\sourceViewWidth = avkImgW[sourceImageSlot] : linearTiledRect\sourceViewHeight = avkImgH[sourceImageSlot]
        linearTiledRect\destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot]
        linearTiledRect\destinationBytes = avkImgSize[destinationImageSlot]
        linearTiledRect\width = avkImgW[sourceImageSlot] : linearTiledRect\height = avkImgH[sourceImageSlot]
        linearTiledRect\destinationLayout = avkImgBackendLayout[destinationImageSlot]
        linearTiledRect\paddedWidth = avkImgPaddedW[destinationImageSlot] : linearTiledRect\paddedHeight = avkImgPaddedH[destinationImageSlot]
        linearTiledRect\sourceX = avkOpImageX[o] : linearTiledRect\sourceY = avkOpImageY[o]
        linearTiledRect\destinationX = avkOpBufferOffset[o] : linearTiledRect\destinationY = avkOpBufferPitch[o]
        linearTiledRect\regionWidth = avkOpSourceBytes[o] / 4 : linearTiledRect\regionHeight = avkOpSourcePitch[o]
        If avkOpRows[o] = 5
          job = avkBackendSubmitLinearTiledMicroCopy(@linearTiledRect)
        Else
          job = avkBackendSubmitLinearTiledRectCopy(@linearTiledRect)
        EndIf
        If job <> #ANVIL_VK_JOB_DONE
          avkFlightBackendAttempted = 1
          avkFlightComplete(0)
          ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the guarded DMA backend failed while copying partial linear-image rows to optimal tiles (VkResult -4); the flight may remain quarantined until completion is proven.")
        EndIf
      Else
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
      job = avkBackendSubmitImageCopy(@copy)
      If job <> #ANVIL_VK_JOB_DONE
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the TFU backend failed while copying a linear Vulkan image into an optimal image (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
      EndIf
    Else
    sourcePitch = avkImgPitch[sourceImageSlot]
    destinationPitch = avkImgPitch[destinationImageSlot]
    copyBytes = avkOpSourceBytes[o]
    copyRows = avkOpSourcePitch[o]
    sourceBase = avkHeapBase + avkMemOffset[avkImgMemSlot[sourceImageSlot]] + avkImgMemOffset[sourceImageSlot] + avkOpBufferOffset[o]
    destinationBase = avkHeapBase + avkMemOffset[avkImgMemSlot[destinationImageSlot]] + avkImgMemOffset[destinationImageSlot] + avkOpDstOffset[o]
    If copyBytes = sourcePitch And copyBytes = destinationPitch
      job = avkBackendSubmitBufferCopy(sourceBase, destinationBase, copyBytes * copyRows)
    Else
      job = avkBackendSubmitBufferCopyRows(sourceBase, sourcePitch, destinationBase, destinationPitch, copyBytes, copyRows)
    EndIf
    avkFlightBackendAttempted = 1
    If job <> #ANVIL_VK_JOB_DONE
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while copying a Vulkan image region (VkResult -4); the flight may remain quarantined until completion is proven.")
    EndIf
    EndIf
  ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER_IMAGE
    target = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
    If avkImageStorageTiling(target) = #VK_IMAGE_TILING_LINEAR
      copyBytes = avkOpSourcePitch[o]
      sourcePitch = avkOpBufferPitch[o]
      copyRows = avkOpRows[o]
      destinationPitch = avkImgPitch[target]
      destinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[o])) + avkOpDstOffset[o]
      If avkCopyBufferResolve(avkOpBuffer[o], d, avkOpBufferOffset[o], avkOpSourceBytes[o], @sourceBase, avkImageCopyAlignment(target)) = 0
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the buffer-to-image source changed after submission preflight (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
      If copyBytes = sourcePitch And copyBytes = destinationPitch
        job = avkBackendSubmitBufferCopy(sourceBase, destinationBase, copyBytes * copyRows)
        If job <> #ANVIL_VK_JOB_DONE
          avkFlightBackendAttempted = 1
          avkFlightComplete(0)
          ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while uploading a linear Vulkan image (VkResult -4); the flight may remain quarantined until completion is proven.")
        EndIf
      Else
        job = avkBackendSubmitBufferCopyRows(sourceBase, sourcePitch, destinationBase, destinationPitch, copyBytes, copyRows)
        If job <> #ANVIL_VK_JOB_DONE
          avkFlightBackendAttempted = 1
          avkFlightComplete(0)
          ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while uploading linear Vulkan image rows (VkResult -4); the flight may remain quarantined until completion is proven.")
        EndIf
      EndIf
    Else
      If avkCopyBufferResolve(avkOpBuffer[o], d, avkOpBufferOffset[o], avkOpSourceBytes[o], @sourceBase, avkImageCopyAlignment(target)) = 0
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the optimal-image source changed after submission preflight (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
      If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_RECT_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
        linearTiledRect\windowBase = avkHeapBase : linearTiledRect\windowBytes = avkHeapBytes
        linearTiledRect\sourceBase = sourceBase : linearTiledRect\sourceBytes = avkOpSourceBytes[o] : linearTiledRect\sourcePitch = avkOpBufferPitch[o]
        linearTiledRect\sourceViewWidth = avkOpSourcePitch[o] / 4 : linearTiledRect\sourceViewHeight = avkOpRows[o]
        linearTiledRect\destinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[o]))
        linearTiledRect\destinationBytes = avkImgLayerBytes[target]
        linearTiledRect\width = avkImgW[target] : linearTiledRect\height = avkImgH[target]
        linearTiledRect\destinationLayout = avkImgBackendLayout[target]
        linearTiledRect\paddedWidth = avkImgPaddedW[target] : linearTiledRect\paddedHeight = avkImgPaddedH[target]
        linearTiledRect\sourceX = 0 : linearTiledRect\sourceY = 0
        linearTiledRect\destinationX = avkOpImageX[o] : linearTiledRect\destinationY = avkOpImageY[o]
        linearTiledRect\regionWidth = avkOpSourcePitch[o] / 4 : linearTiledRect\regionHeight = avkOpRows[o]
        If avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_MICRO_TAG
          job = avkBackendSubmitLinearTiledMicroCopy(@linearTiledRect)
        ElseIf avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_TAG Or avkOpDstOffset[o] = #ANVIL_VK_BUFFER_TILED_GRID_4X4_TAG
          job = avkBackendSubmitLinearTiledGridCopy(@linearTiledRect)
        Else
          job = avkBackendSubmitLinearTiledRectCopy(@linearTiledRect)
        EndIf
        If job <> #ANVIL_VK_JOB_DONE
          avkFlightBackendAttempted = 1
          avkFlightComplete(0)
          ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the guarded DMA backend failed while scattering buffer rows into optimal-image tiles (VkResult -4); the flight may remain quarantined until completion is proven.")
        EndIf
      Else
      copy\windowBase = avkHeapBase : copy\windowBytes = avkHeapBytes
      copy\sourceBase = sourceBase : copy\sourceBytes = avkOpSourceBytes[o]
      copy\sourcePitch = avkOpBufferPitch[o]
      copy\destinationBase = avkRefAddress(avkRefIndex(c,avkOpRef[o]))
      copy\destinationBytes = avkImgLayerBytes[target]
      copy\width = avkImgW[target] : copy\height = avkImgH[target]
      copy\destinationLayout = avkImgBackendLayout[target]
      copy\paddedWidth = avkImgPaddedW[target] : copy\paddedHeight = avkImgPaddedH[target]
      copy\timeoutUs = 250000
      job = avkBackendSubmitImageCopy(@copy)
      If job < 0
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the graphics device failed while executing ordered vkCmdCopyBufferToImage transfers (VkResult -4); the destination layout was not advanced, the flight may remain quarantined until completion is proven.")
      EndIf
      If job = #ANVIL_VK_JOB_PENDING : ProcedureReturn #ANVIL_VK_JOB_PENDING : EndIf
      EndIf
    EndIf
  ElseIf avkOpKind[o] = #ANVIL_VK_OP_COPY_IMAGE_BUFFER
    sourceImageSlot = avkRefSlot[avkRefIndex(c, avkOpRef[o])]
    copyBytes = avkOpSourceBytes[o]
    copyRows = avkOpSourcePitch[o]
    destinationPitch = avkOpBufferPitch[o]
    If avkTransferBufferResolve(avkOpBuffer[o], d, #VK_BUFFER_USAGE_TRANSFER_DST_BIT, avkOpBufferOffset[o], (copyRows - 1) * destinationPitch + copyBytes, @destinationBase) = 0
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the image-to-buffer readback destination changed after submission preflight (VkResult -4); the flight may remain quarantined until completion is proven.")
    EndIf
    If avkImageStorageTiling(sourceImageSlot) = #VK_IMAGE_TILING_OPTIMAL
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
        job = avkBackendSubmitTiledMicroReadback(@tiledRead)
      Else
        job = avkBackendSubmitTiledReadback(@tiledRead)
      EndIf
      If job <> #ANVIL_VK_JOB_DONE
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while reading an optimal Vulkan image into a buffer (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
      ProcedureReturn #ANVIL_VK_JOB_DONE
    EndIf
    sourcePitch = avkImgPitch[sourceImageSlot]
    sourceBase = avkRefAddress(avkRefIndex(c,avkOpRef[o])) + avkOpDstOffset[o]
    If copyBytes = sourcePitch And copyBytes = destinationPitch
      job = avkBackendSubmitBufferCopy(sourceBase, destinationBase, copyBytes * copyRows)
      If job <> #ANVIL_VK_JOB_DONE
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while reading a Vulkan image into a buffer (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
    Else
      job = avkBackendSubmitBufferCopyRows(sourceBase, sourcePitch, destinationBase, destinationPitch, copyBytes, copyRows)
      If job <> #ANVIL_VK_JOB_DONE
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the DMA backend failed while reading Vulkan image rows into a buffer (VkResult -4); the flight may remain quarantined until completion is proven.")
      EndIf
    EndIf
  EndIf
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure

; Run a clear or a render pass of the older path. *more is set to 1 when it needs
; another round, *leave when the flight is to stop with the answer.
Procedure.i avkOlderAdvance(op.i, *more, *leave)
  Define img.i, job.i, layout.AnvilVkBackendTargetLayout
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
        PokeI(*more, Bool(avkFlightClearLayerOffset < avkOpClearLayerCount[op]))
        If PeekI(*more) = 0 : avkFlightClearLayerOffset = 0 : EndIf
      EndIf
    Case #ANVIL_VK_OP_RENDER_CLEAR, #ANVIL_VK_OP_DRAW_PASS
      job = avkCloseLatePass(avkFlightCb,op)
      If job <> #VK_SUCCESS : PokeI(*leave, 1) : ProcedureReturn job : EndIf
      avkBackendRefusalCode = 0
      job = avkSubmitRenderSlice(op,*more)
      If job = #ANVIL_VK_JOB_REFUSED And avkBackendRefusalCode < 0
        job = avkBackendRefusalCode
        If avkFlightCancelAdmission() <> 0
          PokeI(*leave, 1) : ProcedureReturn avkFault(job, "the graphics backend refused draw admission before launch; reservations were rolled back, the fence remains unsignalled and the command buffer may be retried.")
        EndIf
        ; Refused before launch, and the commands ahead of it have completed:
        ; nothing is outstanding, so the flight's resources can be released.
        avkFlightBackendAttempted=0 : avkFlightComplete(0)
        PokeI(*leave, 1) : ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST,"The backend refused a render pass after earlier commands of its submission had run.")
      EndIf
      If job < 0
        avkFlightBackendAttempted = 1
        avkFlightComplete(0)
        avkFault(#VK_ERROR_DEVICE_LOST, "the graphics device failed while executing a draw (VkResult -4, VK_ERROR_DEVICE_LOST); the flight may remain quarantined until completion is proven. AnvilVkBackendNativeError() carries the backend's own diagnostic code; inspect that backend's fault and capacity telemetry before resubmitting.")
        PokeI(*leave, 1) : ProcedureReturn #VK_ERROR_DEVICE_LOST
      EndIf
  EndSelect
  ProcedureReturn job
EndProcedure

CompilerEndIf
