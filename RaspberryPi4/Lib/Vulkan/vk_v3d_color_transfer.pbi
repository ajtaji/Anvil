; SPDX-License-Identifier: MIT

; A rectangle can cross any of the proven V3D 4.2 tile modes. In UIF XOR,
; every odd four-block column swaps the two sixteen-block-row halves.
Procedure.i avkV3dColorOffset(*s.AnvilVkColorCopySurface,x.i,y.i,blockBytes.i)
  If *s\layout=0 : ProcedureReturn y* *s\pitch+x*blockBytes : EndIf
  Define utileW.i=avkV3dUtileWidth(blockBytes),utileH.i=avkV3dUtileHeight(blockBytes)
  Define utileByte.i=((y % utileH)*utileW+(x % utileW))*blockBytes
  If *s\layout=#V3D_MEMFMT_LINEARTILE
    ProcedureReturn (x/utileW+y/utileH)*64+utileByte
  EndIf
  Define bx.i=x/(2*utileW),by.i=y/(2*utileH)
  Define blockByte.i=((x/utileW)%2)*64+((y/utileH)%2)*128+utileByte
  Select *s\layout
    Case #V3D_MEMFMT_UBLINEAR_1
      ProcedureReturn by*256+blockByte
    Case #V3D_MEMFMT_UBLINEAR_2
      ProcedureReturn (by*2+bx)*256+blockByte
  EndSelect
  If *s\layout=#V3D_MEMFMT_UIF_XOR And (bx & 4) : by=by ! 16 : EndIf
  ProcedureReturn ((bx/4)*(*s\paddedHeight/(2*utileH))*4+by*4+bx%4)*256+blockByte
EndProcedure

Procedure.i avkV3dColorSurfaceValid(*s.AnvilVkColorCopySurface,w.i,h.i,blockBytes.i)
  If avkV3dCsdInside(*s\base,*s\bytes)=0 Or (*s\base & (blockBytes-1)) : ProcedureReturn 0 : EndIf
  If *s\x<0 Or *s\y<0 : ProcedureReturn 0 : EndIf
  If *s\layout=0
    ProcedureReturn Bool(*s\pitch>=(*s\x+w)*blockBytes And (*s\y+h-1)* *s\pitch+(*s\x+w)*blockBytes<=*s\bytes)
  EndIf
  If *s\layout<#V3D_MEMFMT_LINEARTILE Or *s\layout>#V3D_MEMFMT_UIF_XOR Or *s\paddedHeight<*s\y+h : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(*s\bytes / (*s\paddedHeight*blockBytes)>=*s\x+w)
EndProcedure

Procedure.i avkV3dColorCopyValidate(*p.AnvilVkBackendColorCopy)
  Define blockBytes.i=*p\blockBytes
  If blockBytes<>1 And blockBytes<>2 And blockBytes<>4 And blockBytes<>8 And blockBytes<>16 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *p\width<1 Or *p\height<1 Or *p\width>#ANVIL_V3D_RENDER_STORAGE_MAX_DIM Or *p\height>#ANVIL_V3D_RENDER_STORAGE_MAX_DIM : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkV3dColorSurfaceValid(@*p\destination,*p\width,*p\height,blockBytes)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *p\kind=#ANVIL_VK_MIP_CLEAR : ProcedureReturn #VK_SUCCESS : EndIf
  If avkV3dColorSurfaceValid(@*p\source,*p\width,*p\height,blockBytes)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  Define *src.AnvilVkColorCopySurface=@*p\source, *dst.AnvilVkColorCopySurface=@*p\destination
  If *src\base<*dst\base+*dst\bytes And *dst\base<*src\base+*src\bytes
    If *src\base<>*dst\base Or *src\layout<>*dst\layout Or *src\pitch<>*dst\pitch Or *src\paddedHeight<>*dst\paddedHeight : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *src\x<*dst\x+*p\width And *dst\x<*src\x+*p\width And *src\y<*dst\y+*p\height And *dst\y<*src\y+*p\height : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Fill native storage with sixteen bytes of repeated texels. The fill engine
; repeats one word, so wider texels are written here.
Procedure.i avkV3dFillTexels(base.i,bytes.i,*pattern)
  Define low.q=PeekQ(*pattern),high.q=PeekQ(*pattern+8),i.i
  If low=high And (low & $FFFFFFFF)=((low>>32) & $FFFFFFFF)
    ProcedureReturn avkBackendSubmitBufferFill(base,bytes,avkU32(*pattern))
  EndIf
  V3dCacheRange(base,bytes)
  For i=0 To bytes-16 Step 16
    PokeQ(base+i,low) : PokeQ(base+i+8,high)
  Next
  V3dCacheRange(base,bytes)
  avkV3dJobs=avkV3dJobs+1
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure

Procedure.i avkV3dColorCopySubmit(*p.AnvilVkBackendColorCopy)
  If avkV3dColorCopyValidate(*p)<>#VK_SUCCESS : ProcedureReturn -1 : EndIf
  If *p\kind=#ANVIL_VK_MIP_CLEAR
    ProcedureReturn avkV3dFillTexels(*p\destination\base,*p\destination\bytes,@*p\pattern[0])
  EndIf
  Define *src.AnvilVkColorCopySurface=@*p\source, *dst.AnvilVkColorCopySurface=@*p\destination
  Define x.i,y.i,source.i,destination.i,word.i,blockBytes.i=*p\blockBytes
  V3dCacheRange(*src\base,*src\bytes)
  V3dCacheRange(*dst\base,*dst\bytes)
  For y=0 To *p\height-1
    For x=0 To *p\width-1
      source=*src\base+avkV3dColorOffset(*src,*src\x+x,*src\y+y,blockBytes)
      destination=*dst\base+avkV3dColorOffset(*dst,*dst\x+x,*dst\y+y,blockBytes)
      Select blockBytes
        Case 1
          PokeA(destination,PeekA(source))
        Case 2
          PokeU(destination,PeekU(source))
        Default
          For word=0 To blockBytes-4 Step 4
            PokeL(destination+word,PeekL(source+word))
          Next
      EndSelect
    Next
  Next
  V3dCacheRange(*dst\base,*dst\bytes)
  avkV3dJobs=avkV3dJobs+1
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure
