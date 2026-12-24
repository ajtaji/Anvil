; Run one checked buffer copy, fill or update. The queue owns the resources until completion.
Procedure.i avkFlightTransfer(c.i,d.i,o.i)
  Define job.i, sourceBase.i, destinationBase.i
  If avkOpKind[o] = #ANVIL_VK_OP_COPY_BUFFER
    sourceBase = AnvilVkBufferAddress(avkOpBuffer[o]) + avkOpBufferOffset[o]
    destinationBase = AnvilVkBufferAddress(avkOpDstBuffer[o]) + avkOpDstOffset[o]
    job = avkBackendSubmitBufferCopy(sourceBase, destinationBase, avkOpSourceBytes[o])
    If job <> #ANVIL_VK_JOB_DONE
      avkFlightBackendAttempted = 1
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the backend failed to complete an ordered vkCmdCopyBuffer transfer (VkResult -4, VK_ERROR_DEVICE_LOST); the flight may remain quarantined until completion is proven.")
    EndIf
  ElseIf avkOpKind[o] = #ANVIL_VK_OP_FILL_BUFFER
    destinationBase = AnvilVkBufferAddress(avkOpBuffer[o]) + avkOpBufferOffset[o]
    job = avkBackendSubmitBufferFill(destinationBase, avkOpSourceBytes[o], avkOpColor[o])
    If job <> #ANVIL_VK_JOB_DONE
      avkFlightBackendAttempted = 1
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the backend failed to complete an ordered vkCmdFillBuffer transfer (VkResult -4, VK_ERROR_DEVICE_LOST); the flight may remain quarantined until completion is proven.")
    EndIf
  ElseIf avkOpKind[o] = #ANVIL_VK_OP_UPDATE_BUFFER
    destinationBase = AnvilVkBufferAddress(avkOpBuffer[o]) + avkOpBufferOffset[o]
    job = avkBackendSubmitBufferCopy(avkHostAddress(avkOpUpdate[o]), destinationBase, avkOpSourceBytes[o])
    If job <> #ANVIL_VK_JOB_DONE
      avkFlightBackendAttempted = 1
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "the backend failed to complete an ordered vkCmdUpdateBuffer transfer (VkResult -4, VK_ERROR_DEVICE_LOST); the flight may remain quarantined until completion is proven.")
    EndIf
  Else
    CompilerIf #ANVIL_VK_GENERAL = 0
      ProcedureReturn avkOlderTransfer(c,d,o)
    CompilerEndIf
  EndIf
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure
