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

Procedure avkBatchDescriptorRefs(descriptorSet.i,delta.i)
  Define ds.i=avkDsSlot(descriptorSet),b.i,idx.i,samp.i
  If ds
    avkDsInFlight[ds]=avkDsInFlight[ds]+delta
    For b=0 To avkDsCount[ds]-1
      idx=avkDsFirst[ds]+b
      avkBatchBufferRefs(avkDescBuf[idx],delta)
      avkBatchViewRefs(avkDescView[idx],delta)
      samp=avkSamplerSlot(avkDescSampler[idx])
      If samp : avkSampInFlight[samp]=avkSampInFlight[samp]+delta : EndIf
    Next
  EndIf
EndProcedure

Procedure avkBatchMemberRefs(c.i, delta.i)
  Define i.i, img.i, mem.i, fb.i, rp.i, draw.i, op.i
  avkFlightSyncRefs(c,avkPoolDev[avkCmdPool[c]],delta)
  If delta>0 : avkCopyBufferRetain(c) : Else : avkCopyBufferRelease(c) : EndIf
  For i=0 To avkCbRefCount[c]-1
    img=avkRefSlot[avkRefIndex(c,i)] : mem=avkImgMemSlot[img]
    avkImgInFlight[img]=avkImgInFlight[img]+delta
    avkMemInFlight[mem]=avkMemInFlight[mem]+delta
  Next
  draw=avkCbDrawHead[c]
  While draw
    Define p.i=avkPipeSlot(avkRecordedDraw[draw]\pipeline),uniformSet.i=0,sampleSet.i=0
    If p
      avkPipeInFlight[p]=avkPipeInFlight[p]+delta
      If avkPipeUsesUniform[p]
        uniformSet=avkRecordedGraphicsSet(draw,avkPipeUniformSet[p])
        avkBatchDescriptorRefs(uniformSet,delta)
      EndIf
      If avkPipeUsesSample[p]
        sampleSet=avkRecordedGraphicsSet(draw,avkPipeSampleSet[p])
        If sampleSet<>uniformSet : avkBatchDescriptorRefs(sampleSet,delta) : EndIf
      EndIf
    EndIf
    avkBatchBufferRefs(avkRecordedDraw[draw]\indirectBuffer,delta)
    avkBatchBufferRefs(avkRecordedDraw[draw]\indexBuffer,delta)
    For i=0 To #ANVIL_VK_MAX_BINDINGS-1
      avkBatchBufferRefs(avkRecordedDraw[draw]\vertexBuffer[i],delta)
    Next
    draw=avkRecordedDraw[draw]\next
  Wend
  avkComputeFlightRefs(c,delta)
  op=avkCbOpHead[c]
  While op
    If avkOpKind[op]=#ANVIL_VK_OP_DRAW_PASS Or avkOpKind[op]=#ANVIL_VK_OP_RENDER_CLEAR
      fb=avkFbSlot(avkRecordedPass[op]\framebuffer) : rp=avkRpSlot(avkRecordedPass[op]\renderPass)
      avkFbInFlight[fb]=avkFbInFlight[fb]+delta
      avkRpInFlight[rp]=avkRpInFlight[rp]+delta
      If avkRpSignature[rp]\colorTargetCount>1
        For i=0 To avkFbColorViews[fb]\count-1
          avkBatchViewRefs(avkFbColorViews[fb]\view[i],delta)
        Next
      Else
        avkBatchViewRefs(avkFbViewHandle[fb],delta)
        avkBatchViewRefs(avkFbDepthView[fb],delta)
      EndIf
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
    If avkQueuePromoting=0 : avkSubmitCount=avkSubmitCount-1 : EndIf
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
  Define layer.i,level.i,index.i
  For i=1 To #ANVIL_VK_TRACKED_IMAGES
    If avkImgLive[i]
      For level=0 To avkImgLevels[i]-1
        For layer=0 To avkImgLayers[i]-1
          index=avkSubresourceIndex(i,layer,level) : avkBatchLayouts[index]=avkImgLayout[index]
        Next
      Next
    EndIf
  Next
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
      If layout<>#ANVIL_VK_LAYOUT_UNKNOWN : avkBatchLayouts[avkSubresourceIndex(img,avkRefLayer[avkRefIndex(c,k)],avkRefMip[avkRefIndex(c,k)])]=layout : EndIf
    Next
  Next
  avkBatchChecking=0
  avkDrawListDiscard()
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
  If avkQueuePromoting=0 : avkSubmitCount=avkSubmitCount+1 : EndIf
  avkBatchFence=f : avkBatchSemaphores=reservation : avkBatchQueue=queue : avkBatchCount=count
  For i=0 To count-1
    c=avkCmdSlot(avkBatchCommands[i])
    avkBatchMemberRefs(c,1)
    avkBatchRemaining[c]=avkBatchRemaining[c]+1 : avkCmdState[c]=#ANVIL_VK_CB_PENDING
  Next
  ProcedureReturn avkBatchAdvance()
EndProcedure

; Queue submissions retain their own completion fence and ordered semaphore
; operations even when the one hardware flight is stopped at a host event.
#ANVIL_VK_MAX_QUEUED_SUBMISSIONS = 64
#ANVIL_VK_MAX_TIMELINE_POINTS = 16
; Numbers of timeline semaphores a submission waits for, and those it sets when done.
Structure AnvilVkTimelinePoints Align #PB_Structure_AlignC
  waits.i : signals.i
  semaphore.i[2 * #ANVIL_VK_MAX_TIMELINE_POINTS]
  value.q[2 * #ANVIL_VK_MAX_TIMELINE_POINTS]
EndStructure
Structure AnvilVkQueuedSubmission
  queue.i
  fence.i
  groups.i
  commandCount.i
  opCount.i
  commands.i[#ANVIL_VK_MAX_COMMAND_BUFFERS]
  ops.AnvilVkSemaphoreOp[#ANVIL_VK_MAX_SEMAPHORE_OPS]
  boundaries.AnvilVkSemaphoreBoundary[#ANVIL_VK_MAX_SEMAPHORE_OPS]
  times.AnvilVkTimelinePoints
EndStructure
Global Dim avkQueued.AnvilVkQueuedSubmission[#ANVIL_VK_MAX_QUEUED_SUBMISSIONS]
Global avkQueueHead.i

Global avkTimesNow.AnvilVkTimelinePoints           ; of the submission that is running
Procedure.i avkTimelineReached(have.q, want.q)
  Define d.q = have ! want
  If d < 0 : ProcedureReturn Bool(have < 0) : EndIf      ; the numbers have no sign
  ProcedureReturn Bool(have >= want)
EndProcedure
Procedure.i avkTimesReady(*t.AnvilVkTimelinePoints)
  Define k.i, s.i
  For k = 0 To *t\waits - 1
    s = avkSemaphoreSlot(*t\semaphore[k]) : If s : If avkTimelineReached(avkSemValue[s], *t\value[k]) = 0 : ProcedureReturn 0 : EndIf : EndIf
  Next
  ProcedureReturn 1
EndProcedure
; When nothing runs any more, what ran has set its numbers.
Procedure avkTimesDone()
  Define k.i, s.i
  If avkTimesNow\signals = 0 Or avkFlightActive Or avkBatchCount : ProcedureReturn : EndIf
  For k = 0 To avkTimesNow\signals - 1
    s = avkSemaphoreSlot(avkTimesNow\semaphore[#ANVIL_VK_MAX_TIMELINE_POINTS + k]) : If s : avkSemValue[s] = avkTimesNow\value[#ANVIL_VK_MAX_TIMELINE_POINTS + k] : EndIf
  Next
  avkTimesNow\signals = 0
EndProcedure
Procedure.i avkQueueStartSubmission(queue.i,count.i,*commands,fence.i,opCount.i,*ops.AnvilVkSemaphoreOp,*boundaries.AnvilVkSemaphoreBoundary,groups.i)
  Define d.i=avkQueueDev[avkQueueSlot(queue)],reservation.i,rc.i,command.i
  If opCount
    rc=avkSemaphoreReserveSequence(avkToken(#ANVIL_VK_TYPE_DEVICE,d,avkDevGen[d]),opCount,*ops,@reservation,Bool(groups>1))
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  EndIf
  If count>1 Or (groups>1 And count And opCount)
    rc=avkSubmitBatch(queue,count,*commands,fence,reservation,opCount,*boundaries)
  Else
    If count : command=PeekI(*commands) : EndIf
    rc=AnvilVkQueueSubmitOne(queue,command,fence,reservation)
  EndIf
  If rc<>#VK_SUCCESS And reservation And avkSemaphoreReservationSlot(reservation)
    If avkFlightQuarantined=0 Or (avkFlightSemaphoreReservation<>reservation And avkBatchSemaphores<>reservation)
      avkSemaphoreRollback(reservation)
    EndIf
  EndIf
  ProcedureReturn rc
EndProcedure

; Binary payload state after previously accepted work finishes on the serial queue.
Procedure.i avkQueueSemaphoreState(s.i)
  Define t.i,x.i
  If avkQueuedSemaphoreRefs[s] : ProcedureReturn avkQueuedSemaphoreFinal[s] : EndIf
  If avkSemPendingSignal[s] Or avkSemPendingWait[s]
    For t=1 To #ANVIL_VK_MAX_SEMAPHORE_RESERVATIONS
      If avkSemTxStage[t]=#ANVIL_VK_SEM_TX_COMMITTED
        x=avkSemTxStateIndex(t,s)
        If x And avkSemTxTouched[x] : ProcedureReturn avkSemTxFinal[x] : EndIf
      EndIf
    Next
  EndIf
  ProcedureReturn avkSemSignaled[s]
EndProcedure

Procedure.i avkQueueAppend(queue.i,count.i,*commands,fence.i,opCount.i,*ops.AnvilVkSemaphoreOp,*boundaries.AnvilVkSemaphoreBoundary,groups.i)
  Define d.i=avkQueueDev[avkQueueSlot(queue)],i.i,j.i,c.i,s.i,handle.i,signal.i,prior.i,rc.i
  Define Dim seen.a[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
  If avkFlightQuarantined Or avkBatchLostDevice[d]=avkToken(#ANVIL_VK_TYPE_DEVICE,d,avkDevGen[d]) : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If avkQueuedCount=#ANVIL_VK_MAX_QUEUED_SUBMISSIONS : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  Define *entry.AnvilVkQueuedSubmission=@avkQueued[(avkQueueHead+avkQueuedCount) % #ANVIL_VK_MAX_QUEUED_SUBMISSIONS]
  For i=0 To count-1
    handle=PeekI(*commands+i*8) : c=avkCmdSlot(handle)
    If c=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If avkPoolDev[avkCmdPool[c]]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
    If avkCmdLevel[c]<>#VK_COMMAND_BUFFER_LEVEL_PRIMARY Or (avkCmdState[c]<>#ANVIL_VK_CB_EXECUTABLE And avkCmdState[c]<>#ANVIL_VK_CB_PENDING)
      ProcedureReturn #ANVIL_VK_ERR_STATE
    EndIf
    If seen[c] Or avkEffectiveCommandState(c)=#ANVIL_VK_CB_PENDING
      If (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_SIMULTANEOUS_USE_BIT)=0 Or (avkCmdBeginFlags[c] & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT) Or avkSecondaryChildrenReusable(c)=0
        ProcedureReturn #ANVIL_VK_ERR_STATE
      EndIf
    EndIf
    If avkFlightSyncRefs(c,d,0)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    For j=0 To avkCbRefCount[c]-1
      s=avkImgSlot(avkRefImage[avkRefIndex(c,j)])
      If s=0 Or s<>avkRefSlot[avkRefIndex(c,j)] Or avkImgBound[s]=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    Next
    *entry\commands[i]=handle : seen[c]=1
  Next
  For i=0 To opCount-1
    handle=*ops\semaphore : s=avkSemaphoreSlot(handle)
    If s=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If avkSemDev[s]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
    If avkSemaphoreReservedByAny(s) : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    signal=Bool(*ops\operation=#ANVIL_VK_SEM_OP_SIGNAL)
    prior=avkQueueSemaphoreState(s)
    For j=0 To i-1
      If *entry\ops[j]\semaphore=handle
        prior=Bool(*entry\ops[j]\operation=#ANVIL_VK_SEM_OP_SIGNAL)
        If groups<=1 And prior=signal : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
      EndIf
    Next
    If signal=prior : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    *entry\ops[i]\semaphore=handle : *entry\ops[i]\operation=*ops\operation
    *entry\boundaries[i]\command=*boundaries\command : *entry\boundaries[i]\batchEnd=*boundaries\batchEnd
    *ops=*ops+SizeOf(AnvilVkSemaphoreOp) : *boundaries=*boundaries+SizeOf(AnvilVkSemaphoreBoundary)
  Next
  If fence
    rc=avkFenceAcquire(d,fence)
    If rc<=0 : ProcedureReturn rc : EndIf
  EndIf
  *entry\queue=queue : *entry\fence=fence : *entry\groups=groups
  *entry\commandCount=count : *entry\opCount=opCount : *entry\times\waits=0 : *entry\times\signals=0
  For i=0 To count-1
    c=avkCmdSlot(*entry\commands[i])
    avkBatchMemberRefs(c,1) : avkQueuedCommandRefs[c]=avkQueuedCommandRefs[c]+1
  Next
  For i=0 To opCount-1
    s=avkSemaphoreSlot(*entry\ops[i]\semaphore)
    avkQueuedSemaphoreRefs[s]=avkQueuedSemaphoreRefs[s]+1
    avkQueuedSemaphoreFinal[s]=Bool(*entry\ops[i]\operation=#ANVIL_VK_SEM_OP_SIGNAL)
  Next
  avkQueuedCount=avkQueuedCount+1 : avkSubmitCount=avkSubmitCount+1
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkQueueRemoveHead(*entry.AnvilVkQueuedSubmission)
  Define i.i,c.i,s.i
  If *entry\fence : avkFenceRelease(avkFenceSlot(*entry\fence)) : EndIf
  For i=0 To *entry\commandCount-1
    c=avkCmdSlot(*entry\commands[i])
    avkBatchMemberRefs(c,-1) : avkQueuedCommandRefs[c]=avkQueuedCommandRefs[c]-1
  Next
  For i=0 To *entry\opCount-1
    s=avkSemaphoreSlot(*entry\ops[i]\semaphore)
    avkQueuedSemaphoreRefs[s]=avkQueuedSemaphoreRefs[s]-1
  Next
  avkQueueHead=(avkQueueHead+1) % #ANVIL_VK_MAX_QUEUED_SUBMISSIONS
  avkQueuedCount=avkQueuedCount-1
EndProcedure

Procedure avkQueueDiscard()
  Define *entry.AnvilVkQueuedSubmission,d.i
  While avkQueuedCount
    *entry=@avkQueued[avkQueueHead]
    d=avkQueueDev[avkQueueSlot(*entry\queue)]
    avkBatchLostDevice[d]=avkToken(#ANVIL_VK_TYPE_DEVICE,d,avkDevGen[d])
    avkQueueRemoveHead(*entry)
  Wend
EndProcedure

Procedure.i avkQueueAdvance()
  Define *entry.AnvilVkQueuedSubmission,d.i,rc.i
  avkTimesDone()
  While avkQueuedCount And avkFlightActive=0 And avkBatchCount=0
    *entry=@avkQueued[avkQueueHead]
    If avkTimesReady(@*entry\times)=0 : ProcedureReturn #VK_SUCCESS : EndIf          ; it waits for a number the host sets
    avkCopyRecordedData(@avkTimesNow,@*entry\times,SizeOf(AnvilVkTimelinePoints))
    ; No user call intervenes between dropping queue references and acquiring
    ; the flight references. The fence becomes owned by this submission.
    avkQueueRemoveHead(*entry)
    avkQueuePromoting=1
    rc=avkQueueStartSubmission(*entry\queue,*entry\commandCount,@*entry\commands[0],*entry\fence,*entry\opCount,@*entry\ops[0],@*entry\boundaries[0],*entry\groups)
    avkQueuePromoting=0 : avkTimesDone()
    If rc<>#VK_SUCCESS
      d=avkQueueDev[avkQueueSlot(*entry\queue)]
      avkBatchLostDevice[d]=avkToken(#ANVIL_VK_TYPE_DEVICE,d,avkDevGen[d])
      avkQueueDiscard()
      ProcedureReturn #VK_ERROR_DEVICE_LOST
    EndIf
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Let finished work be finished, and start what waited for it.
Procedure avkTimelineGoOn()
  avkFlightPoll() : avkQueueAdvance()
EndProcedure
; A submission that may wait for timeline semaphores and set them. *times is 0 for none.
Procedure.i avkSubmitTimed(queue.i,count.i,*commands,fence.i,opCount.i,*ops.AnvilVkSemaphoreOp,*boundaries.AnvilVkSemaphoreBoundary,groups.i,*times.AnvilVkTimelinePoints)
  Define rc.i,*entry.AnvilVkQueuedSubmission
  If avkFlightActive Or avkBatchCount Or avkQueuedCount Or avkTimesNow\signals Or (*times And avkTimesReady(*times)=0)
    rc=avkQueueAppend(queue,count,*commands,fence,opCount,*ops,*boundaries,groups)
    If rc=#VK_SUCCESS And *times
      *entry=@avkQueued[(avkQueueHead+avkQueuedCount-1) % #ANVIL_VK_MAX_QUEUED_SUBMISSIONS] : avkCopyRecordedData(@*entry\times,*times,SizeOf(AnvilVkTimelinePoints))
    EndIf
    ProcedureReturn rc
  EndIf
  If *times : avkCopyRecordedData(@avkTimesNow,*times,SizeOf(AnvilVkTimelinePoints)) : EndIf
  rc=avkQueueStartSubmission(queue,count,*commands,fence,opCount,*ops,*boundaries,groups)
  If rc<>#VK_SUCCESS : avkTimesNow\signals=0 : EndIf
  avkTimesDone()
  ProcedureReturn rc
EndProcedure
