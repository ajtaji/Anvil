; SPDX-License-Identifier: MIT

; A rectangle can cross any of the proven V3D 4.2 tile modes. In UIF XOR,
; every odd four-block column swaps the two sixteen-block-row halves.
Procedure.i avkV3dColorOffset(*s.AnvilVkColorCopySurface,x.i,y.i)
  Define utileByte.i=((y & 3)*4+(x & 3))*4
  Define blockByte.i=((x & 4)*16)+((y & 4)*32)+utileByte
  Select *s\layout
    Case #V3D_MEMFMT_LINEARTILE
      ProcedureReturn ((x >> 2)+(y >> 2))*64+utileByte
    Case #V3D_MEMFMT_UBLINEAR_1
      ProcedureReturn (y >> 3)*256+blockByte
    Case #V3D_MEMFMT_UBLINEAR_2
      ProcedureReturn (((y >> 3)*2)+(x >> 3))*256+blockByte
    Case #V3D_MEMFMT_UIF_XOR
      If (x & 32) : y=y ! 128 : EndIf
      ProcedureReturn AnvilVkV3dTextureUifOffset(x,y,*s\paddedHeight)
    Case #V3D_MEMFMT_UIF_NO_XOR
      ProcedureReturn AnvilVkV3dTextureUifOffset(x,y,*s\paddedHeight)
  EndSelect
  ProcedureReturn y* *s\pitch+x*4
EndProcedure

Procedure.i avkV3dColorSurfaceValid(*s.AnvilVkColorCopySurface,w.i,h.i)
  If avkV3dCsdInside(*s\base,*s\bytes)=0 Or (*s\base & 3) : ProcedureReturn 0 : EndIf
  If *s\x<0 Or *s\y<0 : ProcedureReturn 0 : EndIf
  If *s\layout=0
    ProcedureReturn Bool(*s\pitch>=(*s\x+w)*4 And (*s\y+h-1)* *s\pitch+(*s\x+w)*4<=*s\bytes)
  EndIf
  If *s\layout<#V3D_MEMFMT_LINEARTILE Or *s\layout>#V3D_MEMFMT_UIF_XOR Or *s\paddedHeight<*s\y+h : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(*s\bytes / (*s\paddedHeight*4)>=*s\x+w)
EndProcedure

Procedure.i avkV3dColorCopyValidate(*p.AnvilVkBackendColorCopy)
  If *p\width<1 Or *p\height<1 Or *p\width>#ANVIL_V3D_TEXTURE_MAX_DIM Or *p\height>#ANVIL_V3D_TEXTURE_MAX_DIM : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkV3dColorSurfaceValid(@*p\destination,*p\width,*p\height)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *p\kind=#ANVIL_VK_MIP_CLEAR : ProcedureReturn #VK_SUCCESS : EndIf
  If avkV3dColorSurfaceValid(@*p\source,*p\width,*p\height)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  Define *src.AnvilVkColorCopySurface=@*p\source, *dst.AnvilVkColorCopySurface=@*p\destination
  If *src\base<*dst\base+*dst\bytes And *dst\base<*src\base+*src\bytes
    If *src\base<>*dst\base Or *src\layout<>*dst\layout Or *src\pitch<>*dst\pitch Or *src\paddedHeight<>*dst\paddedHeight : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *src\x<*dst\x+*p\width And *dst\x<*src\x+*p\width And *src\y<*dst\y+*p\height And *dst\y<*src\y+*p\height : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkV3dColorCopySubmit(*p.AnvilVkBackendColorCopy)
  If avkV3dColorCopyValidate(*p)<>#VK_SUCCESS : ProcedureReturn -1 : EndIf
  If *p\kind=#ANVIL_VK_MIP_CLEAR
    ProcedureReturn avkBackendSubmitBufferFill(*p\destination\base,*p\destination\bytes,*p\color)
  EndIf
  Define *src.AnvilVkColorCopySurface=@*p\source, *dst.AnvilVkColorCopySurface=@*p\destination
  Define x.i,y.i,source.i,destination.i
  V3dCacheRange(*src\base,*src\bytes)
  V3dCacheRange(*dst\base,*dst\bytes)
  For y=0 To *p\height-1
    For x=0 To *p\width-1
      source=*src\base+avkV3dColorOffset(*src,*src\x+x,*src\y+y)
      destination=*dst\base+avkV3dColorOffset(*dst,*dst\x+x,*dst\y+y)
      PokeL(destination,PeekL(source))
    Next
  Next
  V3dCacheRange(*dst\base,*dst\bytes)
  avkV3dJobs=avkV3dJobs+1
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure
