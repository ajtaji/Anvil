; Draw inputs that the CPU reads when it closes a render pass.
; SPDX-License-Identifier: MIT
;
; Every pass of a command buffer is closed before the first command runs, so
; that a bad draw is refused before anything has changed. Closing a draw reads
; two things from memory: the values of an index buffer, to find the highest
; vertex, and the arguments of an indirect draw. Everything else in a closed
; draw is an address that the GPU follows when the draw runs.
;
; If an earlier command of the same submission may write those two things, the
; pass is late. It is closed with placeholders first, which checks and retains
; its objects, and closed again from memory when its turn comes. The commands
; before it have completed by then.
#AVK_MAX_PRIOR_WRITES = 128
Structure AvkPriorWrite Align #PB_Structure_AlignC
  base.i
  bytes.i
EndStructure
Global Dim avkPriorWrite.AvkPriorWrite[#AVK_MAX_PRIOR_WRITES]
Global avkPriorWriteCount.i, avkPriorWritesUnknown.i
; The pass being closed for the second time, or zero.
Global avkLateOp.i

Procedure avkAddPriorWrite(base.i,bytes.i)
  If base<=0 Or bytes<1 : ProcedureReturn : EndIf
  If avkPriorWriteCount=#AVK_MAX_PRIOR_WRITES : avkPriorWritesUnknown=1 : ProcedureReturn : EndIf
  avkPriorWrite[avkPriorWriteCount]\base=base : avkPriorWrite[avkPriorWriteCount]\bytes=bytes
  avkPriorWriteCount=avkPriorWriteCount+1
EndProcedure

Procedure avkAddPriorBuffer(handle.i,offset.i,bytes.i)
  avkAddPriorWrite(AnvilVkBufferAddress(handle)+offset,bytes)
EndProcedure

; An image may share its memory with a buffer.
Procedure avkAddPriorImage(img.i)
  If img<1 Or avkImgMemSlot[img]<1 : ProcedureReturn : EndIf
  avkAddPriorWrite(avkHeapBase+avkMemOffset[avkImgMemSlot[img]]+avkImgMemOffset[img],avkImgSize[img])
EndProcedure

; Collect what the commands ahead of `op` write. A command that this list does
; not know may write anything, and so may the host while an event is awaited.
Procedure avkCollectPriorWrites(c.i,op.i)
  Define o.i=avkCbOpHead[c],i.i,buffer.i
  avkPriorWriteCount=0 : avkPriorWritesUnknown=0
  While o And o<>op
    Select avkOpKind[o]
      Case #ANVIL_VK_OP_NONE,#ANVIL_VK_OP_BARRIER,#ANVIL_VK_OP_BUFFER_BARRIER,#ANVIL_VK_OP_MEMORY_BARRIER,#ANVIL_VK_OP_EVENT_SET,#ANVIL_VK_OP_EVENT_RESET
      Case #ANVIL_VK_OP_RESET_QUERIES,#ANVIL_VK_OP_TIMESTAMP,#ANVIL_VK_OP_BEGIN_QUERY,#ANVIL_VK_OP_END_QUERY
        ; Query pools have storage of their own.
      Case #ANVIL_VK_OP_COPY_BUFFER
        avkAddPriorBuffer(avkOpDstBuffer[o],avkOpDstOffset[o],avkOpSourceBytes[o])
      Case #ANVIL_VK_OP_FILL_BUFFER,#ANVIL_VK_OP_UPDATE_BUFFER
        avkAddPriorBuffer(avkOpBuffer[o],avkOpBufferOffset[o],avkOpSourceBytes[o])
      Case #ANVIL_VK_OP_COPY_IMAGE_BUFFER
        avkAddPriorBuffer(avkOpBuffer[o],avkOpBufferOffset[o],(avkOpSourcePitch[o]-1)*avkOpBufferPitch[o]+avkOpSourceBytes[o])
      Case #ANVIL_VK_OP_COPY_QUERIES
        buffer=avkQueryOp[o]\buffer : avkAddPriorBuffer(buffer,0,AnvilVkBufferSize(buffer))
      Case #ANVIL_VK_OP_MIP_TRANSFER,#ANVIL_VK_OP_PACKED_COPY
        If (avkOpKind[o]=#ANVIL_VK_OP_MIP_TRANSFER And avkOpMipTransfer[o]\kind=#ANVIL_VK_MIP_READBACK) Or (avkOpKind[o]=#ANVIL_VK_OP_PACKED_COPY And avkOpPacked[o]\kind=#ANVIL_VK_PACKED_READBACK)
          avkAddPriorBuffer(avkOpBuffer[o],0,AnvilVkBufferSize(avkOpBuffer[o]))
        Else
          avkAddPriorImage(avkRefSlot[avkRefIndex(c,avkOpDstRef[o])])
        EndIf
      Case #ANVIL_VK_OP_CLEAR_COLOR,#ANVIL_VK_OP_CLEAR_DEPTH,#ANVIL_VK_OP_COPY_BUFFER_IMAGE
        avkAddPriorImage(avkRefSlot[avkRefIndex(c,avkOpRef[o])])
      Case #ANVIL_VK_OP_COPY_IMAGE,#ANVIL_VK_OP_BLIT_IMAGE,#ANVIL_VK_OP_RESOLVE_ATTACHMENT
        avkAddPriorImage(avkRefSlot[avkRefIndex(c,avkOpDstRef[o])])
      Case #ANVIL_VK_OP_DRAW_PASS,#ANVIL_VK_OP_RENDER_CLEAR
        ; Passes are closed in order, so an earlier one names its views.
        For i=0 To avkPreparedPass[o]\viewCount-1
          avkAddPriorImage(avkIvImgSlot[avkPreparedPass[o]\views[i]])
        Next
      Default
        avkPriorWritesUnknown=1
    EndSelect
    o=avkOpNext[o]
  Wend
EndProcedure

Procedure.i avkPriorWriteTouches(base.i,bytes.i)
  Define i.i
  If avkPriorWritesUnknown : ProcedureReturn 1 : EndIf
  For i=0 To avkPriorWriteCount-1
    If avkPriorWrite[i]\base<base+bytes And base<avkPriorWrite[i]\base+avkPriorWrite[i]\bytes : ProcedureReturn 1 : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i avkPassIsLate(c.i,op.i)
  Define *record.AvkRecordedRenderPass=@avkRecordedPass[op]
  Define slot.i=*record\drawHead,visited.i,buffer.i,offset.i,seen.i,seenOffset.i
  If avkBatchChecking And avkBatchCheckIndex>0
    ; The command buffers ahead of this one in the batch have not run.
    avkPriorWriteCount=0 : avkPriorWritesUnknown=1
  Else
    avkCollectPriorWrites(c,op)
  EndIf
  If avkPriorWritesUnknown=0 And avkPriorWriteCount=0 : ProcedureReturn 0 : EndIf
  While visited<*record\drawCount And slot>0 And slot<=#ANVIL_VK_MAX_RECORDED_DRAWS
    If avkRecordedDraw[slot]\kind=#ANVIL_VK_RENDER_OP_DRAW
      buffer=avkRecordedDraw[slot]\indirectBuffer
      If buffer
        If avkPriorWriteTouches(AnvilVkBufferAddress(buffer)+avkRecordedDraw[slot]\indirectOffset,SizeOf(VkDrawIndexedIndirectCommand)) : ProcedureReturn 1 : EndIf
      EndIf
      buffer=avkRecordedDraw[slot]\indexBuffer : offset=avkRecordedDraw[slot]\indexOffset
      If buffer And (buffer<>seen Or offset<>seenOffset)
        seen=buffer : seenOffset=offset
        If avkPriorWriteTouches(AnvilVkBufferAddress(buffer)+offset,AnvilVkBufferSize(buffer)-offset) : ProcedureReturn 1 : EndIf
      EndIf
    EndIf
    slot=avkRecordedDraw[slot]\next : visited=visited+1
  Wend
  ProcedureReturn 0
EndProcedure
