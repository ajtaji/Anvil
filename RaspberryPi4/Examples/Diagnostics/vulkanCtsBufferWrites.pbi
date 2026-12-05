; The command must see the entire host payload at recording time. Assemble
; one serialized update, then hand it to the ordinary Vulkan recorder.
Global Dim cqUpdatePayload.l[#ANVIL_VK_MAX_UPDATE_BYTES / 4]
Global cqUpdateNext.i, cqUpdateSize.i, cqUpdateCommand.i, cqUpdateBuffer.i, cqUpdateOffset.i
Global cqBufferFills.i, cqBufferUpdates.i, cqBufferUpdateBytes.i

Procedure.i cqBufferWriteRequest(op.i, token.i, req.i, reply.i)
  Protected data.i = req + 40, out.i = reply + 16
  Protected total.i = PeekL(req + 12) & $FFFFFFFF, pos.i = PeekL(req + 16) & $FFFFFFFF
  Protected bytes.i = PeekL(req + 20) & $FFFFFFFF, slot.i, i.i
  Protected buffer.i = PeekI(data), offset.i = PeekQ(data + 8)
  If cqDevice = 0 : ProcedureReturn -1 : EndIf
  PokeL(reply + 8, #VK_SUCCESS) : PokeL(reply + 12, 0)
  If op = 89
    If token <> cqDevice : ProcedureReturn -1 : EndIf
    PokeL(out, cqBufferFills) : PokeL(out + 4, cqBufferUpdates)
    PokeL(out + 8, cqBufferUpdateBytes) : PokeL(out + 12, hwVkDmaOps)
    PokeL(out + 16, cqBufferCopies) : PokeL(out + 20, cqBufferRegions)
    ProcedureReturn 40
  EndIf
  slot = avkCmdSlot(token)
  If slot = 0 Or avkPoolDev[avkCmdPool[slot]] <> avkDevSlot(cqDevice) : ProcedureReturn -1 : EndIf
  If op = 87
    If total <> 4 : ProcedureReturn -1 : EndIf
    vkCmdFillBuffer(token, buffer, offset, PeekQ(data + 16), PeekL(data + 24))
    cqBufferFills = cqBufferFills + 1
    ProcedureReturn 16
  EndIf
  If total = 0 Or total > #ANVIL_VK_MAX_UPDATE_BYTES Or (total & 3) Or pos <> cqUpdateNext Or pos >= total
    ProcedureReturn -1
  EndIf
  If bytes = 0 Or (bytes & 3) Or bytes > #CQ_REQUEST_BYTES - 56 Or bytes > total - pos : ProcedureReturn -1 : EndIf
  If pos = 0
    cqUpdateSize = total : cqUpdateCommand = token : cqUpdateBuffer = buffer : cqUpdateOffset = offset
  ElseIf total <> cqUpdateSize Or token <> cqUpdateCommand Or buffer <> cqUpdateBuffer Or offset <> cqUpdateOffset
    ProcedureReturn -1
  EndIf
  For i = 0 To bytes - 4 Step 4
    PokeL(@cqUpdatePayload[0] + pos + i, PeekL(data + 16 + i))
  Next
  cqUpdateNext = pos + bytes
  If cqUpdateNext = total
    vkCmdUpdateBuffer(token, buffer, offset, total, @cqUpdatePayload[0])
    cqUpdateNext = 0
    cqBufferUpdates = cqBufferUpdates + 1 : cqBufferUpdateBytes = cqBufferUpdateBytes + total
  EndIf
  ProcedureReturn 16
EndProcedure
