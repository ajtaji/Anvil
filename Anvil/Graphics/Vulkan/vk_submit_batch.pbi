Global Dim avkBatchBoundaries.AnvilVkSemaphoreBoundary[#ANVIL_VK_MAX_SEMAPHORE_OPS]
Global avkBatchBoundaryCount.i, avkBatchPublished.i, avkBatchRetired.i

; Ordered primary command buffers share a submission fence and semaphore transaction.
; The pending suffix owns its recorded dependencies. Each member acquires its
; execution references when it reaches the head of the queue.
Procedure avkBatchBufferRefs(handle.i, delta.i)
  Define b.i=avkBufSlot(handle)
  If b : avkComputeBufferRefs(b,avkBufMemSlot[b],delta) : EndIf
EndProcedure

Procedure avkBatchViewRefs(handle.i, delta.i)
  Define v.i=avkIvSlot(handle), img.i, mem.i
  If v
    avkIvInFlight[v]=avkIvInFlight[v]+delta
    img=avkImgSlot(avkIvImage[v])
    If img
      avkImgInFlight[img]=avkImgInFlight[img]+delta
      mem=avkImgMemSlot[img]
      If mem : avkMemInFlight[mem]=avkMemInFlight[mem]+delta : EndIf
    EndIf
  EndIf
EndProcedure

Procedure avkBatchPipelineRefs(pipeline.i, descriptorSet.i, delta.i)
  Define p.i=avkPipeSlot(pipeline), ds.i=avkDsSlot(descriptorSet), b.i, idx.i, samp.i
  If p : avkPipeInFlight[p]=avkPipeInFlight[p]+delta : EndIf
  If ds
    avkDsInFlight[ds]=avkDsInFlight[ds]+delta
    For b=0 To avkDsCount[ds]-1
      idx=ds*#ANVIL_VK_MAX_SET_BINDINGS+b
      avkBatchBufferRefs(avkDsBuf[idx],delta)
      avkBatchViewRefs(avkDsView[idx],delta)
      samp=avkSamplerSlot(avkDsSampler[idx])
      If samp : avkSampInFlight[samp]=avkSampInFlight[samp]+delta : EndIf
    Next
  EndIf
EndProcedure

Procedure avkBatchMemberRefs(c.i, delta.i)
  Define i.i, img.i, mem.i, fb.i, rp.i, draw.i, op.i
  avkFlightEventRefs(c,avkPoolDev[avkCmdPool[c]],delta)
  If delta>0 : avkCopyBufferRetain(c) : Else : avkCopyBufferRelease(c) : EndIf
  For i=0 To avkCbRefCount[c]-1
    img=avkRefSlot[avkRefIndex(c,i)] : mem=avkImgMemSlot[img]
    avkImgInFlight[img]=avkImgInFlight[img]+delta
    avkMemInFlight[mem]=avkMemInFlight[mem]+delta
  Next
  fb=avkFbSlot(avkCbFbHandle[c]) : rp=avkRpSlot(avkCbRpHandle[c])
  If fb
    avkFbInFlight[fb]=avkFbInFlight[fb]+delta
    avkBatchViewRefs(avkFbViewHandle[fb],delta)
    avkBatchViewRefs(avkFbDepthView[fb],delta)
  EndIf
  If rp : avkRpInFlight[rp]=avkRpInFlight[rp]+delta : EndIf
  draw=avkCbDrawHead[c]
  While draw
    avkBatchPipelineRefs(avkRecordedDraw[draw]\pipeline,avkRecordedDraw[draw]\descriptorSet,delta)
    avkBatchBufferRefs(avkRecordedDraw[draw]\indirectBuffer,delta)
    avkBatchBufferRefs(avkRecordedDraw[draw]\indexBuffer,delta)
    For i=0 To #ANVIL_VK_MAX_BINDINGS-1
      avkBatchBufferRefs(avkRecordedDraw[draw]\vertexBuffer[i],delta)
    Next
    draw=avkRecordedDraw[draw]\next
  Wend
  op=avkCbOpHead[c]
  While op
    If avkOpKind[op]=#ANVIL_VK_OP_DISPATCH
      avkBatchPipelineRefs(avkDispatch[op]\pipeline,avkDispatch[op]\descriptorSet,delta)
      avkBatchBufferRefs(avkDispatch[op]\indirect,delta)
    EndIf
    op=avkOpNext[op]
  Wend
EndProcedure

Procedure avkBatchClear()
  If avkBatchScratch : avkInternalFree(avkBatchScratch) : EndIf
  avkBatchScratch=0 : avkBatchCurrent=0 : avkBatchNext=0 : avkBatchCount=0
  avkBatchQueue=0 : avkBatchFence=0 : avkBatchSemaphores=0
  avkBatchBoundaryCount=0 : avkBatchPublished=0 : avkBatchRetired=0
EndProcedure

Procedure.i avkBatchAbort(rc.i)
  Define i.i,c.i,d.i
  If avkFlightQuarantined : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If avkBatchNext>1 Or avkBatchRetired Or rc=#VK_ERROR_DEVICE_LOST
    d=avkQueueDev[avkQueueSlot(avkBatchQueue)]
    avkBatchLostDevice[d]=avkToken(#ANVIL_VK_TYPE_DEVICE,d,avkDevGen[d])
    rc=#VK_ERROR_DEVICE_LOST
    avkCompleteCount=avkCompleteCount+1
  Else
    avkSubmitCount=avkSubmitCount-1
  EndIf
  For i=avkBatchNext To avkBatchCount-1
    c=avkCmdSlot(avkBatchCommands[i])
    avkBatchMemberRefs(c,-1)
    avkBatchRemaining[c]=avkBatchRemaining[c]-1
    If avkCmdState[c]=#ANVIL_VK_CB_PENDING : avkCmdState[c]=#ANVIL_VK_CB_EXECUTABLE : EndIf
  Next
  If avkBatchFence : avkFenceRelease(avkBatchFence) : EndIf
  If avkBatchSemaphores : avkSemaphoreRollback(avkBatchSemaphores) : EndIf
  avkBatchClear()
  ProcedureReturn rc
EndProcedure

Procedure.i avkBatchAdvance()
  Define c.i,handle.i,rc.i,t.i
  While avkFlightActive=0
    If avkBatchBoundaryCount
      t=avkSemaphoreReservationSlot(avkBatchSemaphores)
      If t=0 : ProcedureReturn avkBatchAbort(#VK_ERROR_DEVICE_LOST) : EndIf
      While avkBatchPublished<avkBatchBoundaryCount
        If avkBatchBoundaries[avkBatchPublished]\command>avkBatchNext : Break : EndIf
        avkSemaphoreExecuteOp(t,avkBatchPublished)
        avkBatchPublished=avkBatchPublished+1
      Wend
      While avkBatchRetired<avkBatchPublished
        If avkBatchBoundaries[avkBatchRetired]\batchEnd>avkBatchNext : Break : EndIf
        avkSemaphoreFinishBatchOp(t,avkBatchRetired)
        avkBatchRetired=avkBatchRetired+1
      Wend
    EndIf
    If avkBatchCurrent And avkBatchRemaining[avkBatchCurrent]>0
      avkCmdState[avkBatchCurrent]=#ANVIL_VK_CB_PENDING
    EndIf
    If avkBatchNext=avkBatchCount
      If avkBatchSemaphores
        If avkSemaphoreComplete(avkBatchSemaphores)<>#VK_SUCCESS : ProcedureReturn avkBatchAbort(#VK_ERROR_DEVICE_LOST) : EndIf
      EndIf
      If avkBatchFence : avkFenceSignal(avkBatchFence) : EndIf
      avkCompleteCount=avkCompleteCount+1
      avkBatchClear()
      ProcedureReturn #VK_SUCCESS
    EndIf
    handle=avkBatchCommands[avkBatchNext] : c=avkCmdSlot(handle)
    avkBatchMemberRefs(c,-1)
    avkBatchRemaining[c]=avkBatchRemaining[c]-1
    avkBatchNext=avkBatchNext+1 : avkBatchCurrent=c
    avkCmdState[c]=#ANVIL_VK_CB_EXECUTABLE
    rc=AnvilVkQueueSubmitOne(avkBatchQueue,handle,0,0)
    If rc<>#VK_SUCCESS : ProcedureReturn avkBatchAbort(rc) : EndIf
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkSubmitBatch(queue.i,count.i,*commands,fence.i,reservation.i,boundaryCount.i,*boundaries.AnvilVkSemaphoreBoundary)
  Define q.i=avkQueueSlot(queue),d.i,c.i,i.i,k.i,img.i,layout.i,rc.i,f.i
  Define Dim seen.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  If q=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkFlightActive Or avkBatchCount : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If count<1 Or count>#ANVIL_VK_MAX_COMMAND_BUFFERS Or *commands=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  d=avkQueueDev[q]
  For i=1 To #ANVIL_VK_MAX_IMAGES : avkBatchLayouts[i]=avkImgLayout[i] : Next
  avkBatchChecking=1 : avkBatchScratchBytes=0
  For i=0 To count-1
    avkBatchCheckIndex=i : avkBatchCommands[i]=PeekI(*commands+i*8)
    c=avkCmdSlot(avkBatchCommands[i])
    If c=0 : rc=#ANVIL_VK_ERR_HANDLE : Break : EndIf
    If seen[c] And (avkSecondaryChildrenReusable(c)=0 Or (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_SIMULTANEOUS_USE_BIT)=0 Or (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT))
      rc=#ANVIL_VK_ERR_STATE : Break
    EndIf
    seen[c]=1
    rc=AnvilVkQueueSubmitOne(queue,avkBatchCommands[i],0,0)
    If rc<>#VK_SUCCESS : Break : EndIf
    For k=0 To avkCbRefCount[c]-1
      img=avkRefSlot[avkRefIndex(c,k)] : layout=avkRefCur[avkRefIndex(c,k)]
      If layout<>#ANVIL_VK_LAYOUT_UNKNOWN : avkBatchLayouts[img]=layout : EndIf
    Next
  Next
  avkBatchChecking=0
  avkDrawListDiscard() : avkRenderClearDiscard()
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  If avkBatchScratchBytes
    rc=avkHeapBind()
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    avkBatchScratch=avkInternalAlloc(avkBatchScratchBytes)
    If avkBatchScratch=0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  EndIf
  If fence
    f=avkFenceAcquire(d,fence)
    If f<=0 : avkBatchClear() : ProcedureReturn f : EndIf
  EndIf
  If reservation
    rc=avkSemaphoreCommit(reservation)
    If rc<>#VK_SUCCESS
      If f : avkFenceRelease(f) : EndIf
      avkBatchClear() : ProcedureReturn rc
    EndIf
  EndIf
  If boundaryCount
    For i=0 To boundaryCount-1
      avkBatchBoundaries[i]\command=*boundaries\command : avkBatchBoundaries[i]\batchEnd=*boundaries\batchEnd
      *boundaries=*boundaries+SizeOf(AnvilVkSemaphoreBoundary)
    Next
    avkBatchBoundaryCount=boundaryCount
    avkSemaphoreStartSequence(avkSemaphoreReservationSlot(reservation))
  EndIf
  avkSubmitCount=avkSubmitCount+1
  avkBatchFence=f : avkBatchSemaphores=reservation : avkBatchQueue=queue : avkBatchCount=count
  For i=0 To count-1
    c=avkCmdSlot(avkBatchCommands[i])
    avkBatchMemberRefs(c,1)
    avkBatchRemaining[c]=avkBatchRemaining[c]+1 : avkCmdState[c]=#ANVIL_VK_CB_PENDING
  Next
  ProcedureReturn avkBatchAdvance()
EndProcedure
