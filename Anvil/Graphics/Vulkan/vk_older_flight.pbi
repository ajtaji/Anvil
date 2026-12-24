; What a running command buffer of the older path (vk_sizes.pbi) holds, and what it
; leaves behind.
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

; The images and argument buffers of a flight are in use while it runs.
Procedure avkIndirectDrawReferences(c.i, delta.i)
  Define slot.i = avkCbDrawHead[c]
  Define b.i
  While slot <> 0
    If avkRecordedDraw[slot]\indirectBuffer <> 0
      b = avkBufSlot(avkRecordedDraw[slot]\indirectBuffer)
      avkBufInFlight[b] = avkBufInFlight[b] + delta
      avkMemInFlight[avkBufMemSlot[b]] = avkMemInFlight[avkBufMemSlot[b]] + delta
    EndIf
    slot = avkRecordedDraw[slot]\next
  Wend
EndProcedure

Procedure avkOlderFlightRefs(c.i, delta.i)
  Define k.i, s.i
  avkIndirectDrawReferences(c, delta)
  For k = 0 To avkCbRefCount[c] - 1
    s = avkRefSlot[avkRefIndex(c, k)]
    If delta > 0 Or avkImgInFlight[s] > 0 : avkImgInFlight[s] = avkImgInFlight[s] + delta : EndIf
    If delta > 0 Or avkMemInFlight[avkImgMemSlot[s]] > 0 : avkMemInFlight[avkImgMemSlot[s]] = avkMemInFlight[avkImgMemSlot[s]] + delta : EndIf
  Next
EndProcedure

; The images are in the layouts the commands left them in.
Procedure avkOlderFlightLayouts(c.i)
  Define k.i, r.i
  For k = 0 To avkCbRefCount[c] - 1
    r = avkRefIndex(c, k)
    If avkRefCur[r] <> #ANVIL_VK_LAYOUT_UNKNOWN : avkImgLayout[avkSubresourceIndex(avkRefSlot[r],avkRefLayer[r],avkRefMip[r])] = avkRefCur[r] : EndIf
  Next
EndProcedure

CompilerEndIf
