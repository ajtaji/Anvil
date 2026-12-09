; Packed V3D D24S8 stores stencil in byte 0 and depth in bytes 1..3.
; Vulkan buffer copies use S8 (one byte) or X8_D24 (depth in bytes 0..2).
Declare.i avkV3dCsdInside(addr.i,bytes.i)
Global Dim avkV3dPackedPattern.l[64]

Procedure.i avkV3dPackedRange(base.i,pitch.i,rowBytes.i,height.i)
  If pitch<rowBytes Or pitch>$3FFFFFFFC : ProcedureReturn 0 : EndIf
  ProcedureReturn avkV3dCsdInside(base,(height-1)*pitch+rowBytes)
EndProcedure

Procedure.i avkV3dPackedValidate(*p.AnvilVkBackendPackedCopy)
  Define srcStep.i=4,dstStep.i=4
  If *p\kind<#ANVIL_VK_PACKED_UPLOAD Or *p\kind>#ANVIL_VK_PACKED_CLEAR : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *p\width<1 Or *p\height<1 Or *p\width>avkBackendMaxImageDimension2D() Or *p\height>avkBackendMaxImageDimension2D() : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  Select *p\aspects
    Case #VK_IMAGE_ASPECT_STENCIL_BIT
      If *p\kind=#ANVIL_VK_PACKED_UPLOAD : srcStep=1 : EndIf
      If *p\kind=#ANVIL_VK_PACKED_READBACK : dstStep=1 : EndIf
    Case #VK_IMAGE_ASPECT_DEPTH_BIT
      ; All depth source/destination texels occupy four bytes.
    Case #VK_IMAGE_ASPECT_DEPTH_BIT | #VK_IMAGE_ASPECT_STENCIL_BIT
      If *p\kind<>#ANVIL_VK_PACKED_IMAGE_COPY And *p\kind<>#ANVIL_VK_PACKED_CLEAR : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    Default
      ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndSelect
  If avkV3dPackedRange(*p\destinationBase,*p\destinationPitch,*p\width*dstStep,*p\height)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *p\kind<>#ANVIL_VK_PACKED_CLEAR
    If avkV3dPackedRange(*p\sourceBase,*p\sourcePitch,*p\width*srcStep,*p\height)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkV3dPackedSubmit(*p.AnvilVkBackendPackedCopy)
  Define srcStep.i=4,dstStep.i=4,srcLane.i=0,dstLane.i=0,bytes.i=1
  Define row.i,x.i,source.i,destination.i,n.i,pattern.i,rc.i
  If avkV3dPackedValidate(*p)<>#VK_SUCCESS : ProcedureReturn -1 : EndIf
  If *p\aspects=(#VK_IMAGE_ASPECT_DEPTH_BIT | #VK_IMAGE_ASPECT_STENCIL_BIT)
    If *p\kind=#ANVIL_VK_PACKED_IMAGE_COPY
      ProcedureReturn avkBackendSubmitBufferCopyRows(*p\sourceBase,*p\sourcePitch,*p\destinationBase,*p\destinationPitch,*p\width*4,*p\height)
    EndIf
    pattern=(*p\depth24<<8) | *p\stencil
    If *p\destinationPitch=*p\width*4
      ProcedureReturn avkBackendSubmitBufferFill(*p\destinationBase,*p\destinationPitch * *p\height,pattern)
    EndIf
    For row=0 To *p\height-1
      rc=avkBackendSubmitBufferFill(*p\destinationBase+row * *p\destinationPitch,*p\width*4,pattern)
      If rc<>#ANVIL_VK_JOB_DONE : ProcedureReturn -1 : EndIf
    Next
    ProcedureReturn #ANVIL_VK_JOB_DONE
  EndIf
  If *p\aspects=#VK_IMAGE_ASPECT_DEPTH_BIT
    bytes=3 : srcLane=1 : dstLane=1
    If *p\kind=#ANVIL_VK_PACKED_UPLOAD : srcLane=0 : EndIf
    If *p\kind=#ANVIL_VK_PACKED_READBACK : dstLane=0 : EndIf
  Else
    If *p\kind=#ANVIL_VK_PACKED_UPLOAD : srcStep=1 : EndIf
    If *p\kind=#ANVIL_VK_PACKED_READBACK : dstStep=1 : EndIf
  EndIf
  If *p\kind=#ANVIL_VK_PACKED_CLEAR
    pattern=(*p\depth24<<8) | *p\stencil
    For x=0 To 63 : avkV3dPackedPattern[x]=pattern : Next
  EndIf
  For row=0 To *p\height-1
    destination=*p\destinationBase+row * *p\destinationPitch+dstLane
    If *p\kind=#ANVIL_VK_PACKED_CLEAR
      x=0
      While x<*p\width
        n=*p\width-x : If n>64 : n=64 : EndIf
        rc=avkBackendSubmitBufferCopyRows(@avkV3dPackedPattern[0]+srcLane,4,destination+x*4,4,bytes,n)
        If rc<>#ANVIL_VK_JOB_DONE : ProcedureReturn -1 : EndIf
        x=x+n
      Wend
    Else
      source=*p\sourceBase+row * *p\sourcePitch+srcLane
      rc=avkBackendSubmitBufferCopyRows(source,srcStep,destination,dstStep,bytes,*p\width)
      If rc<>#ANVIL_VK_JOB_DONE : ProcedureReturn -1 : EndIf
    EndIf
  Next
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure
