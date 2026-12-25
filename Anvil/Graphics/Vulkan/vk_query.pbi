; Result and availability rows live in the backend heap for DMA and host reads.
Global Dim avkQueryMemory.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
Global Dim avkQueryType.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
Global Dim avkQueryCounters.i[#ANVIL_VK_MAX_QUERY_POOLS+1]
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
  ProcedureReturn Bool(kind>=#ANVIL_VK_OP_RESET_QUERIES And kind<=#ANVIL_VK_OP_END_QUERY)
EndProcedure

Procedure.i avkQueryRange(s.i,first.i,count.i)
  ProcedureReturn Bool(s>0 And first>=0 And first<avkQueryCount[s] And count>=0 And count<=avkQueryCount[s]-first)
EndProcedure

; V3D 4.2 places sixteen 32-bit sample counters at the start of each 1 KiB group.
Procedure.i avkQueryCounterAddress(s.i,index.i)
  ProcedureReturn avkQueryCounters[s]+(index/16)*1024+(index % 16)*4
EndProcedure

Procedure.i avkQueryWidth(flags.i)
  If flags & #VK_QUERY_RESULT_64_BIT : ProcedureReturn 8 : EndIf
  ProcedureReturn 4
EndProcedure

Procedure.i avkQuerySpan(s.i,count.i,stride.i,flags.i)
  Define width.i=avkQueryWidth(flags), row.i=width
  If flags & (~15) Or (avkQueryType[s]=#VK_QUERY_TYPE_TIMESTAMP And (flags & #VK_QUERY_RESULT_PARTIAL_BIT)) Or count<1 : ProcedureReturn 0 : EndIf
  If flags & #VK_QUERY_RESULT_WITH_AVAILABILITY_BIT : row=row+width : EndIf
  If count>1
    If stride<row Or stride % width Or stride>($7FFFFFFFFFFFFFFF-row)/(count-1) : ProcedureReturn 0 : EndIf
  EndIf
  ProcedureReturn (count-1)*stride+row
EndProcedure

Procedure.i avkQueryRefs(op.i,d.i,delta.i)
  Define *q.AnvilVkQueryCommand=@avkQueryOp[op]
  Define s.i=avkQuerySlot(*q\pool,d), b.i, bytes.i
  If avkQueryRange(s,*q\first,*q\count)=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkOpKind[op]=#ANVIL_VK_OP_COPY_QUERIES
    bytes=avkQuerySpan(s,*q\count,*q\stride,*q\flags)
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
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING Or (avkCbRpActive[c] And (kind=#ANVIL_VK_OP_RESET_QUERIES Or kind=#ANVIL_VK_OP_COPY_QUERIES))
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Query command is outside its recording scope.") : ProcedureReturn
  EndIf
  If avkQueryRange(s,first,count)=0
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Query range exceeds the live pool.") : ProcedureReturn
  EndIf
  Select kind
    Case #ANVIL_VK_OP_TIMESTAMP
      If avkQueryType[s]<>#VK_QUERY_TYPE_TIMESTAMP : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"A timestamp needs a timestamp pool.") : ProcedureReturn : EndIf
    Case #ANVIL_VK_OP_BEGIN_QUERY
      If avkQueryType[s]<>#VK_QUERY_TYPE_OCCLUSION Or avkCbQueryPool[c] Or (flags And (flags<>#VK_QUERY_CONTROL_PRECISE_BIT Or #ANVIL_VK_GENERAL = 0))
        avkCbFail(c,#ANVIL_VK_ERR_STATE,"Begin an inactive occlusion query with supported control flags.") : ProcedureReturn
      EndIf
    Case #ANVIL_VK_OP_END_QUERY
      If pool<>avkCbQueryPool[c] Or first<>avkCbQueryIndex[c] Or avkCbQueryInPass[c]<>avkCbRpActive[c]
        avkCbFail(c,#ANVIL_VK_ERR_STATE,"End the same occlusion query in its original render scope.") : ProcedureReturn
      EndIf
  EndSelect
  If count=0 : ProcedureReturn : EndIf
  If kind=#ANVIL_VK_OP_COPY_QUERIES
    Define bytes.i=avkQuerySpan(s,count,stride,flags)
    If bytes=0 Or offset<0 Or offset % avkQueryWidth(flags) Or avkTransferBufferResolve(buffer,d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,offset,bytes,0)=0
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Query result copy requires a bound and aligned destination range.") : ProcedureReturn
    EndIf
  EndIf
  op=avkOpAppend(c,kind)
  If op=0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The command pool cannot retain this query command.") : ProcedureReturn : EndIf
  avkQueryOp[op]\pool=pool : avkQueryOp[op]\first=first : avkQueryOp[op]\count=count
  avkQueryOp[op]\buffer=buffer : avkQueryOp[op]\offset=offset : avkQueryOp[op]\stride=stride : avkQueryOp[op]\flags=flags
  avkQueryOp[op]\inPass=Bool(avkCbRpActive[c])
  If kind=#ANVIL_VK_OP_BEGIN_QUERY
    avkCbQueryPool[c]=pool : avkCbQueryIndex[c]=first : avkCbQueryInPass[c]=avkCbRpActive[c]
  ElseIf kind=#ANVIL_VK_OP_END_QUERY
    avkCbQueryPool[c]=0 : avkCbQueryIndex[c]=0 : avkCbQueryInPass[c]=0
  EndIf
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; The backend completes the pass as one job. Publish in-pass query results
  ; in recording order after that job has completed.
  Procedure avkPlacePassQueryResults(c.i)
    Define pass.i=avkCbOpTail[c], op.i=avkCbOpHead[c], previous.i, following.i
    While op And op<>pass
      following=avkOpNext[op]
      If (avkOpKind[op]=#ANVIL_VK_OP_TIMESTAMP Or avkOpKind[op]=#ANVIL_VK_OP_END_QUERY) And avkQueryOp[op]\inPass
        If previous : avkOpNext[previous]=following : Else : avkCbOpHead[c]=following : EndIf
        avkOpNext[avkCbOpTail[c]]=op : avkCbOpTail[c]=op : avkOpNext[op]=0
        avkQueryOp[op]\inPass=0
      Else
        previous=op
      EndIf
      op=following
    Wend
  EndProcedure
CompilerEndIf

; Begin a query inside a render pass; one of several views counts in a query of its
; own, place behind the first.
Global avkFlightQuery.i                       ; the operation that began a query around whole render passes
Procedure.i avkBeginCounter(op.i,d.i,place.i)
  Define *q.AnvilVkQueryCommand=@avkQueryOp[op], s.i=avkQuerySlot(*q\pool,d), row.i
  If s=0 Or *q\first+place>=avkQueryCount[s] : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  row=avkInternalBase(avkQueryMemory[s])+16*(*q\first+place)
  avkFlightBackendAttempted=1
  If avkBackendSubmitBufferCopy(row,avkQueryCounterAddress(s,*q\first+place),4)<>#ANVIL_VK_JOB_DONE : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkExecuteQuery(op.i,d.i)
  Define *q.AnvilVkQueryCommand=@avkQueryOp[op]
  Define s.i=avkQuerySlot(*q\pool,d), row.i, i.i, destination.i, width.i, bytes.i
  If s=0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  row=avkInternalBase(avkQueryMemory[s])+16* *q\first
  Select avkOpKind[op]
    Case #ANVIL_VK_OP_TIMESTAMP
      ; One for each view of a pass, like the queries that count.
      If *q\first+*q\count>avkQueryCount[s] : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
      For i=0 To *q\count-1 : PokeI(row+i*16,avkBackendTicksUs() & $FFFFFFFFFFFF) : PokeI(row+i*16+8,1) : Next
    Case #ANVIL_VK_OP_RESET_QUERIES
      For i=0 To *q\count-1 : PokeI(row+i*16,0) : PokeI(row+i*16+8,0) : Next
    Case #ANVIL_VK_OP_BEGIN_QUERY
      ; Inside a general render pass its job has begun the query already.
      If *q\inPass And op = avkFlightNextOp And #ANVIL_VK_GENERAL = 1 : ProcedureReturn #VK_SUCCESS : EndIf
      ; The reset row is zero. DMA owns cache maintenance for the counter line.
      avkFlightBackendAttempted=1
      If avkBackendSubmitBufferCopy(row,avkQueryCounterAddress(s,*q\first),4)<>#ANVIL_VK_JOB_DONE : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
      avkFlightQuery=op
    Case #ANVIL_VK_OP_END_QUERY
      ; One for each view of a pass.
      avkFlightBackendAttempted=1 : avkFlightQuery=0
      For i=0 To *q\count-1
        If avkBackendSubmitBufferCopy(avkQueryCounterAddress(s,*q\first+i),row+i*16,4)<>#ANVIL_VK_JOB_DONE : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
        PokeI(row+i*16+8,1)
      Next
    Case #ANVIL_VK_OP_COPY_QUERIES
      width=avkQueryWidth(*q\flags) : bytes=avkQuerySpan(s,*q\count,*q\stride,*q\flags)
      If avkTransferBufferResolve(*q\buffer,d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,*q\offset,bytes,@destination)=0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
      If *q\flags & #VK_QUERY_RESULT_WAIT_BIT
        For i=0 To *q\count-1
          If PeekI(row+i*16+8)=0 : ProcedureReturn #VK_NOT_READY : EndIf
        Next
      EndIf
      For i=0 To *q\count-1
        If PeekI(row+8) Or (*q\flags & #VK_QUERY_RESULT_PARTIAL_BIT)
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
