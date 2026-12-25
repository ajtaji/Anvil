; SPDX-License-Identifier: MIT
; Inline a secondary operation stream at its position in the primary recording.
; Layout indices and copy command groups are local to their original stream.
; Each command owns its data and the parent-child links govern Vulkan lifetimes.

Procedure avkCopyRecordedData(*dst,*src,bytes.i)
  Define i.i
  ; An application's words may lie on any four-byte boundary, and memory
  ; without caches takes only aligned accesses.
  If ((*dst | *src) & 7)=0
    While i+8<=bytes : PokeI(*dst+i,PeekI(*src+i)) : i=i+8 : Wend
  ElseIf ((*dst | *src) & 3)=0
    While i+4<=bytes : PokeL(*dst+i,PeekL(*src+i)) : i=i+4 : Wend
  EndIf
  While i<bytes : PokeA(*dst+i,PeekA(*src+i)) : i=i+1 : Wend
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; The images a secondary recording names join those of the primary one, if its
  ; layouts agree. refs[k] is where image k of the child is found in the parent.
  Procedure.i avkOlderSecondaryRefs(parent.i,child.i,*refs)
    Define k.i,at.i,entry.i,fromRef.i,toRef.i
    For k=0 To avkCbRefCount[child]-1
      fromRef=avkRefIndex(child,k)
      at=avkCbMipRef(parent,avkRefImage[fromRef],avkRefSlot[fromRef],avkRefLayer[fromRef],avkRefMip[fromRef])
      PokeI(*refs+k*8,at) : If at<0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
      entry=avkRefEntry[fromRef]
      If entry<>#ANVIL_VK_LAYOUT_ANY
        If avkRefClaim(parent,at,entry)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
      EndIf
      If avkRefCur[fromRef]<>#ANVIL_VK_LAYOUT_UNKNOWN
        toRef=avkRefIndex(parent,at)
        avkRefCur[toRef]=avkRefCur[fromRef]
      EndIf
    Next
    ProcedureReturn #VK_SUCCESS
  EndProcedure
CompilerEndIf

CompilerIf #ANVIL_VK_GENERAL = 0
  Global Dim avkOpCopied.w[#ANVIL_VK_MAX_OPS+1]          ; what became of the operations of the stream being copied
CompilerEndIf
Procedure.i avkAppendSecondaryCommands(parent.i,child.i)
  Define src.i,dst.i,kind.i,i.i
  CompilerIf #ANVIL_VK_GENERAL = 0
    Define k.i,Dim refs.i[#ANVIL_VK_MAX_CB_REFS]
    k=avkOlderSecondaryRefs(parent,child,@refs[0]) : If k<>#VK_SUCCESS : ProcedureReturn k : EndIf
  CompilerEndIf
  src=avkCbOpHead[child]
  While src
    kind=avkOpKind[src]
    dst=avkOpAppend(parent,kind)
    If dst=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    CompilerIf #ANVIL_VK_GENERAL = 0
      avkOpCopied[src]=dst
      If avkOpRef[src]>=0 And avkOpRef[src]<avkCbRefCount[child] : avkOpRef[dst]=refs[avkOpRef[src]] : EndIf
      If avkOpDstRef[src]>=0 And avkOpDstRef[src]<avkCbRefCount[child] : avkOpDstRef[dst]=refs[avkOpDstRef[src]] : EndIf
      avkOpCopyGroup[dst]=avkOpCopied[avkOpCopyGroup[src]]
      avkOpOldLayout[dst]=avkOpOldLayout[src]
      avkOpNewLayout[dst]=avkOpNewLayout[src]
    CompilerEndIf
    avkOpColor[dst]=avkOpColor[src]
    avkOpBuffer[dst]=avkOpBuffer[src]
    avkOpBufferOffset[dst]=avkOpBufferOffset[src]
    avkOpDstBuffer[dst]=avkOpDstBuffer[src]
    avkOpDstOffset[dst]=avkOpDstOffset[src]
    avkOpSourceBytes[dst]=avkOpSourceBytes[src]
    CompilerIf #ANVIL_VK_GENERAL = 0
      avkOpClearLayerCount[dst]=avkOpClearLayerCount[src]
      avkOpImageX[dst]=avkOpImageX[src]
      avkOpImageY[dst]=avkOpImageY[src]
      avkOpSourcePitch[dst]=avkOpSourcePitch[src]
      avkOpBufferPitch[dst]=avkOpBufferPitch[src]
      avkOpRows[dst]=avkOpRows[src]
    CompilerEndIf
    Select kind
      Case #ANVIL_VK_OP_RESET_QUERIES,#ANVIL_VK_OP_TIMESTAMP,#ANVIL_VK_OP_COPY_QUERIES,#ANVIL_VK_OP_BEGIN_QUERY,#ANVIL_VK_OP_END_QUERY
        avkCopyRecordedData(@avkQueryOp[dst],@avkQueryOp[src],SizeOf(AnvilVkQueryCommand))
      Case #ANVIL_VK_OP_DISPATCH
        avkCopyRecordedData(@avkDispatch[dst],@avkDispatch[src],SizeOf(AnvilVkRecordedCompute))
      Case #ANVIL_VK_OP_UPDATE_BUFFER
        avkOpUpdate[dst]=avkHostAlloc(avkOpSourceBytes[src]) : If avkOpUpdate[dst]=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
        avkCopyRecordedData(avkHostAddress(avkOpUpdate[dst]),avkHostAddress(avkOpUpdate[src]),avkOpSourceBytes[src])
      Case #ANVIL_VK_OP_PASS,#ANVIL_VK_OP_NEXT,#ANVIL_VK_OP_DRAW,#ANVIL_VK_OP_CLEAR_RECT,#ANVIL_VK_OP_PASS_END : avkGraphicsOpCopy(dst,src)
      Case #ANVIL_VK_OP_IMAGE_WORK
        avkCopyRecordedData(@avkWork[dst],@avkWork[src],SizeOf(AnvilVkImageWork))
      Case #ANVIL_VK_OP_EVENT_SET,#ANVIL_VK_OP_EVENT_RESET,#ANVIL_VK_OP_EVENT_WAIT
        If kind<>#ANVIL_VK_OP_EVENT_WAIT
          avkOpEventStage[dst]=avkOpEventStage[src] : avkOpEventWrites[dst]=avkOpEventWrites[src]
          avkCopyRecordedData(@avkOpEventAction[dst*#ANVIL_VK_EVENT_WRITES_PER_OP],@avkOpEventAction[src*#ANVIL_VK_EVENT_WRITES_PER_OP],avkOpEventWrites[src])
        EndIf
        avkOpEventCount[dst]=avkOpEventCount[src]
        For i=0 To avkOpEventCount[src]-1
          avkOpEvent[dst*#ANVIL_VK_EVENTS_PER_OP+i]=avkOpEvent[src*#ANVIL_VK_EVENTS_PER_OP+i]
        Next
    EndSelect
    CompilerIf #ANVIL_VK_GENERAL = 0
      Select kind
        Case #ANVIL_VK_OP_MIP_TRANSFER
          avkCopyRecordedData(@avkOpMipTransfer[dst],@avkOpMipTransfer[src],SizeOf(AnvilVkBackendColorCopy))
        Case #ANVIL_VK_OP_PACKED_COPY,#ANVIL_VK_OP_CLEAR_DEPTH
          avkCopyRecordedData(@avkOpPacked[dst],@avkOpPacked[src],SizeOf(AnvilVkBackendPackedCopy))
        Case #ANVIL_VK_OP_BLIT_IMAGE
          avkCopyRecordedData(@avkOpBlit[dst],@avkOpBlit[src],SizeOf(AnvilVkBackendBlit))
      EndSelect
    CompilerEndIf
    src=avkOpNext[src]
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  Declare.i avkAppendInheritedDraws(parent.i,child.i)
CompilerEndIf

Procedure avkExecuteSecondaries(commandBuffer.i,count.i,*buffers)
  Define parent.i=avkCmdSlot(commandBuffer),child.i,state.i,flags.i,i.i,link.i,rc.i
  If parent=0 : ProcedureReturn : EndIf
  If avkCmdState[parent]<>#ANVIL_VK_CB_RECORDING Or avkCmdLevel[parent]<>#VK_COMMAND_BUFFER_LEVEL_PRIMARY
    avkCbFail(parent,#ANVIL_VK_ERR_STATE,"vkCmdExecuteCommands requires a recording primary command buffer.")
    ProcedureReturn
  EndIf
  If avkCbQueryPool[parent] And #ANVIL_VK_GENERAL = 0
    avkCbFail(parent,#VK_ERROR_FEATURE_NOT_PRESENT,"This device does not support inherited occlusion queries.")
    ProcedureReturn
  EndIf
  If avkCbRpActive[parent] And avkCbSecondaryContents[parent]=0
    avkCbFail(parent,#VK_ERROR_FEATURE_NOT_PRESENT,"vkCmdExecuteCommands requires secondary contents in the active subpass.")
    ProcedureReturn
  EndIf
  If count=0 Or *buffers=0
    avkCbFail(parent,#ANVIL_VK_ERR_ARGS,"vkCmdExecuteCommands needs at least one secondary command buffer.")
    ProcedureReturn
  EndIf
  For i=0 To count-1
    child=avkCmdSlot(PeekI(*buffers+i*8))
    If child=0 Or avkCmdLevel[child]<>#VK_COMMAND_BUFFER_LEVEL_SECONDARY Or avkPoolDev[avkCmdPool[child]]<>avkPoolDev[avkCmdPool[parent]]
      avkCbFail(parent,#ANVIL_VK_ERR_HANDLE,"A secondary command buffer has the wrong level, owner or generation.")
      ProcedureReturn
    EndIf
    state=avkEffectiveCommandState(child)
    flags=avkCmdBeginFlags[child]
    link=avkSecondaryIndex(parent,child)
    If (state<>#ANVIL_VK_CB_EXECUTABLE And state<>#ANVIL_VK_CB_PENDING) Or Bool(flags & #VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT)<>Bool(avkCbRpActive[parent]) Or (avkCbRpDone[child] And #ANVIL_VK_GENERAL = 0)
      avkCbFail(parent,#ANVIL_VK_ERR_STATE,"A secondary command buffer has an incompatible recording state or render pass.")
      ProcedureReturn
    EndIf
    If (flags & #VK_COMMAND_BUFFER_USAGE_SIMULTANEOUS_USE_BIT)=0 Or (flags & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
      If avkSecondaryLink[link] Or state=#ANVIL_VK_CB_PENDING
        avkCbFail(parent,#ANVIL_VK_ERR_STATE,"A secondary command buffer was reused without simultaneous-use eligibility.")
        ProcedureReturn
      EndIf
      avkSecondaryInvalidateParents(child)
    EndIf
    CompilerIf #ANVIL_VK_GENERAL = 1
      rc=avkAppendSecondaryCommands(parent,child)
    CompilerElse
      If avkCbRpActive[parent] : rc=avkAppendInheritedDraws(parent,child) : Else : rc=avkAppendSecondaryCommands(parent,child) : EndIf
    CompilerEndIf
    If rc<>#VK_SUCCESS
      avkCbFail(parent,rc,"The secondary command stream exceeds recording storage or requires an incompatible image layout.")
      ProcedureReturn
    EndIf
    If avkSecondaryLink[link]=0
      avkSecondaryLink[link]=1
      avkSecondaryParents[child]=avkSecondaryParents[child]+1
      avkSecondaryChildren[parent]=avkSecondaryChildren[parent]+1
    EndIf
  Next
  avkResetRecordingBindings(parent)
EndProcedure
