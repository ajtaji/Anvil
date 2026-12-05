; Timestamp rows live in the backend heap so DMA and host reads share the same results.
#ANVIL_VK_MAX_QUERY_POOLS = 32
Global Dim avkQueryMemory.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
Global Dim avkQueryOwner.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
Global Dim avkQueryCount.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
Global Dim avkQueryGeneration.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
Global Dim avkQueryPending.i[#ANVIL_VK_MAX_QUERY_POOLS+1]

Procedure.i avkQuerySlot(pool.i,d.i)
  Define s.i=avkTokenShape(pool,#ANVIL_VK_TYPE_QUERY_POOL,#ANVIL_VK_MAX_QUERY_POOLS)
  If d=0 Or s=0 Or avkQueryOwner[s]<>d Or avkQueryGeneration[s]<>avkTokenGen(pool) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkDeviceHasQueryPools(d.i)
  Define s.i
  For s=1 To #ANVIL_VK_MAX_QUERY_POOLS
    If avkQueryOwner[s]=d : ProcedureReturn 1 : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i avkIsQueryOp(kind.i)
  ProcedureReturn Bool(kind>=#ANVIL_VK_OP_RESET_QUERIES And kind<=#ANVIL_VK_OP_COPY_QUERIES)
EndProcedure

Procedure.i avkQueryRange(s.i,first.i,count.i)
  ProcedureReturn Bool(s>0 And first>=0 And first<avkQueryCount[s] And count>=0 And count<=avkQueryCount[s]-first)
EndProcedure

Procedure.i avkQueryWidth(flags.i)
  If flags & #VK_QUERY_RESULT_64_BIT : ProcedureReturn 8 : EndIf
  ProcedureReturn 4
EndProcedure

Procedure.i avkQuerySpan(count.i,stride.i,flags.i)
  Define width.i=avkQueryWidth(flags), row.i=width
  If flags & (~7) Or count<1 : ProcedureReturn 0 : EndIf
  If flags & #VK_QUERY_RESULT_WITH_AVAILABILITY_BIT : row=row+width : EndIf
  If count>1
    If stride<=0 Or stride % width Or stride>($7FFFFFFFFFFFFFFF-row)/(count-1) : ProcedureReturn 0 : EndIf
  EndIf
  ProcedureReturn (count-1)*stride+row
EndProcedure

Procedure.i avkQueryRefs(op.i,d.i,delta.i)
  Define *q.AnvilVkQueryCommand=@avkQueryOp[op]
  Define s.i=avkQuerySlot(*q\pool,d), b.i, bytes.i
  If avkQueryRange(s,*q\first,*q\count)=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkOpKind[op]=#ANVIL_VK_OP_COPY_QUERIES
    bytes=avkQuerySpan(*q\count,*q\stride,*q\flags)
    b=avkBufSlot(*q\buffer)
    If b=0 Or bytes=0 Or avkTransferBufferResolve(*q\buffer,d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,*q\offset,bytes,0)=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    avkBufInFlight[b]=avkBufInFlight[b]+delta
    avkMemInFlight[avkBufMemSlot[b]]=avkMemInFlight[avkBufMemSlot[b]]+delta
  EndIf
  avkQueryPending[s]=avkQueryPending[s]+delta
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkRecordQuery(commandBuffer.i,kind.i,pool.i,first.i,count.i,buffer.i,offset.i,stride.i,flags.i)
  Define c.i=avkCmdSlot(commandBuffer), d.i, s.i, op.i
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"Query command requires a live command buffer.") : ProcedureReturn : EndIf
  d=avkPoolDev[avkCmdPool[c]] : s=avkQuerySlot(pool,d)
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING Or (avkCbRpActive[c] And kind<>#ANVIL_VK_OP_TIMESTAMP)
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Query command is outside its recording scope.") : ProcedureReturn
  EndIf
  If avkQueryRange(s,first,count)=0
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Query range exceeds the live pool.") : ProcedureReturn
  EndIf
  If count=0 : ProcedureReturn : EndIf
  If kind=#ANVIL_VK_OP_COPY_QUERIES
    Define bytes.i=avkQuerySpan(count,stride,flags)
    If bytes=0 Or offset<0 Or offset % avkQueryWidth(flags) Or avkTransferBufferResolve(buffer,d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,offset,bytes,0)=0
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Query result copy requires a bound and aligned destination range.") : ProcedureReturn
    EndIf
  EndIf
  op=avkOpAppend(c,kind)
  If op=0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The command pool cannot retain this query command.") : ProcedureReturn : EndIf
  avkQueryOp[op]\pool=pool : avkQueryOp[op]\first=first : avkQueryOp[op]\count=count
  avkQueryOp[op]\buffer=buffer : avkQueryOp[op]\offset=offset : avkQueryOp[op]\stride=stride : avkQueryOp[op]\flags=flags
  avkQueryOp[op]\inPass=Bool(avkCbRpActive[c])
EndProcedure

; The Pi completes a whole render pass at one backend boundary. Sample any
; timestamps requested inside the pass after that job has actually completed.
Procedure avkPlacePassTimestamps(c.i)
  Define pass.i=avkCbOpTail[c], op.i=avkCbOpHead[c], previous.i, following.i
  While op And op<>pass
    following=avkOpNext[op]
    If avkOpKind[op]=#ANVIL_VK_OP_TIMESTAMP And avkQueryOp[op]\inPass
      If previous : avkOpNext[previous]=following : Else : avkCbOpHead[c]=following : EndIf
      avkOpNext[avkCbOpTail[c]]=op : avkCbOpTail[c]=op : avkOpNext[op]=0
      avkQueryOp[op]\inPass=0
    Else
      previous=op
    EndIf
    op=following
  Wend
EndProcedure

Procedure.i avkExecuteQuery(op.i,d.i)
  Define *q.AnvilVkQueryCommand=@avkQueryOp[op]
  Define s.i=avkQuerySlot(*q\pool,d), row.i, i.i, destination.i, width.i, bytes.i
  If s=0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  row=avkInternalBase(avkQueryMemory[s])+16* *q\first
  Select avkOpKind[op]
    Case #ANVIL_VK_OP_TIMESTAMP
      PokeI(row,avkBackendTicksUs() & $FFFFFFFFFFFF) : PokeI(row+8,1)
    Case #ANVIL_VK_OP_RESET_QUERIES
      For i=0 To *q\count-1 : PokeI(row+i*16+8,0) : Next
    Case #ANVIL_VK_OP_COPY_QUERIES
      width=avkQueryWidth(*q\flags) : bytes=avkQuerySpan(*q\count,*q\stride,*q\flags)
      If avkTransferBufferResolve(*q\buffer,d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,*q\offset,bytes,@destination)=0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
      If *q\flags & #VK_QUERY_RESULT_WAIT_BIT
        For i=0 To *q\count-1
          If PeekI(row+i*16+8)=0 : ProcedureReturn #VK_NOT_READY : EndIf
        Next
      EndIf
      For i=0 To *q\count-1
        If PeekI(row+8)
          avkFlightBackendAttempted=1
          If avkBackendSubmitBufferCopy(row,destination,width)<>#ANVIL_VK_JOB_DONE : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
        EndIf
        If *q\flags & #VK_QUERY_RESULT_WITH_AVAILABILITY_BIT
          avkFlightBackendAttempted=1
          If avkBackendSubmitBufferCopy(row+8,destination+width,width)<>#ANVIL_VK_JOB_DONE : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
        EndIf
        row=row+16 : destination=destination+ *q\stride
      Next
  EndSelect
  ProcedureReturn #VK_SUCCESS
EndProcedure
