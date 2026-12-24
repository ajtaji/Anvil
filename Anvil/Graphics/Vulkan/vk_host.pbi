; Host storage for what an application hands over and may then forget: shader
; words, uniform recipes, buffer updates. One piece of memory; freeing closes the
; gap, so a block has a number, and its address holds only until the next free.
; SPDX-License-Identifier: MIT
#ANVIL_VK_HOST_BYTES = 2097152
#ANVIL_VK_MAX_HOST_BLOCKS = 1024
Global Dim avkHostStore.q[#ANVIL_VK_HOST_BYTES / 8]
Global Dim avkHostAt.l[#ANVIL_VK_MAX_HOST_BLOCKS + 1]
Global Dim avkHostBytes.l[#ANVIL_VK_MAX_HOST_BLOCKS + 1]
Global avkHostUsed.i

Procedure.i avkHostAlloc(bytes.i)
  Define b.i = 1
  bytes = (bytes + 7) & ~7
  If bytes < 8 Or bytes > #ANVIL_VK_HOST_BYTES - avkHostUsed : ProcedureReturn 0 : EndIf
  While b <= #ANVIL_VK_MAX_HOST_BLOCKS And avkHostBytes[b] <> 0 : b = b + 1 : Wend
  If b > #ANVIL_VK_MAX_HOST_BLOCKS : ProcedureReturn 0 : EndIf
  avkHostAt[b] = avkHostUsed : avkHostBytes[b] = bytes : avkHostUsed = avkHostUsed + bytes
  ProcedureReturn b
EndProcedure
Procedure avkHostFree(b.i)
  Define at.i, bytes.i, k.i, base.i = @avkHostStore[0]
  If b < 1 Or b > #ANVIL_VK_MAX_HOST_BLOCKS Or avkHostBytes[b] = 0 : ProcedureReturn : EndIf
  at = avkHostAt[b] : bytes = avkHostBytes[b]
  avkHostUsed = avkHostUsed - bytes : avkHostBytes[b] = 0
  If at = avkHostUsed : ProcedureReturn : EndIf
  For k = base + at To base + avkHostUsed - 8 Step 8 : PokeQ(k, PeekQ(k + bytes)) : Next
  For k = 1 To #ANVIL_VK_MAX_HOST_BLOCKS
    If avkHostBytes[k] And avkHostAt[k] > at : avkHostAt[k] = avkHostAt[k] - bytes : EndIf
  Next
EndProcedure
Procedure.i avkHostAddress(b.i)
  ProcedureReturn @avkHostStore[0] + avkHostAt[b]
EndProcedure
