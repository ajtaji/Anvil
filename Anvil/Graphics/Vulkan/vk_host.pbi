; Host storage for what an application hands over and may then forget: shader
; words, uniform recipes, buffer updates. One piece of memory in blocks that stay
; where they are. A block is named by the place of its first byte, in units of 16;
; before it stand its size with bit 0 set while it is used, and the size of the
; block in front of it. The free ones are a list, linked through their own bytes.
; SPDX-License-Identifier: MIT
XIncludeFile "Anvil/Graphics/Vulkan/vk_sizes.pbi"
Global Dim avkHostStore.q[#ANVIL_VK_HOST_BYTES / 8 + 2]
Global avkHostReady.i
Global avkHostFirst.i                       ; the first free block's header + 1, or 0
Global avkHostUsed.i                        ; bytes handed out

Procedure avkHostLink(h.i)
  avkHostStore[h + 2] = avkHostFirst : avkHostStore[h + 3] = 0
  If avkHostFirst : avkHostStore[avkHostFirst + 2] = h + 1 : EndIf
  avkHostFirst = h + 1
EndProcedure
Procedure avkHostUnlink(h.i)
  Define after.i = avkHostStore[h + 2], before.i = avkHostStore[h + 3]
  If after : avkHostStore[after + 2] = before : EndIf
  If before : avkHostStore[before + 1] = after : Else : avkHostFirst = after : EndIf
EndProcedure
; A header's place and its words, all counted in 64-bit words.
Procedure.i avkHostAlloc(bytes.i)
  Define h.i, size.i, need.i
  If bytes < 1 Or bytes > #ANVIL_VK_HOST_BYTES : ProcedureReturn 0 : EndIf
  If avkHostReady = 0
    avkHostReady = 1 : avkHostStore[0] = #ANVIL_VK_HOST_BYTES / 8 * 2 : avkHostStore[1] = 0
    avkHostStore[#ANVIL_VK_HOST_BYTES / 8] = 1 : avkHostStore[#ANVIL_VK_HOST_BYTES / 8 + 1] = #ANVIL_VK_HOST_BYTES / 8 : avkHostLink(0)
  EndIf
  need = (((bytes + 15) >> 4) << 1) + 2 : If need < 4 : need = 4 : EndIf
  h = avkHostFirst - 1
  While h >= 0
    size = avkHostStore[h] >> 1 : If size >= need : Break : EndIf
    h = avkHostStore[h + 2] - 1
  Wend
  If h < 0 : ProcedureReturn 0 : EndIf
  avkHostUnlink(h)
  If size - need >= 4
    avkHostStore[h + need] = (size - need) << 1 : avkHostStore[h + need + 1] = need : avkHostStore[h + size + 1] = size - need : avkHostLink(h + need) : size = need
  EndIf
  avkHostStore[h] = (size << 1) | 1 : avkHostUsed = avkHostUsed + (size - 2) * 8
  ProcedureReturn (h >> 1) + 1
EndProcedure
Procedure avkHostFree(b.i)
  Define h.i = (b - 1) << 1, size.i, n.i
  If b < 1 Or h >= #ANVIL_VK_HOST_BYTES / 8 : ProcedureReturn : EndIf
  If (avkHostStore[h] & 1) = 0 : ProcedureReturn : EndIf
  size = avkHostStore[h] >> 1 : avkHostUsed = avkHostUsed - (size - 2) * 8
  n = h + size : If (avkHostStore[n] & 1) = 0 : avkHostUnlink(n) : size = size + (avkHostStore[n] >> 1) : EndIf
  If h
    n = h - avkHostStore[h + 1] : If (avkHostStore[n] & 1) = 0 : avkHostUnlink(n) : size = size + (avkHostStore[n] >> 1) : h = n : EndIf
  EndIf
  avkHostStore[h] = size << 1 : avkHostStore[h + size + 1] = size : avkHostLink(h)
EndProcedure
Procedure.i avkHostAddress(b.i)
  ProcedureReturn @avkHostStore[0] + b * 16
EndProcedure
