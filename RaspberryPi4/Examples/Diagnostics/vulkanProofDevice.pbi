; SPDX-License-Identifier: MIT
;
; What the Vulkan proofs ask the Pi 4's driver beside the public calls: how
; many GPU jobs and draws have finished. And where a texel of an optimal image
; is, worked out here from the chip's layout rules and not by the driver.

; Finished GPU jobs: a render pass is one for each layer of its framebuffer.
Procedure.i vkpJobs()
  ProcedureReturn avkBackendJobs()
EndProcedure

; Draws in the render passes that have finished, the driver's own among them.
Procedure.i vkpDraws()
  ProcedureReturn avkV3dDraws
EndProcedure

; The byte offset of a texel of `bytes` bytes in an optimal image of one level,
; `w` by `h` texels. (For four samples give the size in samples, twice as large.)
; A utile is 64 bytes: 4 by 4 texels of 4 bytes, 8 by 4 of 2 bytes. An image one
; utile wide or high is a grid of them. Every other image is made of blocks of 2
; by 2 utiles, 256 bytes: in one column, in two, and above that in groups of
; four columns (UIF). The rows of a UIF image are padded away from sizes whose
; neighboring groups would meet in the same memory bank; when they are a
; multiple of 32 blocks every second group is turned by 16 blocks instead.
Procedure.i vkpTexelAt(bytes.i, w.i, h.i, x.i, y.i)
  Protected tw.i = 8, th.i = 8, bx.i, by.i, rows.i, past.i, inner.i
  If bytes > 1 : th = 4 : EndIf : If bytes > 2 : tw = 4 : EndIf
  If bytes > 4 : th = 2 : EndIf : If bytes > 8 : tw = 2 : EndIf
  inner = ((y % th) * tw + x % tw) * bytes
  If w <= tw Or h <= th : ProcedureReturn ((y / th) * ((w + tw - 1) / tw) + x / tw) * 64 + inner : EndIf
  inner = inner + (((y / th) & 1) * 2 + ((x / tw) & 1)) * 64
  bx = x / (2 * tw) : by = y / (2 * th)
  If w <= 2 * tw : ProcedureReturn by * 256 + inner : EndIf
  If w <= 4 * tw : ProcedureReturn (by * 2 + bx) * 256 + inner : EndIf
  rows = (h + 2 * th - 1) / (2 * th) : past = rows & 31
  If rows >= 32 And past > 0 And past < 6 : rows = rows + 6 - past : EndIf
  If past > 26 : rows = rows + 32 - past : EndIf
  If (rows & 31) = 0 And (bx & 4) : by = by ! 16 : EndIf
  ProcedureReturn ((bx / 4) * 4 * rows + by * 4 + (bx & 3)) * 256 + inner
EndProcedure

; The same for 4 bytes a texel.
Procedure.i vkpTexelOffset(w.i, h.i, x.i, y.i)
  ProcedureReturn vkpTexelAt(4, w, h, x, y)
EndProcedure

; The bits of a whole number from 0 to 2^24 as a 32-bit float.
Procedure.i vkpFloatBits(n.i)
  Protected e.i
  If n < 1 : ProcedureReturn 0 : EndIf
  While (n >> (e + 1)) : e = e + 1 : Wend
  ProcedureReturn ((e + 127) << 23) | ((n << (23 - e)) & $7FFFFF)
EndProcedure
