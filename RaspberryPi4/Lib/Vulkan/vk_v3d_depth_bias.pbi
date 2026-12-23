; V3D 4.2 depth offset units are based on a 24-bit buffer. D16 uses
; 256 hardware units per Vulkan unit. This scales binary32 without an FPU.
Procedure.i avkV3dD16BiasUnits(bits.i)
  Define sign.i=bits & $80000000, exponent.i=(bits>>23) & 255, mantissa.i=bits & $7FFFFF
  If exponent=255 : ProcedureReturn bits & $FFFFFFFF : EndIf
  If exponent=0
    mantissa=mantissa<<8
    If mantissa<$800000 : ProcedureReturn sign | mantissa : EndIf
    exponent=1
    While mantissa>=$1000000 : mantissa=mantissa>>1 : exponent=exponent+1 : Wend
    ProcedureReturn sign | (exponent<<23) | (mantissa & $7FFFFF)
  EndIf
  If exponent>=247 : ProcedureReturn sign | $7F800000 : EndIf
  ProcedureReturn sign | ((exponent+8)<<23) | mantissa
EndProcedure

; Does the hardware add the bias? A program that maps the depth adds it itself.
Procedure.i avkV3dHardwareBias(*d.AnvilVkBackendDraw)
  ProcedureReturn Bool(*d\depthBiasEnable<>0 And avkqMapsDepth(*d\pipeline,*d\viewportDepth)=0)
EndProcedure

Procedure.i avkV3dDepthBiasWord(*d.AnvilVkBackendDraw)
  Define units.i=*d\depthBiasConstantBits & $FFFFFFFF
  Define *target.AnvilVkBackendDepthTarget=*d\targetLayout\depth
  If *target
    If avkPackedDepthFormat(*target\format)=0 : units=avkV3dD16BiasUnits(units) : EndIf
  EndIf
  ; Both fields are f187, the high 16 bits of a binary32 value.
  ProcedureReturn (units & $FFFF0000) | ((*d\depthBiasSlopeBits>>16) & $FFFF)
EndProcedure
