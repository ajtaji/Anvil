; Host storage for what an application hands over and may then forget: shader
; words, uniform recipes, buffer updates. One piece of memory in blocks that stay
; where they are. A block is named by the place of its first byte, in units of 16;
; before it stand its size with bit 0 set while it is used, and the size of the
; block in front of it. The free ones are a list, linked through their own bytes.
; The piece is the driver's own unless a program gives it a larger one, which has
; to come before the first object: a program with thousands of pipelines needs that.
; SPDX-License-Identifier: MIT
XIncludeFile "Anvil/Graphics/Vulkan/vk_sizes.pbi"
Global Dim avkHostStore.q[#ANVIL_VK_HOST_BYTES / 8 + 2]
Global avkHostReady.i
Global avkHostBase.i                        ; that piece, or one the program gave
Global avkHostBytes.i
Global avkHostFirst.i                       ; the first free block's header + 1, or 0
Global avkHostUsed.i                        ; bytes handed out

Procedure avkHostLink(h.i)
  PokeI(avkHostBase + (h + 2) * 8, avkHostFirst) : PokeI(avkHostBase + (h + 3) * 8, 0)
  If avkHostFirst : PokeI(avkHostBase + (avkHostFirst + 2) * 8, h + 1) : EndIf
  avkHostFirst = h + 1
EndProcedure
Procedure avkHostUnlink(h.i)
  Define after.i = PeekI(avkHostBase + (h + 2) * 8), before.i = PeekI(avkHostBase + (h + 3) * 8)
  If after : PokeI(avkHostBase + (after + 2) * 8, before) : EndIf
  If before : PokeI(avkHostBase + (before + 1) * 8, after) : Else : avkHostFirst = after : EndIf
EndProcedure
; The piece, laid out as one free block when it is first asked for. What it can hold.
Procedure.i avkHostRoom()
  Define words.i
  If avkHostReady = 0
    If avkHostBase = 0 : avkHostBase = @avkHostStore[0] : avkHostBytes = #ANVIL_VK_HOST_BYTES : EndIf
    avkHostReady = 1 : words = avkHostBytes / 8
    PokeI(avkHostBase, words * 2) : PokeI(avkHostBase + 8, 0)
    PokeI(avkHostBase + words * 8, 1) : PokeI(avkHostBase + words * 8 + 8, words) : avkHostLink(0)
  EndIf
  ProcedureReturn avkHostBytes
EndProcedure
; The program's own piece for it: the address on 16 bytes, at least as large as the
; driver's, and never used for anything else. 1, or 0 when it is too late or no such piece.
Procedure.i AnvilVkHostMemory(address.i, bytes.i)
  If avkHostReady Or address <= 0 Or (address & 15) Or bytes < #ANVIL_VK_HOST_BYTES : ProcedureReturn 0 : EndIf
  avkHostBase = address : avkHostBytes = (bytes & ~15) - 16
  ProcedureReturn 1
EndProcedure
; A header's place and its words, all counted in 64-bit words.
Procedure.i avkHostAlloc(bytes.i)
  Define h.i, size.i, need.i
  If bytes < 1 Or bytes > avkHostRoom() : ProcedureReturn 0 : EndIf
  need = (((bytes + 15) >> 4) << 1) + 2 : If need < 4 : need = 4 : EndIf
  h = avkHostFirst - 1
  While h >= 0
    size = PeekI(avkHostBase + h * 8) >> 1 : If size >= need : Break : EndIf
    h = PeekI(avkHostBase + (h + 2) * 8) - 1
  Wend
  If h < 0 : ProcedureReturn 0 : EndIf
  avkHostUnlink(h)
  If size - need >= 4
    PokeI(avkHostBase + (h + need) * 8, (size - need) << 1) : PokeI(avkHostBase + (h + need + 1) * 8, need) : PokeI(avkHostBase + (h + size + 1) * 8, size - need) : avkHostLink(h + need) : size = need
  EndIf
  PokeI(avkHostBase + h * 8, (size << 1) | 1) : avkHostUsed = avkHostUsed + (size - 2) * 8
  ProcedureReturn (h >> 1) + 1
EndProcedure
Procedure avkHostFree(b.i)
  Define h.i = (b - 1) << 1, size.i, n.i
  If b < 1 Or avkHostReady = 0 Or h >= avkHostBytes / 8 : ProcedureReturn : EndIf
  If (PeekI(avkHostBase + h * 8) & 1) = 0 : ProcedureReturn : EndIf
  size = PeekI(avkHostBase + h * 8) >> 1 : avkHostUsed = avkHostUsed - (size - 2) * 8
  n = h + size : If (PeekI(avkHostBase + n * 8) & 1) = 0 : avkHostUnlink(n) : size = size + (PeekI(avkHostBase + n * 8) >> 1) : EndIf
  If h
    n = h - PeekI(avkHostBase + (h + 1) * 8) : If (PeekI(avkHostBase + n * 8) & 1) = 0 : avkHostUnlink(n) : size = size + (PeekI(avkHostBase + n * 8) >> 1) : h = n : EndIf
  EndIf
  PokeI(avkHostBase + h * 8, size << 1) : PokeI(avkHostBase + (h + size + 1) * 8, size) : avkHostLink(h)
EndProcedure
Procedure.i avkHostAddress(b.i)
  ProcedureReturn avkHostBase + b * 16
EndProcedure
